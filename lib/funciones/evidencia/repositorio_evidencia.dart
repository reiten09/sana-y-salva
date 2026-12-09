import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../servicios/servicios.dart';

/// Un audio grabado, con la huella SHA-256 que calculó el núcleo Rust.
class EvidenciaGuardada {
  const EvidenciaGuardada({
    required this.ruta,
    required this.huellaSha256,
    required this.tamanoBytes,
    required this.creadoMs,
  });

  /// Archivo en la carpeta privada de la app.
  final String ruta;
  final String huellaSha256;
  final int tamanoBytes;
  final int creadoMs;

  Map<String, dynamic> aJson() => {
    'ruta': ruta,
    'huella': huellaSha256,
    'tamano': tamanoBytes,
    'creado': creadoMs,
  };

  static EvidenciaGuardada deJson(Map<String, dynamic> m) => EvidenciaGuardada(
    ruta: m['ruta'] as String,
    huellaSha256: m['huella'] as String,
    tamanoBytes: (m['tamano'] as num).toInt(),
    creadoMs: (m['creado'] as num).toInt(),
  );
}

/// Lista de evidencias grabadas, guardada cifrada en el teléfono para que
/// los audios sigan disponibles (y se puedan enviar) al volver a abrir la app.
class RepositorioEvidencia extends ChangeNotifier {
  RepositorioEvidencia._();
  static final instancia = RepositorioEvidencia._();

  static const _clave = 'evidencias';

  final List<EvidenciaGuardada> _evidencias = [];

  /// La más reciente primero.
  List<EvidenciaGuardada> get evidencias => List.unmodifiable(_evidencias);

  Future<void>? _carga;
  Future<void> get listo => _carga ?? Future.value();

  Future<void> cargar() => _carga ??= _cargar();

  Future<void> _cargar() async {
    final json = await Servicios.almacen.leer(_clave);
    _evidencias.clear();
    if (json != null) {
      for (final m in (jsonDecode(json) as List).cast<Map<String, dynamic>>()) {
        final e = EvidenciaGuardada.deJson(m);
        // Si el sistema borró el archivo, no se muestra.
        if (File(e.ruta).existsSync()) _evidencias.add(e);
      }
    }
    notifyListeners();
  }

  Future<void> _guardar() => Servicios.almacen.escribir(
    _clave,
    jsonEncode([for (final e in _evidencias) e.aJson()]),
  );

  Future<void> agregar(EvidenciaGuardada e) async {
    await cargar();
    _evidencias.insert(0, e);
    notifyListeners();
    await _guardar();
  }
}
