//! Contactos de confianza: validación y normalización.
//!
//! La persistencia (cifrada) se hará en una etapa posterior; por ahora este
//! módulo define el modelo y las reglas que comparten iOS y Android.

use anyhow::{anyhow, Result};

/// Una persona a la que se avisa en caso de emergencia.
#[derive(Debug, Clone, PartialEq)]
pub struct ContactoConfianza {
    pub id: String,
    pub nombre: String,
    /// Teléfono en formato E.164, por ejemplo `+56912345678`.
    pub telefono: String,
    /// Recibe la alerta cuando se activa el botón de pánico.
    pub avisar_en_sos: bool,
    /// Puede ver la ruta compartida en tiempo real.
    pub ver_ruta: bool,
}

/// Normaliza un número de teléfono a E.164. Si no trae código de país,
/// se asume Chile (+56).
#[flutter_rust_bridge::frb(sync)]
pub fn normalizar_telefono(entrada: String) -> Result<String> {
    let tiene_mas = entrada.trim_start().starts_with('+');
    let digitos: String = entrada.chars().filter(|c| c.is_ascii_digit()).collect();

    let numero = if tiene_mas {
        digitos
    } else if digitos.starts_with("56") && digitos.len() == 11 {
        digitos
    } else if digitos.len() == 9 {
        format!("56{digitos}")
    } else {
        return Err(anyhow!("número de teléfono no reconocido"));
    };

    if !(8..=15).contains(&numero.len()) {
        return Err(anyhow!("el número debe tener entre 8 y 15 dígitos"));
    }
    Ok(format!("+{numero}"))
}

/// Valida y normaliza un contacto antes de guardarlo.
#[flutter_rust_bridge::frb(sync)]
pub fn validar_contacto(contacto: ContactoConfianza) -> Result<ContactoConfianza> {
    let nombre = contacto.nombre.trim().to_string();
    if nombre.is_empty() {
        return Err(anyhow!("el nombre no puede estar vacío"));
    }
    Ok(ContactoConfianza {
        nombre,
        telefono: normalizar_telefono(contacto.telefono)?,
        ..contacto
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn normaliza_celular_chileno() {
        assert_eq!(normalizar_telefono("9 1234 5678".into()).unwrap(), "+56912345678");
        assert_eq!(normalizar_telefono("56912345678".into()).unwrap(), "+56912345678");
        assert_eq!(normalizar_telefono("+54 9 11 2345 6789".into()).unwrap(), "+5491123456789");
    }

    #[test]
    fn rechaza_numero_invalido() {
        assert!(normalizar_telefono("123".into()).is_err());
    }
}
