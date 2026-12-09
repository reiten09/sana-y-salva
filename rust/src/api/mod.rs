//! API pública del núcleo Rust.
//!
//! Todo lo que esté en este módulo (y sus submódulos) se expone a Dart
//! mediante `flutter_rust_bridge`. Tras modificar una firma pública ejecuta:
//!
//! ```bash
//! flutter_rust_bridge_codegen generate
//! ```

pub mod cifrado;
pub mod contactos;
pub mod cuentas;
pub mod evidencia;
pub mod inicio;
pub mod mensajeria;
pub mod ruta;
pub mod sos;
pub mod ubicacion;
