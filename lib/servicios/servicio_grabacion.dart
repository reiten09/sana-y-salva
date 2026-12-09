import 'dart:io';

/// Grabación de evidencia (audio o video).
///
/// [detener] devuelve la **ruta** del archivo grabado, no su contenido: así
/// el núcleo Rust calcula la huella leyendo el archivo por partes, sin copiar
/// un video de cientos de MB a la memoria de Dart ni cruzarlo por el puente.
///
/// Pendiente: implementar con `record` (audio) y `camera` (video), que ya
/// graban a un archivo y devuelven su ruta.
abstract class ServicioGrabacion {
  Future<void> iniciar();

  /// Termina la grabación y devuelve la ruta del archivo.
  Future<String> detener();
}

class ServicioGrabacionSimulado implements ServicioGrabacion {
  @override
  Future<void> iniciar() async {}

  @override
  Future<String> detener() async {
    final archivo = File(
      '${Directory.systemTemp.path}/evidencia_'
      '${DateTime.now().microsecondsSinceEpoch}.m4a',
    );
    await archivo.writeAsString('grabacion de prueba');
    return archivo.path;
  }
}
