import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

/// Grabación de evidencia (audio).
///
/// [detener] devuelve la **ruta** del archivo grabado, no su contenido: así
/// el núcleo Rust calcula la huella leyendo el archivo por partes, sin copiar
/// el audio a la memoria de Dart ni cruzarlo por el puente.
abstract class ServicioGrabacion {
  /// Indica si se puede grabar (permiso de micrófono concedido).
  Future<bool> tienePermiso();

  Future<void> iniciar();

  /// Termina la grabación y devuelve la ruta del archivo.
  Future<String> detener();
}

/// Graba audio AAC (.m4a) con el plugin `record` en la carpeta privada de
/// la app, subcarpeta `evidencia/`.
class ServicioGrabacionAudio implements ServicioGrabacion {
  final _grabadora = AudioRecorder();

  @override
  Future<bool> tienePermiso() => _grabadora.hasPermission(request: false);

  @override
  Future<void> iniciar() async {
    final base = await getApplicationDocumentsDirectory();
    final carpeta = Directory('${base.path}/evidencia');
    await carpeta.create(recursive: true);
    final ruta =
        '${carpeta.path}/audio_${DateTime.now().millisecondsSinceEpoch}.m4a';
    await _grabadora.start(
      const RecordConfig(encoder: AudioEncoder.aacLc, bitRate: 64000),
      path: ruta,
    );
  }

  @override
  Future<String> detener() async {
    final ruta = await _grabadora.stop();
    if (ruta == null) throw StateError('No había una grabación en curso.');
    return ruta;
  }
}

class ServicioGrabacionSimulado implements ServicioGrabacion {
  @override
  Future<bool> tienePermiso() async => true;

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
