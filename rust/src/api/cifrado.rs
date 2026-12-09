//! Cifrado de datos sensibles con ChaCha20-Poly1305 (AEAD).
//!
//! Formato del texto cifrado: `nonce (12 bytes) || cifrado + etiqueta (16 bytes)`.
//!
//! La clave debe guardarse en el almacén seguro del sistema
//! (Keychain en iOS, Keystore en Android) usando `flutter_secure_storage`;
//! este módulo nunca la persiste.

use anyhow::{anyhow, Result};
use chacha20poly1305::aead::{Aead, KeyInit};
use chacha20poly1305::{ChaCha20Poly1305, Nonce};

const LARGO_CLAVE: usize = 32;
const LARGO_NONCE: usize = 12;

fn bytes_aleatorios<const N: usize>() -> Result<[u8; N]> {
    let mut buf = [0u8; N];
    getrandom::fill(&mut buf).map_err(|e| anyhow!("no se pudo generar aleatoriedad: {e}"))?;
    Ok(buf)
}

fn crear_cifrador(clave: &[u8]) -> Result<ChaCha20Poly1305> {
    if clave.len() != LARGO_CLAVE {
        return Err(anyhow!("la clave debe tener {LARGO_CLAVE} bytes"));
    }
    ChaCha20Poly1305::new_from_slice(clave).map_err(|_| anyhow!("clave inválida"))
}

// Las tres funciones públicas son `sync`: trabajan con datos pequeños (unos
// pocos KB) y tardan menos de 10 µs, mientras que una llamada `async` cuesta
// ≈ 125 µs solo por el salto a otro hilo. Ver docs/rendimiento.md.

/// Genera una clave nueva de 32 bytes.
#[flutter_rust_bridge::frb(sync)]
pub fn generar_clave() -> Result<Vec<u8>> {
    Ok(bytes_aleatorios::<LARGO_CLAVE>()?.to_vec())
}

/// Cifra `datos` con la `clave`. Devuelve `nonce || texto_cifrado`.
#[flutter_rust_bridge::frb(sync)]
pub fn cifrar(clave: Vec<u8>, datos: Vec<u8>) -> Result<Vec<u8>> {
    let cifrador = crear_cifrador(&clave)?;
    let nonce_bytes = bytes_aleatorios::<LARGO_NONCE>()?;
    let nonce = Nonce::try_from(&nonce_bytes[..]).map_err(|_| anyhow!("nonce inválido"))?;
    let cifrado = cifrador
        .encrypt(&nonce, datos.as_slice())
        .map_err(|_| anyhow!("error al cifrar"))?;
    let mut salida = Vec::with_capacity(LARGO_NONCE + cifrado.len());
    salida.extend_from_slice(&nonce_bytes);
    salida.extend_from_slice(&cifrado);
    Ok(salida)
}

/// Descifra un mensaje producido por [`cifrar`].
#[flutter_rust_bridge::frb(sync)]
pub fn descifrar(clave: Vec<u8>, mensaje: Vec<u8>) -> Result<Vec<u8>> {
    if mensaje.len() < LARGO_NONCE {
        return Err(anyhow!("mensaje demasiado corto"));
    }
    let cifrador = crear_cifrador(&clave)?;
    let (nonce_bytes, cifrado) = mensaje.split_at(LARGO_NONCE);
    let nonce = Nonce::try_from(nonce_bytes).map_err(|_| anyhow!("nonce inválido"))?;
    cifrador
        .decrypt(&nonce, cifrado)
        .map_err(|_| anyhow!("no se pudo descifrar: clave incorrecta o datos alterados"))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ida_y_vuelta() {
        let clave = generar_clave().unwrap();
        let msg = b"contacto: +56912345678".to_vec();
        let c = cifrar(clave.clone(), msg.clone()).unwrap();
        assert_ne!(c[LARGO_NONCE..], msg[..]);
        assert_eq!(descifrar(clave, c).unwrap(), msg);
    }

    #[test]
    fn clave_incorrecta_falla() {
        let c = cifrar(generar_clave().unwrap(), b"hola".to_vec()).unwrap();
        assert!(descifrar(generar_clave().unwrap(), c).is_err());
    }
}
