// Mide el costo de cruzar el puente Dart ↔ Rust en la computadora.
//
// Requiere el núcleo compilado: `cd rust && cargo build --release`.
// Ejecutar con: `flutter test test/rendimiento --run-skipped`
@Tags(['rendimiento'])
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:app_segura/src/rust/api/cifrado.dart';
import 'package:app_segura/src/rust/api/contactos.dart';
import 'package:app_segura/src/rust/api/evidencia.dart';
import 'package:app_segura/src/rust/api/inicio.dart';
import 'package:app_segura/src/rust/api/sos.dart';
import 'package:app_segura/src/rust/api/ubicacion.dart';
import 'package:app_segura/src/rust/frb_generated.dart';

const _repeticiones = 2000;

/// Devuelve microsegundos por llamada (mediana de 5 rondas).
Future<double> _medir(
  String nombre,
  Future<void> Function() f, {
  int repeticiones = _repeticiones,
}) async {
  for (var i = 0; i < repeticiones ~/ 10; i++) {
    await f(); // calentamiento
  }
  final rondas = <double>[];
  for (var r = 0; r < 5; r++) {
    final sw = Stopwatch()..start();
    for (var i = 0; i < repeticiones; i++) {
      await f();
    }
    rondas.add(sw.elapsedMicroseconds / repeticiones);
  }
  rondas.sort();
  final us = rondas[2];
  // ignore: avoid_print
  print('${nombre.padRight(42)} ${us.toStringAsFixed(2).padLeft(10)} µs');
  return us;
}

void main() {
  final lib = File('rust/target/release/libnucleo_seguro.so');
  final disponible =
      lib.existsSync() ||
      File('rust/target/release/libnucleo_seguro.dylib').existsSync();

  setUpAll(() async {
    if (disponible) await RustLib.init();
  });

  test(
    'costo del puente',
    () async {
      final punto = PuntoGeo(
        latitud: -33.4489,
        longitud: -70.6693,
        marcaTiempoMs: 0,
      );
      final contactos = [
        for (var i = 0; i < 5; i++)
          ContactoConfianza(
            id: '$i',
            nombre: 'Contacto $i',
            telefono: '+5691234567$i',
            avisarEnSos: true,
            verRuta: true,
          ),
      ];
      final ruta = [
        for (var i = 0; i < 1000; i++)
          PuntoGeo(
            latitud: -33.4 + i * 1e-4,
            longitud: -70.6,
            marcaTiempoMs: 0,
          ),
      ];
      final clave = generarClave();
      final datos1k = Uint8List(1024);
      final cifrado1k = cifrar(clave: clave, datos: datos1k);
      final archivo1mb = Uint8List(1024 * 1024);
      final ruta1mb = '${Directory.systemTemp.path}/puente_bench_1mb.bin';
      File(ruta1mb).writeAsBytesSync(archivo1mb);

      await _medir(
        'sync  versionNucleo (llamada vacía)',
        () async => versionNucleo(),
      );
      await _medir(
        'sync  normalizarTelefono',
        () async => normalizarTelefono(entrada: '9 1234 5678'),
      );
      await _medir(
        'sync  distanciaMetros',
        () async => distanciaMetros(a: punto, b: punto),
      );
      await _medir(
        'sync  crearAlertaSos (5 contactos)',
        () async => crearAlertaSos(
          nombreUsuaria: 'Ana',
          ubicacion: punto,
          contactos: contactos,
        ),
      );
      await _medir(
        'sync  fueraDeRuta (1000 puntos)',
        () async => fueraDeRuta(actual: punto, ruta: ruta, toleranciaM: 50),
      );
      await _medir('sync  generarClave', () async => generarClave());
      await _medir(
        'sync  cifrar 1 KB',
        () async => cifrar(clave: clave, datos: datos1k),
      );
      await _medir(
        'sync  descifrar 1 KB',
        () async => descifrar(clave: clave, mensaje: cifrado1k),
      );
      await _medir(
        'async registrarEvidencia 1 MB (bytes)',
        () => registrarEvidencia(
          tipo: TipoEvidencia.audio,
          contenido: archivo1mb,
          creadoMs: 0,
        ),
        repeticiones: 200,
      );
      await _medir(
        'async registrarEvidenciaArchivo 1 MB (ruta)',
        () => registrarEvidenciaArchivo(
          tipo: TipoEvidencia.audio,
          ruta: ruta1mb,
          creadoMs: 0,
        ),
        repeticiones: 200,
      );
    },
    skip: disponible
        ? false
        : 'Compila el núcleo: cd rust && cargo build --release',
  );
}
