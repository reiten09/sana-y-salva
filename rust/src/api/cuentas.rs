//! Cuentas sin correo: usuario + contraseña, y 6 palabras de recuperación.
//!
//! No se pide correo, teléfono ni nombre real. Toda la criptografía vive
//! aquí, en el núcleo Rust; Dart solo guarda y envía lo que este módulo
//! devuelve.
//!
//! ## Claves
//!
//! Cada cuenta tiene una **clave de cuenta** aleatoria de 32 bytes que sirve
//! para cifrar sus datos (y, más adelante, sus respaldos en el servidor).
//! Esa clave se guarda dos veces, cifrada con ChaCha20-Poly1305:
//!
//! - con una clave derivada de la **contraseña**, y
//! - con una clave derivada de las **6 palabras**.
//!
//! Ambas derivaciones usan Argon2id (64 MiB, 3 pasadas) con una sal propia del
//! usuario. De cada derivación salen 64 bytes:
//!
//! - los primeros 32 son la **clave de acceso** que se envía al servidor
//!   (en Supabase, como "contraseña" del usuario; para las palabras, como
//!   verificador de recuperación). El servidor nunca ve la contraseña real
//!   ni las palabras.
//! - los últimos 32 son la **clave de envoltura**, que nunca sale del
//!   teléfono y abre la clave de cuenta.
//!
//! ## Por qué 6 palabras bastan
//!
//! Son 6 palabras de la lista española de BIP39 (2048 palabras): 66 bits de
//! azar. Contra el servidor, el límite de intentos las protege. Si alguien
//! roba los datos cifrados y ataca sin conexión, cada intento le cuesta una
//! derivación Argon2id de 64 MiB: probar 2^65 combinaciones (la mitad) es
//! inalcanzable incluso con miles de GPU.

use anyhow::{anyhow, bail, Result};
use argon2::{Algorithm, Argon2, Params, Version};
use chacha20poly1305::aead::{Aead, KeyInit, Payload};
use chacha20poly1305::{ChaCha20Poly1305, Nonce};
use sha2::{Digest, Sha256};
use std::collections::HashMap;
use std::sync::OnceLock;
use zeroize::{Zeroize, Zeroizing};

/// Versión del formato. Si cambian los parámetros se sube y se migra.
pub const VERSION_CUENTA: u32 = 1;
const NUM_PALABRAS: usize = 6;
const LARGO_CLAVE: usize = 32;
const LARGO_NONCE: usize = 12;
const MIN_CONTRASENA: usize = 8;
const MAX_CONTRASENA: usize = 256;

/// Lista BIP39 en español, sin palabras ofensivas o dolorosas: 162 se
/// reemplazaron por palabras neutras en el mismo lugar (mismo índice), así
/// que la seguridad (2048 palabras, 66 bits) no cambia.
const LISTA_PALABRAS: &str = include_str!("palabras_es.txt");
/// Las palabras originales que se reemplazaron. Se aceptan al recuperar
/// (las cuentas creadas antes las tienen), pero nunca se muestran.
const PALABRAS_REEMPLAZADAS: &str = include_str!("palabras_es_reemplazadas.txt");

/// Lo que se guarda de la cuenta (en el teléfono y, con Supabase, en la
/// tabla `cuentas`). Nada de esto identifica a la usuaria fuera de la app.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RegistroCuenta {
    pub version: u32,
    pub usuario: String,
    /// Clave de cuenta cifrada con la clave derivada de la contraseña.
    pub clave_envuelta_contrasena: Vec<u8>,
    /// Clave de cuenta cifrada con la clave derivada de las palabras.
    pub clave_envuelta_palabras: Vec<u8>,
    /// SHA-256 del verificador de las palabras. El servidor lo compara al
    /// recuperar la cuenta, sin conocer las palabras.
    pub hash_verificador_palabras: Vec<u8>,
}

/// Resultado de crear una cuenta.
pub struct CuentaNueva {
    pub registro: RegistroCuenta,
    /// Las 6 palabras, para mostrarlas UNA vez. No se guardan en ningún lado.
    pub palabras: Vec<String>,
    /// Clave de acceso (hex) que reemplaza a la contraseña ante el servidor.
    pub clave_acceso: String,
    /// Clave de cuenta ya abierta, para usarla en esta sesión.
    pub clave_cuenta: Vec<u8>,
}

/// Claves derivadas de la contraseña o de las palabras.
pub struct Derivada {
    /// Hex. Contraseña para el servidor, o verificador de las palabras.
    pub clave_acceso: String,
    /// Abre la clave de cuenta. No debe salir del teléfono.
    pub clave_envoltura: Vec<u8>,
}

// ---------------------------------------------------------------- usuario

/// Valida y normaliza un nombre de usuario: 3 a 32 caracteres, letras
/// minúsculas sin tilde, números, `.`, `_` o `-`. No distingue mayúsculas.
#[flutter_rust_bridge::frb(sync)]
pub fn normalizar_usuario(usuario: String) -> Result<String> {
    let u = usuario.trim().to_lowercase();
    let largo = u.chars().count();
    if !(3..=32).contains(&largo) {
        bail!("El usuario debe tener entre 3 y 32 caracteres.");
    }
    if !u
        .chars()
        .all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || "._-".contains(c))
    {
        bail!("El usuario solo puede tener letras sin tilde, números, punto, guion o guion bajo.");
    }
    Ok(u)
}

fn validar_contrasena(contrasena: &str) -> Result<()> {
    let largo = contrasena.chars().count();
    if largo < MIN_CONTRASENA {
        bail!("La contraseña debe tener al menos {MIN_CONTRASENA} caracteres.");
    }
    if largo > MAX_CONTRASENA {
        bail!("La contraseña es demasiado larga.");
    }
    Ok(())
}

// ---------------------------------------------------------------- palabras

fn lista() -> &'static [&'static str] {
    static LISTA: OnceLock<Vec<&'static str>> = OnceLock::new();
    LISTA.get_or_init(|| LISTA_PALABRAS.lines().filter(|l| !l.is_empty()).collect())
}

fn lista_normalizada() -> &'static [String] {
    static LISTA: OnceLock<Vec<String>> = OnceLock::new();
    LISTA.get_or_init(|| lista().iter().map(|p| normalizar_palabra(p)).collect())
}

/// Minúsculas y sin tildes (la lista BIP39 es única sin ellas), para que
/// "ábaco", "Abaco" y "abaco" sean la misma palabra.
fn normalizar_palabra(palabra: &str) -> String {
    palabra
        .trim()
        .to_lowercase()
        .chars()
        .filter(|c| !('\u{0300}'..='\u{036f}').contains(c)) // tildes combinadas
        .map(|c| match c {
            'á' | 'à' | 'ä' | 'â' => 'a',
            'é' | 'è' | 'ë' | 'ê' => 'e',
            'í' | 'ì' | 'ï' | 'î' => 'i',
            'ó' | 'ò' | 'ö' | 'ô' => 'o',
            'ú' | 'ù' | 'ü' | 'û' => 'u',
            'ñ' => 'n',
            otro => otro,
        })
        .collect()
}

fn reemplazadas() -> impl Iterator<Item = (u16, &'static str)> {
    PALABRAS_REEMPLAZADAS
        .lines()
        .filter(|l| !l.is_empty() && !l.starts_with('#'))
        .filter_map(|l| {
            let (i, p) = l.split_once(' ')?;
            Some((i.parse().ok()?, p))
        })
}

fn indice_palabra(palabra: &str) -> Option<u16> {
    static INDICE: OnceLock<HashMap<String, u16>> = OnceLock::new();
    INDICE
        .get_or_init(|| {
            // Primero las antiguas: si alguna chocara con una actual, gana
            // la actual (la prueba `reemplazos_sin_choques` lo impide).
            reemplazadas()
                .map(|(i, p)| (normalizar_palabra(p), i))
                .chain(
                    lista_normalizada()
                        .iter()
                        .enumerate()
                        .map(|(i, p)| (p.clone(), i as u16)),
                )
                .collect()
        })
        .get(normalizar_palabra(palabra).as_str())
        .copied()
}

/// `true` si la palabra está en la lista (con o sin tildes).
#[flutter_rust_bridge::frb(sync)]
pub fn es_palabra_valida(palabra: String) -> bool {
    indice_palabra(&palabra).is_some()
}

/// Hasta 5 palabras de la lista que empiezan con `prefijo`, para autocompletar.
#[flutter_rust_bridge::frb(sync)]
pub fn sugerir_palabras(prefijo: String) -> Vec<String> {
    let p = normalizar_palabra(&prefijo);
    if p.is_empty() {
        return Vec::new();
    }
    lista_normalizada()
        .iter()
        .zip(lista())
        .filter(|(n, _)| n.starts_with(&p))
        .take(5)
        .map(|(_, original)| original.to_string())
        .collect()
}

fn palabras_aleatorias() -> Result<Vec<u16>> {
    let mut indices = Vec::with_capacity(NUM_PALABRAS);
    for _ in 0..NUM_PALABRAS {
        let mut b = [0u8; 2];
        getrandom::fill(&mut b).map_err(|e| anyhow!("no se pudo generar aleatoriedad: {e}"))?;
        // 2048 = 2^11 divide a 2^16: tomar 11 bits no introduce sesgo.
        indices.push(u16::from_be_bytes(b) & 0x07ff);
    }
    Ok(indices)
}

fn indices_desde_palabras(palabras: &[String]) -> Result<Vec<u16>> {
    // Acepta también todo en un solo texto: "palabra1 palabra2 ...".
    let separadas: Vec<&str> = palabras.iter().flat_map(|p| p.split_whitespace()).collect();
    if separadas.len() != NUM_PALABRAS {
        bail!("Escribe las {NUM_PALABRAS} palabras de recuperación.");
    }
    separadas
        .iter()
        .enumerate()
        .map(|(i, p)| {
            indice_palabra(p).ok_or_else(|| anyhow!("La palabra {} (\"{p}\") no es válida.", i + 1))
        })
        .collect()
}

// ---------------------------------------------------------------- derivación

#[derive(Clone, Copy)]
enum Tipo {
    Contrasena,
    Palabras,
}

impl Tipo {
    fn etiqueta(self) -> &'static str {
        match self {
            Tipo::Contrasena => "contrasena",
            Tipo::Palabras => "palabras",
        }
    }
}

/// Parámetros Argon2id: 64 MiB, 3 pasadas, 1 hilo (RFC 9106, opción para
/// equipos con poca memoria). Toma ~0,5–1 s en un teléfono actual.
fn parametros() -> Params {
    #[cfg(not(test))]
    let (memoria_kib, pasadas) = (64 * 1024, 3);
    // En pruebas se usan parámetros bajos para que corran rápido.
    #[cfg(test)]
    let (memoria_kib, pasadas) = (256, 1);
    Params::new(memoria_kib, pasadas, 1, Some(2 * LARGO_CLAVE)).expect("parámetros Argon2 válidos")
}

/// Sal determinista por usuario y tipo. Así un teléfono nuevo puede derivar
/// la clave de acceso antes de hablar con el servidor. Es única porque el
/// usuario es único, que es lo que Argon2 necesita de la sal.
fn sal(usuario: &str, tipo: Tipo) -> [u8; 16] {
    let h = Sha256::new()
        .chain_update(b"app-segura/sal/v1/")
        .chain_update(tipo.etiqueta().as_bytes())
        .chain_update(b"/")
        .chain_update(usuario.as_bytes())
        .finalize();
    let mut s = [0u8; 16];
    s.copy_from_slice(&h[..16]);
    s
}

fn derivar(secreto: &[u8], usuario: &str, tipo: Tipo, params: Params) -> Result<Derivada> {
    let mut salida = Zeroizing::new([0u8; 2 * LARGO_CLAVE]);
    Argon2::new(Algorithm::Argon2id, Version::V0x13, params)
        .hash_password_into(secreto, &sal(usuario, tipo), salida.as_mut())
        .map_err(|e| anyhow!("error al derivar la clave: {e}"))?;
    Ok(Derivada {
        clave_acceso: hex::encode(&salida[..LARGO_CLAVE]),
        clave_envoltura: salida[LARGO_CLAVE..].to_vec(),
    })
}

fn derivar_contrasena(usuario: &str, contrasena: &str) -> Result<Derivada> {
    derivar(
        contrasena.as_bytes(),
        usuario,
        Tipo::Contrasena,
        parametros(),
    )
}

fn derivar_indices(usuario: &str, indices: &[u16]) -> Result<Derivada> {
    let mut secreto: Zeroizing<Vec<u8>> =
        Zeroizing::new(indices.iter().flat_map(|i| i.to_be_bytes()).collect());
    let d = derivar(&secreto, usuario, Tipo::Palabras, parametros());
    secreto.zeroize();
    d
}

/// Deriva la clave de acceso y la de envoltura desde la contraseña.
/// Úsala al iniciar sesión y al cambiar la contraseña.
pub fn derivar_desde_contrasena(usuario: String, contrasena: String) -> Result<Derivada> {
    let usuario = normalizar_usuario(usuario)?;
    let mut contrasena = contrasena;
    let d = derivar_contrasena(&usuario, &contrasena);
    contrasena.zeroize();
    d
}

/// Deriva el verificador y la clave de envoltura desde las 6 palabras.
/// Úsala para recuperar la cuenta.
pub fn derivar_desde_palabras(usuario: String, palabras: Vec<String>) -> Result<Derivada> {
    let usuario = normalizar_usuario(usuario)?;
    let indices = indices_desde_palabras(&palabras)?;
    derivar_indices(&usuario, &indices)
}

/// SHA-256 del verificador (hex). Es lo que guarda el servidor.
#[flutter_rust_bridge::frb(sync)]
pub fn hash_verificador(clave_acceso: String) -> Result<Vec<u8>> {
    let bytes = hex::decode(clave_acceso).map_err(|_| anyhow!("verificador inválido"))?;
    Ok(Sha256::digest(&bytes).to_vec())
}

// ---------------------------------------------------------------- envoltura

fn datos_asociados(usuario: &str) -> Vec<u8> {
    // Liga el cifrado al usuario: no se puede mover una clave envuelta a
    // otra cuenta.
    format!("app-segura/cuenta/v{VERSION_CUENTA}/{usuario}").into_bytes()
}

fn cifrador(clave: &[u8]) -> Result<ChaCha20Poly1305> {
    if clave.len() != LARGO_CLAVE {
        bail!("la clave debe tener {LARGO_CLAVE} bytes");
    }
    ChaCha20Poly1305::new_from_slice(clave).map_err(|_| anyhow!("clave inválida"))
}

/// Cifra la clave de cuenta con una clave de envoltura.
#[flutter_rust_bridge::frb(sync)]
pub fn envolver_clave_cuenta(
    clave_envoltura: Vec<u8>,
    usuario: String,
    clave_cuenta: Vec<u8>,
) -> Result<Vec<u8>> {
    let usuario = normalizar_usuario(usuario)?;
    if clave_cuenta.len() != LARGO_CLAVE {
        bail!("la clave de cuenta debe tener {LARGO_CLAVE} bytes");
    }
    let mut nonce_bytes = [0u8; LARGO_NONCE];
    getrandom::fill(&mut nonce_bytes)
        .map_err(|e| anyhow!("no se pudo generar aleatoriedad: {e}"))?;
    let nonce = Nonce::try_from(&nonce_bytes[..]).map_err(|_| anyhow!("nonce inválido"))?;
    let aad = datos_asociados(&usuario);
    let cifrado = cifrador(&clave_envoltura)?
        .encrypt(
            &nonce,
            Payload {
                msg: &clave_cuenta,
                aad: &aad,
            },
        )
        .map_err(|_| anyhow!("error al cifrar"))?;
    let mut salida = nonce_bytes.to_vec();
    salida.extend_from_slice(&cifrado);
    Ok(salida)
}

/// Abre la clave de cuenta. Falla si la contraseña o las palabras con que se
/// derivó `clave_envoltura` no son las correctas.
#[flutter_rust_bridge::frb(sync)]
pub fn abrir_clave_cuenta(
    clave_envoltura: Vec<u8>,
    usuario: String,
    clave_envuelta: Vec<u8>,
) -> Result<Vec<u8>> {
    let usuario = normalizar_usuario(usuario)?;
    if clave_envuelta.len() <= LARGO_NONCE {
        bail!("clave envuelta inválida");
    }
    let (nonce_bytes, cifrado) = clave_envuelta.split_at(LARGO_NONCE);
    let nonce = Nonce::try_from(nonce_bytes).map_err(|_| anyhow!("nonce inválido"))?;
    let aad = datos_asociados(&usuario);
    cifrador(&clave_envoltura)?
        .decrypt(
            &nonce,
            Payload {
                msg: cifrado,
                aad: &aad,
            },
        )
        .map_err(|_| anyhow!("Usuario, contraseña o palabras incorrectos."))
}

// ---------------------------------------------------------------- flujo

/// Crea una cuenta nueva: genera la clave de cuenta y las 6 palabras, y
/// devuelve el registro que hay que guardar (en el teléfono o el servidor).
pub fn crear_cuenta(usuario: String, contrasena: String) -> Result<CuentaNueva> {
    let usuario = normalizar_usuario(usuario)?;
    let mut contrasena = contrasena;
    validar_contrasena(&contrasena)?;

    let mut clave_cuenta = Zeroizing::new([0u8; LARGO_CLAVE]);
    getrandom::fill(clave_cuenta.as_mut())
        .map_err(|e| anyhow!("no se pudo generar aleatoriedad: {e}"))?;
    let indices = palabras_aleatorias()?;

    // Las dos derivaciones (64 MiB cada una) corren a la vez: crear la
    // cuenta tarda lo mismo que iniciar sesión.
    let (por_contrasena, por_palabras) = std::thread::scope(|h| {
        let palabras = h.spawn(|| derivar_indices(&usuario, &indices));
        let contrasena = derivar_contrasena(&usuario, &contrasena);
        (contrasena, palabras.join().map_err(|_| anyhow!("error al derivar la clave")))
    });
    contrasena.zeroize();
    let (por_contrasena, por_palabras) = (por_contrasena?, por_palabras??);

    let registro = RegistroCuenta {
        version: VERSION_CUENTA,
        clave_envuelta_contrasena: envolver_clave_cuenta(
            por_contrasena.clave_envoltura.clone(),
            usuario.clone(),
            clave_cuenta.to_vec(),
        )?,
        clave_envuelta_palabras: envolver_clave_cuenta(
            por_palabras.clave_envoltura.clone(),
            usuario.clone(),
            clave_cuenta.to_vec(),
        )?,
        hash_verificador_palabras: hash_verificador(por_palabras.clave_acceso.clone())?,
        usuario,
    };
    Ok(CuentaNueva {
        registro,
        palabras: indices
            .iter()
            .map(|&i| lista()[i as usize].to_string())
            .collect(),
        clave_acceso: por_contrasena.clave_acceso,
        clave_cuenta: clave_cuenta.to_vec(),
    })
}

/// Recupera la cuenta con las 6 palabras y pone una contraseña nueva.
/// Devuelve el registro actualizado y la clave de acceso nueva.
pub fn recuperar_cuenta(
    registro: RegistroCuenta,
    palabras: Vec<String>,
    nueva_contrasena: String,
) -> Result<(RegistroCuenta, String)> {
    validar_contrasena(&nueva_contrasena)?;
    // Las dos derivaciones son independientes: corren a la vez.
    let (por_palabras, nueva) = std::thread::scope(|h| {
        let usuario = registro.usuario.clone();
        let nueva = h.spawn(move || derivar_desde_contrasena(usuario, nueva_contrasena));
        let por_palabras = derivar_desde_palabras(registro.usuario.clone(), palabras);
        (por_palabras, nueva.join().map_err(|_| anyhow!("error al derivar la clave")))
    });
    let (por_palabras, nueva) = (por_palabras?, nueva??);
    let clave_cuenta = Zeroizing::new(abrir_clave_cuenta(
        por_palabras.clave_envoltura,
        registro.usuario.clone(),
        registro.clave_envuelta_palabras.clone(),
    )?);
    let actualizado = RegistroCuenta {
        clave_envuelta_contrasena: envolver_clave_cuenta(
            nueva.clave_envoltura,
            registro.usuario.clone(),
            clave_cuenta.to_vec(),
        )?,
        ..registro
    };
    Ok((actualizado, nueva.clave_acceso))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn lista_completa_y_ordenada() {
        assert_eq!(lista().len(), 2048);
        let unicas: std::collections::HashSet<_> = lista_normalizada().iter().collect();
        assert_eq!(unicas.len(), 2048, "sin tildes deben seguir siendo únicas");
        for (i, p) in lista().iter().enumerate() {
            assert_eq!(indice_palabra(p), Some(i as u16));
        }
    }

    #[test]
    fn reemplazos_sin_choques() {
        let actuales: std::collections::HashSet<_> = lista_normalizada().iter().collect();
        let r: Vec<_> = reemplazadas().collect();
        assert_eq!(r.len(), 162);
        for (i, vieja) in r {
            let v = normalizar_palabra(vieja);
            assert!(!actuales.contains(&v), "{vieja} sigue en la lista");
            // La palabra vieja vale lo mismo que la nueva en su lugar.
            assert_eq!(indice_palabra(vieja), Some(i));
            assert_ne!(lista()[i as usize], vieja);
        }
        // Prefijos de 4 letras únicos, como en BIP39.
        let pref: std::collections::HashSet<_> = lista_normalizada()
            .iter()
            .map(|p| p.chars().take(4).collect::<String>())
            .collect();
        assert_eq!(pref.len(), 2048);
    }

    #[test]
    fn no_se_generan_ni_sugieren_palabras_quitadas() {
        for p in [
            "aborto",
            "acoso",
            "abuso",
            "violación",
            "muerte",
            "gordo",
            "sexo",
        ] {
            assert!(!lista().contains(&p), "{p}");
            assert!(sugerir_palabras(p.into()).iter().all(|s| s != p));
        }
        assert!(!lista().contains(&"aborto"));
        assert_eq!(sugerir_palabras("abor".into()), Vec::<String>::new());
    }

    #[test]
    fn cuentas_antiguas_se_recuperan_con_palabras_viejas() {
        // Frase creada con la lista original: aborto=6, acoso=23, ábaco=0.
        let viejas: Vec<String> = ["aborto", "acoso", "ábaco", "muerte", "sexo", "zurdo"]
            .iter()
            .map(|s| s.to_string())
            .collect();
        let idx = indices_desde_palabras(&viejas).unwrap();
        let nuevas: Vec<String> = idx
            .iter()
            .map(|&i| lista()[i as usize].to_string())
            .collect();
        assert_eq!(indices_desde_palabras(&nuevas).unwrap(), idx);
        assert_eq!(idx[0], 6);
        assert_eq!(idx[1], 23);
        let a = derivar_desde_palabras("ana".into(), viejas).unwrap();
        let b = derivar_desde_palabras("ana".into(), nuevas).unwrap();
        assert_eq!(a.clave_acceso, b.clave_acceso);
    }

    #[test]
    fn palabras_sin_tildes_y_mayusculas() {
        assert!(es_palabra_valida("ábaco".into()));
        assert!(es_palabra_valida("ABACO".into()));
        assert!(es_palabra_valida(" abaco ".into()));
        assert!(!es_palabra_valida("contraseña".into()));
        assert_eq!(sugerir_palabras("abe".into()), vec!["abeja".to_string()]);
    }

    #[test]
    fn usuario_valido() {
        assert_eq!(normalizar_usuario(" Luna_23 ".into()).unwrap(), "luna_23");
        assert!(normalizar_usuario("ab".into()).is_err());
        assert!(normalizar_usuario("maría".into()).is_err());
        assert!(normalizar_usuario("a b c".into()).is_err());
    }

    #[test]
    fn crear_iniciar_y_recuperar() {
        let c = crear_cuenta("Luna".into(), "contraseña segura".into()).unwrap();
        assert_eq!(c.palabras.len(), 6);
        assert_eq!(c.registro.usuario, "luna");

        // Iniciar sesión: misma clave de acceso y abre la misma clave de cuenta.
        let d = derivar_desde_contrasena("LUNA".into(), "contraseña segura".into()).unwrap();
        assert_eq!(d.clave_acceso, c.clave_acceso);
        let abierta = abrir_clave_cuenta(
            d.clave_envoltura,
            "luna".into(),
            c.registro.clave_envuelta_contrasena.clone(),
        )
        .unwrap();
        assert_eq!(abierta, c.clave_cuenta);

        // Contraseña equivocada.
        let mala = derivar_desde_contrasena("luna".into(), "otra contraseña".into()).unwrap();
        assert_ne!(mala.clave_acceso, c.clave_acceso);
        assert!(abrir_clave_cuenta(
            mala.clave_envoltura,
            "luna".into(),
            c.registro.clave_envuelta_contrasena.clone()
        )
        .is_err());

        // Recuperar con las palabras (sin tildes y en un solo texto).
        let texto = normalizar_palabra(&c.palabras.join(" ")).to_uppercase();
        let v = derivar_desde_palabras("luna".into(), vec![texto.clone()]).unwrap();
        assert_eq!(
            hash_verificador(v.clave_acceso).unwrap(),
            c.registro.hash_verificador_palabras
        );

        let (nuevo, acceso) =
            recuperar_cuenta(c.registro.clone(), vec![texto], "nueva contraseña".into()).unwrap();
        assert_ne!(acceso, c.clave_acceso);
        let d2 = derivar_desde_contrasena("luna".into(), "nueva contraseña".into()).unwrap();
        assert_eq!(d2.clave_acceso, acceso);
        assert_eq!(
            abrir_clave_cuenta(
                d2.clave_envoltura,
                "luna".into(),
                nuevo.clave_envuelta_contrasena
            )
            .unwrap(),
            c.clave_cuenta
        );
    }

    #[test]
    fn palabras_incorrectas_fallan() {
        let c = crear_cuenta("sol".into(), "12345678".into()).unwrap();
        let mut otras = c.palabras.clone();
        otras[0] = if otras[0] == "abeja" {
            "ábaco".into()
        } else {
            "abeja".into()
        };
        assert!(recuperar_cuenta(c.registro.clone(), otras, "nueva clave".into()).is_err());
        assert!(recuperar_cuenta(
            c.registro.clone(),
            c.palabras[..5].to_vec(),
            "nueva clave".into()
        )
        .is_err());
    }

    #[test]
    fn clave_no_sirve_en_otra_cuenta() {
        let a = crear_cuenta("ana".into(), "12345678".into()).unwrap();
        let d = derivar_desde_contrasena("ana".into(), "12345678".into()).unwrap();
        assert!(abrir_clave_cuenta(
            d.clave_envoltura,
            "bea".into(),
            a.registro.clave_envuelta_contrasena
        )
        .is_err());
    }

    #[test]
    fn contrasena_corta() {
        assert!(crear_cuenta("ana".into(), "corta".into()).is_err());
    }
}
