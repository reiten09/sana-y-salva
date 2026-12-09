//! Inicialización del núcleo y utilidades generales.

/// Se ejecuta automáticamente al llamar `RustLib.init()` desde Dart.
#[flutter_rust_bridge::frb(init)]
pub fn init_app() {
    flutter_rust_bridge::setup_default_user_utils();
}

/// Versión del núcleo Rust (útil para diagnóstico desde la app).
#[flutter_rust_bridge::frb(sync)]
pub fn version_nucleo() -> String {
    env!("CARGO_PKG_VERSION").to_string()
}
