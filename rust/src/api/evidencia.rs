//! Registro de evidencia (audio, video, fotos).
//!
//! La grabación la hace Flutter; aquí se calcula una huella SHA-256 para
//! poder demostrar después que el archivo no fue modificado.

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

/// Calcula la huella de un archivo de evidencia ya grabado.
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

/// Comprueba que un archivo coincide con la huella registrada.
pub fn verificar_evidencia(contenido: Vec<u8>, huella_sha256: String) -> bool {
    hex::encode(Sha256::digest(&contenido)).eq_ignore_ascii_case(&huella_sha256)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn huella_estable() {
        let r = registrar_evidencia(TipoEvidencia::Audio, b"abc".to_vec(), 0);
        assert_eq!(
            r.huella_sha256,
            "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        );
        assert!(verificar_evidencia(b"abc".to_vec(), r.huella_sha256));
        assert!(!verificar_evidencia(b"abd".to_vec(), "ba78".into()));
    }
}
