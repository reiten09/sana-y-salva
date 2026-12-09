//! Registro de evidencia (audio, video, fotos).
//!
//! La grabación la hace Flutter; aquí se calcula una huella SHA-256 para
//! poder demostrar después que el archivo no fue modificado.
//!
//! Para archivos grabados conviene usar las funciones `*_archivo`, que
//! reciben la ruta y leen el archivo por partes: así el contenido no se copia
//! de Dart a Rust ni se carga entero en memoria (un video puede pesar cientos
//! de MB).

use std::fs::File;
use std::io::{ErrorKind, Read};

use anyhow::{Context, Result};
use sha2::{Digest, Sha256};

#[derive(Debug, Clone, Copy, PartialEq)]
pub enum TipoEvidencia {
    Audio,
    Video,
    Foto,
}

#[derive(Debug, Clone)]
pub struct RegistroEvidencia {
    pub tipo: TipoEvidencia,
    /// Huella SHA-256 en hexadecimal.
    pub huella_sha256: String,
    pub tamano_bytes: u64,
    pub creado_ms: i64,
}

/// Tamaño del bloque de lectura: suficiente para que el costo de cada
/// lectura sea despreciable y pequeño para no ocupar memoria.
const BLOQUE: usize = 256 * 1024;

/// Calcula SHA-256 y tamaño de un archivo leyéndolo por bloques.
fn huella_de_archivo(ruta: &str) -> Result<(String, u64)> {
    let mut archivo =
        File::open(ruta).with_context(|| format!("no se pudo abrir la evidencia {ruta}"))?;
    let mut hasher = Sha256::new();
    let mut buf = vec![0u8; BLOQUE];
    let mut total = 0u64;
    loop {
        let n = match archivo.read(&mut buf) {
            Ok(0) => break,
            Ok(n) => n,
            Err(e) if e.kind() == ErrorKind::Interrupted => continue,
            Err(e) => return Err(e).context("error al leer la evidencia"),
        };
        hasher.update(&buf[..n]);
        total += n as u64;
    }
    Ok((hex::encode(hasher.finalize()), total))
}

/// Registra un archivo de evidencia ya grabado a partir de su ruta.
pub fn registrar_evidencia_archivo(
    tipo: TipoEvidencia,
    ruta: String,
    creado_ms: i64,
) -> Result<RegistroEvidencia> {
    let (huella_sha256, tamano_bytes) = huella_de_archivo(&ruta)?;
    Ok(RegistroEvidencia {
        tipo,
        huella_sha256,
        tamano_bytes,
        creado_ms,
    })
}

/// Comprueba que el archivo en `ruta` coincide con la huella registrada.
pub fn verificar_evidencia_archivo(ruta: String, huella_sha256: String) -> Result<bool> {
    Ok(huella_de_archivo(&ruta)?.0.eq_ignore_ascii_case(&huella_sha256))
}

/// Calcula la huella de un contenido que ya está en memoria (por ejemplo,
/// una foto pequeña). Para archivos grabados usa [`registrar_evidencia_archivo`].
pub fn registrar_evidencia(
    tipo: TipoEvidencia,
    contenido: Vec<u8>,
    creado_ms: i64,
) -> RegistroEvidencia {
    RegistroEvidencia {
        tipo,
        huella_sha256: hex::encode(Sha256::digest(&contenido)),
        tamano_bytes: contenido.len() as u64,
        creado_ms,
    }
}

/// Comprueba que un contenido en memoria coincide con la huella registrada.
pub fn verificar_evidencia(contenido: Vec<u8>, huella_sha256: String) -> bool {
    hex::encode(Sha256::digest(&contenido)).eq_ignore_ascii_case(&huella_sha256)
}

#[cfg(test)]
mod tests {
    use super::*;

    const HUELLA_ABC: &str = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad";

    #[test]
    fn huella_estable() {
        let r = registrar_evidencia(TipoEvidencia::Audio, b"abc".to_vec(), 0);
        assert_eq!(r.huella_sha256, HUELLA_ABC);
        assert!(verificar_evidencia(b"abc".to_vec(), r.huella_sha256));
        assert!(!verificar_evidencia(b"abd".to_vec(), "ba78".into()));
    }

    #[test]
    fn archivo_coincide_con_memoria() {
        let dir = std::env::temp_dir();
        let ruta = dir.join(format!("evidencia_test_{}.bin", std::process::id()));
        // Más grande que un bloque, para probar la lectura por partes.
        let datos: Vec<u8> = (0..BLOQUE * 3 + 17).map(|i| (i % 251) as u8).collect();
        std::fs::write(&ruta, &datos).unwrap();
        let ruta_txt = ruta.to_string_lossy().into_owned();

        let r = registrar_evidencia_archivo(TipoEvidencia::Video, ruta_txt.clone(), 5).unwrap();
        let en_memoria = registrar_evidencia(TipoEvidencia::Video, datos, 5);
        assert_eq!(r.huella_sha256, en_memoria.huella_sha256);
        assert_eq!(r.tamano_bytes, en_memoria.tamano_bytes);
        assert!(verificar_evidencia_archivo(ruta_txt.clone(), r.huella_sha256.to_uppercase()).unwrap());
        assert!(!verificar_evidencia_archivo(ruta_txt, HUELLA_ABC.into()).unwrap());
        std::fs::remove_file(ruta).unwrap();
    }

    #[test]
    fn archivo_inexistente_da_error() {
        assert!(registrar_evidencia_archivo(TipoEvidencia::Foto, "/no/existe".into(), 0).is_err());
    }
}
