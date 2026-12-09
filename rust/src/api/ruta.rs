//! Trayecto compartido: decide cuándo avisar a los contactos y arma los
//! mensajes de inicio, actualización y llegada.
//!
//! Sin servidor propio, la ruta se comparte por SMS: un aviso al empezar,
//! actualizaciones cuando la usuaria se mueve lo suficiente o pasa cierto
//! tiempo, y un aviso al llegar.

use super::ubicacion::{distancia_metros, enlace_mapa, PuntoGeo};

/// Reglas para enviar actualizaciones.
#[derive(Debug, Clone, Copy)]
pub struct ReglasActualizacion {
    /// Enviar si se movió al menos esta distancia desde el último aviso.
    pub distancia_minima_m: f64,
    /// Enviar si pasó este tiempo desde el último aviso, aunque no se moviera.
    pub intervalo_maximo_ms: i64,
    /// Nunca enviar dos avisos con menos de este tiempo entre ellos.
    pub intervalo_minimo_ms: i64,
}

/// Valores por defecto: 500 m, cada 10 min como máximo y 2 min como mínimo.
#[flutter_rust_bridge::frb(sync)]
pub fn reglas_por_defecto() -> ReglasActualizacion {
    ReglasActualizacion {
        distancia_minima_m: 500.0,
        intervalo_maximo_ms: 10 * 60 * 1000,
        intervalo_minimo_ms: 2 * 60 * 1000,
    }
}

/// Indica si corresponde enviar una actualización con la posición `actual`.
#[flutter_rust_bridge::frb(sync)]
pub fn debe_enviar_actualizacion(
    ultimo_aviso: PuntoGeo,
    actual: PuntoGeo,
    reglas: ReglasActualizacion,
) -> bool {
    let transcurrido = actual.marca_tiempo_ms - ultimo_aviso.marca_tiempo_ms;
    if transcurrido < reglas.intervalo_minimo_ms {
        return false;
    }
    transcurrido >= reglas.intervalo_maximo_ms
        || distancia_metros(ultimo_aviso, actual) >= reglas.distancia_minima_m
}

/// Distancia total recorrida en metros.
#[flutter_rust_bridge::frb(sync)]
pub fn distancia_recorrida(puntos: Vec<PuntoGeo>) -> f64 {
    puntos
        .windows(2)
        .map(|w| distancia_metros(w[0], w[1]))
        .sum()
}

fn con_ubicacion(texto: String, punto: Option<PuntoGeo>) -> String {
    match punto {
        Some(p) => format!("{texto} Ubicación: {}", enlace_mapa(p)),
        None => texto,
    }
}

#[flutter_rust_bridge::frb(sync)]
pub fn mensaje_inicio_trayecto(nombre: String, punto: Option<PuntoGeo>) -> String {
    con_ubicacion(
        format!("📍 {nombre} comenzó un trayecto y te compartirá su ubicación hasta llegar."),
        punto,
    )
}

#[flutter_rust_bridge::frb(sync)]
pub fn mensaje_actualizacion(nombre: String, punto: PuntoGeo) -> String {
    con_ubicacion(format!("📍 {nombre} sigue en camino."), Some(punto))
}

#[flutter_rust_bridge::frb(sync)]
pub fn mensaje_llegada(nombre: String, punto: Option<PuntoGeo>) -> String {
    con_ubicacion(format!("✅ {nombre} llegó bien a su destino."), punto)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn p(lat: f64, ms: i64) -> PuntoGeo {
        PuntoGeo { latitud: lat, longitud: -70.6693, marca_tiempo_ms: ms }
    }

    #[test]
    fn respeta_intervalos_y_distancia() {
        let r = reglas_por_defecto();
        let min = 60 * 1000;
        // Se movió ~1 km pero pasó solo 1 minuto: no.
        assert!(!debe_enviar_actualizacion(p(-33.44, 0), p(-33.45, min), r));
        // Se movió ~1 km y pasaron 3 minutos: sí.
        assert!(debe_enviar_actualizacion(p(-33.44, 0), p(-33.45, 3 * min), r));
        // Quieta 5 minutos: no.
        assert!(!debe_enviar_actualizacion(p(-33.44, 0), p(-33.44, 5 * min), r));
        // Quieta 10 minutos: sí.
        assert!(debe_enviar_actualizacion(p(-33.44, 0), p(-33.44, 10 * min), r));
    }

    #[test]
    fn suma_distancia() {
        let d = distancia_recorrida(vec![p(-33.44, 0), p(-33.45, 0), p(-33.46, 0)]);
        assert!((d - 2224.0).abs() < 20.0, "{d}");
        assert_eq!(distancia_recorrida(vec![]), 0.0);
    }

    #[test]
    fn mensajes() {
        assert!(mensaje_llegada("Ana".into(), None).contains("Ana llegó bien"));
        assert!(mensaje_actualizacion("Ana".into(), p(-33.44, 0)).contains("maps.google.com"));
    }
}
