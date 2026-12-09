//! Ubicación y ruta compartida.
//!
//! El GPS se lee en Flutter (plugin `geolocator`); aquí vive la lógica
//! compartida: distancias, enlaces y detección de desvíos.

/// Un punto geográfico con marca de tiempo (milisegundos desde época Unix).
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct PuntoGeo {
    pub latitud: f64,
    pub longitud: f64,
    pub marca_tiempo_ms: i64,
}

const RADIO_TIERRA_M: f64 = 6_371_000.0;

/// Distancia en metros entre dos puntos (fórmula de Haversine).
#[flutter_rust_bridge::frb(sync)]
pub fn distancia_metros(a: PuntoGeo, b: PuntoGeo) -> f64 {
    let (lat1, lat2) = (a.latitud.to_radians(), b.latitud.to_radians());
    let dlat = lat2 - lat1;
    let dlon = (b.longitud - a.longitud).to_radians();
    let h = (dlat / 2.0).sin().powi(2) + lat1.cos() * lat2.cos() * (dlon / 2.0).sin().powi(2);
    2.0 * RADIO_TIERRA_M * h.sqrt().asin()
}

/// Enlace de mapa para compartir la posición por SMS o mensajería.
#[flutter_rust_bridge::frb(sync)]
pub fn enlace_mapa(punto: PuntoGeo) -> String {
    format!(
        "https://maps.google.com/?q={:.6},{:.6}",
        punto.latitud, punto.longitud
    )
}

/// Indica si la posición actual se alejó más de `tolerancia_m` metros de
/// todos los puntos de la ruta planificada.
#[flutter_rust_bridge::frb(sync)]
pub fn fuera_de_ruta(actual: PuntoGeo, ruta: Vec<PuntoGeo>, tolerancia_m: f64) -> bool {
    !ruta.is_empty()
        && ruta
            .into_iter()
            .all(|p| distancia_metros(actual, p) > tolerancia_m)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn p(lat: f64, lon: f64) -> PuntoGeo {
        PuntoGeo { latitud: lat, longitud: lon, marca_tiempo_ms: 0 }
    }

    #[test]
    fn distancia_santiago_valparaiso() {
        let d = distancia_metros(p(-33.4489, -70.6693), p(-33.0472, -71.6127));
        assert!((d - 98_000.0).abs() < 5_000.0, "{d}");
    }

    #[test]
    fn detecta_desvio() {
        let ruta = vec![p(-33.4489, -70.6693), p(-33.4500, -70.6700)];
        assert!(!fuera_de_ruta(p(-33.4490, -70.6694), ruta.clone(), 100.0));
        assert!(fuera_de_ruta(p(-33.5, -70.7), ruta, 100.0));
    }
}
