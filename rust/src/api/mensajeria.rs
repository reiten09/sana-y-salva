//! Mensajería cifrada de extremo a extremo (chats 1:1 y grupos).
//!
//! El servidor (Supabase) solo guarda texto cifrado: ni los mensajes ni los
//! nombres de los grupos ni las claves de conversación se pueden leer allí.
//! Toda la criptografía vive aquí; Dart solo mueve bytes.
//!
//! ## Claves
//!
//! - **Identidad**: cada usuaria tiene un par X25519. La parte pública se
//!   publica en el servidor. La privada se guarda en el servidor cifrada con
//!   la *clave de cuenta* (ver `cuentas.rs`), así que solo la usuaria la abre,
//!   y puede hacerlo en un teléfono nuevo al iniciar sesión.
//! - **Clave de conversación**: 32 bytes al azar por conversación y por
//!   *época*. Se entrega a cada integrante cifrada para su clave pública
//!   (X25519 efímero + HKDF-SHA256 + XChaCha20-Poly1305, tipo "sealed box").
//!   Cuando alguien entra o sale de un grupo se crea una época nueva con una
//!   clave nueva que solo reciben quienes siguen: quien sale no puede leer lo
//!   que venga después, y quien entra no puede leer lo anterior.
//! - **Mensajes**: XChaCha20-Poly1305 con la clave de la época y un nonce
//!   aleatorio de 24 bytes. Los datos asociados ligan cada mensaje a su
//!   conversación, época y remitente: el servidor no puede moverlo a otro
//!   chat ni cambiar quién lo envió sin que falle el descifrado.
//! - El texto se rellena hasta un múltiplo de 64 bytes para no revelar su
//!   largo exacto.
//!
//! ## Verificación
//!
//! [`codigo_seguridad`] da 60 cifras que ambas personas pueden comparar en
//! persona. Si coinciden, nadie (ni el servidor) cambió las claves públicas.

use anyhow::{anyhow, bail, Result};
use chacha20poly1305::aead::{Aead, KeyInit, Payload};
use chacha20poly1305::{XChaCha20Poly1305, XNonce};
use hkdf::Hkdf;
use sha2::{Digest, Sha256, Sha512};
use x25519_dalek::{PublicKey, StaticSecret};
use zeroize::Zeroizing;

const VERSION: u8 = 1;
const LARGO_CLAVE: usize = 32;
const LARGO_NONCE: usize = 24;
const BLOQUE_RELLENO: usize = 64;
/// Largo máximo de un mensaje (en bytes UTF-8).
pub const MAX_MENSAJE: usize = 8 * 1024;
/// Largo máximo del nombre de un grupo (en caracteres).
pub const MAX_NOMBRE_GRUPO: usize = 60;

/// Par de claves de identidad de la usuaria.
#[derive(Debug, Clone)]
pub struct Identidad {
    /// 32 bytes. Se publica en el servidor.
    pub clave_publica: Vec<u8>,
    /// 32 bytes. Nunca sale del teléfono sin cifrar.
    pub clave_privada: Vec<u8>,
    /// La privada cifrada con la clave de cuenta. Se guarda en el servidor.
    pub clave_privada_envuelta: Vec<u8>,
}

// ---------------------------------------------------------------- utilidades

fn aleatorio<const N: usize>() -> Result<[u8; N]> {
    let mut b = [0u8; N];
    getrandom::fill(&mut b).map_err(|e| anyhow!("no se pudo generar aleatoriedad: {e}"))?;
    Ok(b)
}

fn a_32(bytes: &[u8], que: &str) -> Result<[u8; LARGO_CLAVE]> {
    bytes
        .try_into()
        .map_err(|_| anyhow!("{que} debe tener {LARGO_CLAVE} bytes"))
}

fn hkdf(ikm: &[u8], sal: &[u8], info: &[u8]) -> Result<Zeroizing<[u8; LARGO_CLAVE]>> {
    let mut salida = Zeroizing::new([0u8; LARGO_CLAVE]);
    Hkdf::<Sha256>::new(Some(sal), ikm)
        .expand(info, salida.as_mut())
        .map_err(|_| anyhow!("error al derivar la clave"))?;
    Ok(salida)
}

/// `VERSION || nonce(24) || cifrado`.
fn sellar(clave: &[u8], texto: &[u8], aad: &[u8]) -> Result<Vec<u8>> {
    let nonce_bytes = aleatorio::<LARGO_NONCE>()?;
    let nonce = XNonce::try_from(&nonce_bytes[..]).map_err(|_| anyhow!("nonce inválido"))?;
    let cifrado = XChaCha20Poly1305::new_from_slice(clave)
        .map_err(|_| anyhow!("clave inválida"))?
        .encrypt(&nonce, Payload { msg: texto, aad })
        .map_err(|_| anyhow!("error al cifrar"))?;
    let mut salida = Vec::with_capacity(1 + LARGO_NONCE + cifrado.len());
    salida.push(VERSION);
    salida.extend_from_slice(&nonce_bytes);
    salida.extend_from_slice(&cifrado);
    Ok(salida)
}

fn abrir(clave: &[u8], sellado: &[u8], aad: &[u8]) -> Result<Vec<u8>> {
    if sellado.len() < 1 + LARGO_NONCE + 16 || sellado[0] != VERSION {
        bail!("formato cifrado desconocido");
    }
    let (nonce_bytes, cifrado) = sellado[1..].split_at(LARGO_NONCE);
    let nonce = XNonce::try_from(nonce_bytes).map_err(|_| anyhow!("nonce inválido"))?;
    XChaCha20Poly1305::new_from_slice(clave)
        .map_err(|_| anyhow!("clave inválida"))?
        .decrypt(&nonce, Payload { msg: cifrado, aad })
        .map_err(|_| anyhow!("no se pudo descifrar"))
}

/// Relleno ISO/IEC 7816-4: `0x80` y ceros hasta un múltiplo de 64.
fn rellenar(texto: &[u8]) -> Vec<u8> {
    let largo = (texto.len() + 1).div_ceil(BLOQUE_RELLENO) * BLOQUE_RELLENO;
    let mut v = Vec::with_capacity(largo);
    v.extend_from_slice(texto);
    v.push(0x80);
    v.resize(largo, 0);
    v
}

fn quitar_relleno(mut v: Vec<u8>) -> Result<Vec<u8>> {
    while v.last() == Some(&0) {
        v.pop();
    }
    if v.pop() != Some(0x80) {
        bail!("relleno inválido");
    }
    Ok(v)
}

fn aad_identidad(usuario: &str) -> Vec<u8> {
    format!("app-segura/identidad/v{VERSION}/{usuario}").into_bytes()
}

fn aad_clave(conversacion: &str, epoca: i64, destinataria: &str) -> Vec<u8> {
    format!("app-segura/clave/v{VERSION}/{conversacion}/{epoca}/{destinataria}").into_bytes()
}

fn aad_mensaje(conversacion: &str, epoca: i64, remitente: &str) -> Vec<u8> {
    format!("app-segura/mensaje/v{VERSION}/{conversacion}/{epoca}/{remitente}").into_bytes()
}

fn aad_nombre(conversacion: &str, epoca: i64) -> Vec<u8> {
    format!("app-segura/nombre-grupo/v{VERSION}/{conversacion}/{epoca}").into_bytes()
}

fn clave_identidad(clave_cuenta: &[u8]) -> Result<Zeroizing<[u8; LARGO_CLAVE]>> {
    a_32(clave_cuenta, "la clave de cuenta")?;
    hkdf(clave_cuenta, b"", b"app-segura/identidad/v1")
}

// ---------------------------------------------------------------- identidad

/// Crea el par de claves de identidad y cifra la privada con la clave de
/// cuenta. Se llama una vez, la primera vez que la usuaria usa la mensajería.
#[flutter_rust_bridge::frb(sync)]
pub fn generar_identidad(clave_cuenta: Vec<u8>, usuario: String) -> Result<Identidad> {
    let privada = Zeroizing::new(aleatorio::<LARGO_CLAVE>()?);
    let secreto = StaticSecret::from(*privada);
    let publica = PublicKey::from(&secreto);
    let envuelta = sellar(
        clave_identidad(&clave_cuenta)?.as_ref(),
        privada.as_ref(),
        &aad_identidad(&usuario),
    )?;
    Ok(Identidad {
        clave_publica: publica.as_bytes().to_vec(),
        clave_privada: secreto.to_bytes().to_vec(),
        clave_privada_envuelta: envuelta,
    })
}

/// Abre la identidad guardada en el servidor (por ejemplo, en un teléfono
/// nuevo). Falla si la clave de cuenta no es la correcta.
#[flutter_rust_bridge::frb(sync)]
pub fn abrir_identidad(
    clave_cuenta: Vec<u8>,
    usuario: String,
    clave_privada_envuelta: Vec<u8>,
) -> Result<Identidad> {
    let privada = Zeroizing::new(abrir(
        clave_identidad(&clave_cuenta)?.as_ref(),
        &clave_privada_envuelta,
        &aad_identidad(&usuario),
    )?);
    let secreto = StaticSecret::from(a_32(&privada, "la clave privada")?);
    Ok(Identidad {
        clave_publica: PublicKey::from(&secreto).as_bytes().to_vec(),
        clave_privada: secreto.to_bytes().to_vec(),
        clave_privada_envuelta,
    })
}

// ---------------------------------------------------------------- claves de conversación

/// 32 bytes al azar: la clave de una conversación en una época.
#[flutter_rust_bridge::frb(sync)]
pub fn nueva_clave_conversacion() -> Result<Vec<u8>> {
    Ok(aleatorio::<LARGO_CLAVE>()?.to_vec())
}

/// Cifra la clave de conversación para una integrante, con su clave pública.
/// Formato: `VERSION || efímera(32) || nonce(24) || cifrado`.
#[flutter_rust_bridge::frb(sync)]
pub fn envolver_clave_para(
    clave_publica: Vec<u8>,
    clave_conversacion: Vec<u8>,
    conversacion: String,
    epoca: i64,
    destinataria: String,
) -> Result<Vec<u8>> {
    a_32(&clave_conversacion, "la clave de conversación")?;
    let destino = PublicKey::from(a_32(&clave_publica, "la clave pública")?);
    let efimera = StaticSecret::from(aleatorio::<LARGO_CLAVE>()?);
    let efimera_publica = PublicKey::from(&efimera);
    let compartido = Zeroizing::new(efimera.diffie_hellman(&destino).to_bytes());
    if compartido.iter().all(|&b| b == 0) {
        bail!("clave pública inválida");
    }
    let mut sal = efimera_publica.as_bytes().to_vec();
    sal.extend_from_slice(destino.as_bytes());
    let clave = hkdf(compartido.as_ref(), &sal, b"app-segura/sobre/v1")?;
    let sellado = sellar(
        clave.as_ref(),
        &clave_conversacion,
        &aad_clave(&conversacion, epoca, &destinataria),
    )?;
    let mut salida = vec![VERSION];
    salida.extend_from_slice(efimera_publica.as_bytes());
    salida.extend_from_slice(&sellado[1..]);
    Ok(salida)
}

/// Abre la clave de conversación que otra integrante cifró para mí.
#[flutter_rust_bridge::frb(sync)]
pub fn abrir_clave_conversacion(
    clave_privada: Vec<u8>,
    clave_envuelta: Vec<u8>,
    conversacion: String,
    epoca: i64,
    destinataria: String,
) -> Result<Vec<u8>> {
    if clave_envuelta.len() < 1 + LARGO_CLAVE + LARGO_NONCE + 16 || clave_envuelta[0] != VERSION {
        bail!("clave de conversación inválida");
    }
    let secreto = StaticSecret::from(a_32(&clave_privada, "la clave privada")?);
    let efimera_publica = PublicKey::from(a_32(&clave_envuelta[1..1 + LARGO_CLAVE], "la clave efímera")?);
    let propia = PublicKey::from(&secreto);
    let compartido = Zeroizing::new(secreto.diffie_hellman(&efimera_publica).to_bytes());
    let mut sal = efimera_publica.as_bytes().to_vec();
    sal.extend_from_slice(propia.as_bytes());
    let clave = hkdf(compartido.as_ref(), &sal, b"app-segura/sobre/v1")?;
    let mut sellado = vec![VERSION];
    sellado.extend_from_slice(&clave_envuelta[1 + LARGO_CLAVE..]);
    let abierta = abrir(
        clave.as_ref(),
        &sellado,
        &aad_clave(&conversacion, epoca, &destinataria),
    )?;
    a_32(&abierta, "la clave de conversación")?;
    Ok(abierta)
}

// ---------------------------------------------------------------- mensajes

/// Cifra un mensaje con la clave de la conversación en esa época.
#[flutter_rust_bridge::frb(sync)]
pub fn cifrar_mensaje(
    clave_conversacion: Vec<u8>,
    texto: String,
    conversacion: String,
    epoca: i64,
    remitente: String,
) -> Result<Vec<u8>> {
    if texto.trim().is_empty() {
        bail!("El mensaje está vacío.");
    }
    if texto.len() > MAX_MENSAJE {
        bail!("El mensaje es demasiado largo.");
    }
    sellar(
        &clave_conversacion,
        &rellenar(texto.as_bytes()),
        &aad_mensaje(&conversacion, epoca, &remitente),
    )
}

/// Descifra un mensaje. Falla si fue alterado, movido de chat o de época, o
/// si el remitente no es quien dice el servidor.
#[flutter_rust_bridge::frb(sync)]
pub fn descifrar_mensaje(
    clave_conversacion: Vec<u8>,
    cifrado: Vec<u8>,
    conversacion: String,
    epoca: i64,
    remitente: String,
) -> Result<String> {
    let texto = quitar_relleno(abrir(
        &clave_conversacion,
        &cifrado,
        &aad_mensaje(&conversacion, epoca, &remitente),
    )?)?;
    String::from_utf8(texto).map_err(|_| anyhow!("mensaje inválido"))
}

/// Cifra el nombre de un grupo (el servidor no lo ve).
#[flutter_rust_bridge::frb(sync)]
pub fn cifrar_nombre_grupo(
    clave_conversacion: Vec<u8>,
    nombre: String,
    conversacion: String,
    epoca: i64,
) -> Result<Vec<u8>> {
    let nombre = nombre.trim();
    if nombre.is_empty() {
        bail!("El grupo necesita un nombre.");
    }
    if nombre.chars().count() > MAX_NOMBRE_GRUPO {
        bail!("El nombre del grupo puede tener hasta {MAX_NOMBRE_GRUPO} caracteres.");
    }
    sellar(
        &clave_conversacion,
        &rellenar(nombre.as_bytes()),
        &aad_nombre(&conversacion, epoca),
    )
}

#[flutter_rust_bridge::frb(sync)]
pub fn descifrar_nombre_grupo(
    clave_conversacion: Vec<u8>,
    cifrado: Vec<u8>,
    conversacion: String,
    epoca: i64,
) -> Result<String> {
    let texto = quitar_relleno(abrir(
        &clave_conversacion,
        &cifrado,
        &aad_nombre(&conversacion, epoca),
    )?)?;
    String::from_utf8(texto).map_err(|_| anyhow!("nombre inválido"))
}

// ---------------------------------------------------------------- verificación

/// Código de seguridad de 60 cifras (12 grupos de 5) para comparar en
/// persona. Es el mismo en los dos teléfonos.
#[flutter_rust_bridge::frb(sync)]
pub fn codigo_seguridad(clave_publica_a: Vec<u8>, clave_publica_b: Vec<u8>) -> Result<String> {
    let a = a_32(&clave_publica_a, "la clave pública")?;
    let b = a_32(&clave_publica_b, "la clave pública")?;
    let (primera, segunda) = if a <= b { (a, b) } else { (b, a) };
    let mut h = Sha512::new();
    h.update(b"app-segura/codigo-seguridad/v1");
    h.update(primera);
    h.update(segunda);
    let resumen = h.finalize();
    let grupos: Vec<String> = resumen[..60]
        .chunks(5)
        .map(|c| {
            let n = c.iter().fold(0u64, |acc, &x| (acc << 8) | x as u64);
            format!("{:05}", n % 100_000)
        })
        .collect();
    Ok(grupos.join(" "))
}

/// Huella corta de una clave pública (para detectar si cambió).
#[flutter_rust_bridge::frb(sync)]
pub fn huella_clave(clave_publica: Vec<u8>) -> Result<String> {
    a_32(&clave_publica, "la clave pública")?;
    Ok(hex::encode(&Sha256::digest(&clave_publica)[..8]))
}

#[cfg(test)]
mod pruebas {
    use super::*;

    const CONV: &str = "8a0b2a5e-0000-4000-8000-000000000001";

    fn cuenta() -> Vec<u8> {
        aleatorio::<32>().unwrap().to_vec()
    }

    #[test]
    fn identidad_se_abre_solo_con_su_clave_y_usuario() {
        let cc = cuenta();
        let id = generar_identidad(cc.clone(), "ana".into()).unwrap();
        let abierta = abrir_identidad(cc.clone(), "ana".into(), id.clave_privada_envuelta.clone()).unwrap();
        assert_eq!(abierta.clave_publica, id.clave_publica);
        assert_eq!(abierta.clave_privada, id.clave_privada);
        assert!(abrir_identidad(cuenta(), "ana".into(), id.clave_privada_envuelta.clone()).is_err());
        assert!(abrir_identidad(cc, "otra".into(), id.clave_privada_envuelta).is_err());
    }

    #[test]
    fn grupo_con_rotacion() {
        let ana = generar_identidad(cuenta(), "ana".into()).unwrap();
        let bea = generar_identidad(cuenta(), "bea".into()).unwrap();
        let eva = generar_identidad(cuenta(), "eva".into()).unwrap();

        // Época 1: las tres.
        let k1 = nueva_clave_conversacion().unwrap();
        let para_bea = envolver_clave_para(bea.clave_publica.clone(), k1.clone(), CONV.into(), 1, "bea".into()).unwrap();
        let k1_bea = abrir_clave_conversacion(bea.clave_privada.clone(), para_bea.clone(), CONV.into(), 1, "bea".into()).unwrap();
        assert_eq!(k1, k1_bea);
        // Eva no puede abrir el sobre de Bea, ni moverlo a otra época/destinataria.
        assert!(abrir_clave_conversacion(eva.clave_privada.clone(), para_bea.clone(), CONV.into(), 1, "bea".into()).is_err());
        assert!(abrir_clave_conversacion(bea.clave_privada.clone(), para_bea.clone(), CONV.into(), 2, "bea".into()).is_err());

        let m = cifrar_mensaje(k1.clone(), "hola grupo".into(), CONV.into(), 1, "ana".into()).unwrap();
        assert_eq!(descifrar_mensaje(k1_bea.clone(), m.clone(), CONV.into(), 1, "ana".into()).unwrap(), "hola grupo");
        // El servidor no puede cambiar la remitente ni la conversación.
        assert!(descifrar_mensaje(k1.clone(), m.clone(), CONV.into(), 1, "eva".into()).is_err());
        assert!(descifrar_mensaje(k1.clone(), m.clone(), "otra".into(), 1, "ana".into()).is_err());

        // Época 2: sale Eva. La clave nueva no le llega.
        let k2 = nueva_clave_conversacion().unwrap();
        assert_ne!(k1, k2);
        let m2 = cifrar_mensaje(k2.clone(), "sin eva".into(), CONV.into(), 2, "ana".into()).unwrap();
        assert!(descifrar_mensaje(k1, m2, CONV.into(), 2, "ana".into()).is_err());
        let _ = ana;
    }

    #[test]
    fn relleno_oculta_el_largo() {
        let k = nueva_clave_conversacion().unwrap();
        let a = cifrar_mensaje(k.clone(), "si".into(), CONV.into(), 1, "x".into()).unwrap();
        let b = cifrar_mensaje(k.clone(), "x".repeat(60), CONV.into(), 1, "x".into()).unwrap();
        assert_eq!(a.len(), b.len());
        let texto = "con ñ y emoji 🌸\u{0}\u{0}";
        let c = cifrar_mensaje(k.clone(), texto.into(), CONV.into(), 1, "x".into()).unwrap();
        assert_eq!(descifrar_mensaje(k, c, CONV.into(), 1, "x".into()).unwrap(), texto);
    }

    #[test]
    fn nombre_de_grupo() {
        let k = nueva_clave_conversacion().unwrap();
        let c = cifrar_nombre_grupo(k.clone(), " Amigas del barrio ".into(), CONV.into(), 3).unwrap();
        assert_eq!(descifrar_nombre_grupo(k.clone(), c.clone(), CONV.into(), 3).unwrap(), "Amigas del barrio");
        assert!(descifrar_nombre_grupo(k, c, CONV.into(), 4).is_err());
    }

    #[test]
    fn codigo_simetrico() {
        let a = generar_identidad(cuenta(), "a".into()).unwrap().clave_publica;
        let b = generar_identidad(cuenta(), "b".into()).unwrap().clave_publica;
        let c1 = codigo_seguridad(a.clone(), b.clone()).unwrap();
        assert_eq!(c1, codigo_seguridad(b, a).unwrap());
        assert_eq!(c1.split(' ').count(), 12);
    }

    #[test]
    fn mensaje_vacio_o_largo() {
        let k = nueva_clave_conversacion().unwrap();
        assert!(cifrar_mensaje(k.clone(), "  ".into(), CONV.into(), 1, "x".into()).is_err());
        assert!(cifrar_mensaje(k, "a".repeat(MAX_MENSAJE + 1), CONV.into(), 1, "x".into()).is_err());
    }
}
