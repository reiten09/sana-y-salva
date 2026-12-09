import 'dart:typed_data';

/// Grabación de evidencia (audio o video).
///
/// Pendiente: implementar con `record` (audio) y `camera` (video), y
/// guardar los archivos cifrados con el núcleo Rust.
abstract class ServicioGrabacion {
  Future<void> iniciar();
  Future<Uint8List> detener();
}

class ServicioGrabacionSimulado implements ServicioGrabacion {
  @override
  Future<void> iniciar() async {}

  @override
  Future<Uint8List> detener() async =>
      Uint8List.fromList('grabacion de prueba'.codeUnits);
}
