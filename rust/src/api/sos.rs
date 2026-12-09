//! Botón de pánico: arma el mensaje de alerta que se envía a los contactos.
//!
//! El envío real (SMS, notificación, servicio en segundo plano) lo hace
//! Flutter con plugins de cada plataforma.

use super::contactos::ContactoConfianza;
use super::ubicacion::{enlace_mapa, PuntoGeo};

/// Alerta lista para enviar.
#[derive(Debug, Clone)]
pub struct AlertaSos {
    pub mensaje: String,
    /// Teléfonos (E.164) que deben recibir la alerta.
    pub destinatarios: Vec<String>,
}

/// Construye la alerta SOS con la ubicación (si existe) y la lista de
/// contactos que tienen activado `avisar_en_sos`.
#[flutter_rust_bridge::frb(sync)]
pub fn crear_alerta_sos(
    nombre_usuaria: String,
    ubicacion: Option<PuntoGeo>,
    contactos: Vec<ContactoConfianza>,
) -> AlertaSos {
    let mut mensaje = format!("🚨 {nombre_usuaria} activó una alerta de emergencia y necesita ayuda.");
    match ubicacion {
        Some(p) => mensaje.push_str(&format!(" Última ubicación: {}", enlace_mapa(p))),
        None => mensaje.push_str(" Ubicación no disponible."),
    }
    let destinatarios = contactos
        .into_iter()
        .filter(|c| c.avisar_en_sos)
        .map(|c| c.telefono)
        .collect();
    AlertaSos { mensaje, destinatarios }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn solo_avisa_a_contactos_sos() {
        let c = |tel: &str, sos| ContactoConfianza {
            id: tel.into(),
            nombre: "X".into(),
            telefono: tel.into(),
            avisar_en_sos: sos,
            ver_ruta: false,
        };
        let a = crear_alerta_sos(
            "Ana".into(),
            None,
            vec![c("+56911111111", true), c("+56922222222", false)],
        );
        assert_eq!(a.destinatarios, vec!["+56911111111"]);
        assert!(a.mensaje.contains("Ana"));
    }
}
