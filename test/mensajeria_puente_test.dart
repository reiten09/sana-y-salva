// Prueba el cifrado de la mensajería a través del puente Dart ↔ Rust.
//
// Necesita la librería del núcleo compilada para el computador:
//   cd rust && cargo build --release
// Si no está, la prueba se salta.
import 'dart:io';

import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app_segura/src/rust/api/mensajeria.dart';
import 'package:app_segura/src/rust/frb_generated.dart';

const _lib = 'rust/target/release/libnucleo_seguro.so';

void main() {
  final hayLib = File(_lib).existsSync();

  setUpAll(() async {
    if (hayLib) {
      await RustLib.init(externalLibrary: ExternalLibrary.open(_lib));
    }
  });

  test(
    'grupo de tres con rotación de clave',
    () {
      final cuentaAna = nuevaClaveConversacion(); // 32 bytes al azar
      final ana = generarIdentidad(claveCuenta: cuentaAna, usuario: 'ana');
      final bea = generarIdentidad(
        claveCuenta: nuevaClaveConversacion(),
        usuario: 'bea',
      );
      final eva = generarIdentidad(
        claveCuenta: nuevaClaveConversacion(),
        usuario: 'eva',
      );
      const conv = '0f8c1a2e-1111-4222-8333-444455556666';

      // En un teléfono nuevo, Ana recupera la misma identidad.
      final otraVez = abrirIdentidad(
        claveCuenta: cuentaAna,
        usuario: 'ana',
        clavePrivadaEnvuelta: ana.clavePrivadaEnvuelta,
      );
      expect(otraVez.clavePublica, ana.clavePublica);

      final k1 = nuevaClaveConversacion();
      final sobreEva = envolverClavePara(
        clavePublica: eva.clavePublica,
        claveConversacion: k1,
        conversacion: conv,
        epoca: 1,
        destinataria: 'eva',
      );
      final k1Eva = abrirClaveConversacion(
        clavePrivada: eva.clavePrivada,
        claveEnvuelta: sobreEva,
        conversacion: conv,
        epoca: 1,
        destinataria: 'eva',
      );
      final m = cifrarMensaje(
        claveConversacion: k1,
        texto: 'hola 🌸',
        conversacion: conv,
        epoca: 1,
        remitente: 'ana',
      );
      expect(
        descifrarMensaje(
          claveConversacion: k1Eva,
          cifrado: m,
          conversacion: conv,
          epoca: 1,
          remitente: 'ana',
        ),
        'hola 🌸',
      );
      // Bea no puede abrir el sobre de Eva.
      expect(
        () => abrirClaveConversacion(
          clavePrivada: bea.clavePrivada,
          claveEnvuelta: sobreEva,
          conversacion: conv,
          epoca: 1,
          destinataria: 'eva',
        ),
        throwsA(anything),
      );

      // Eva sale: la época 2 usa otra clave que ella no tiene.
      final k2 = nuevaClaveConversacion();
      final m2 = cifrarMensaje(
        claveConversacion: k2,
        texto: 'sin eva',
        conversacion: conv,
        epoca: 2,
        remitente: 'ana',
      );
      expect(
        () => descifrarMensaje(
          claveConversacion: k1Eva,
          cifrado: m2,
          conversacion: conv,
          epoca: 2,
          remitente: 'ana',
        ),
        throwsA(anything),
      );

      expect(
        codigoSeguridad(
          clavePublicaA: ana.clavePublica,
          clavePublicaB: bea.clavePublica,
        ),
        codigoSeguridad(
          clavePublicaA: bea.clavePublica,
          clavePublicaB: ana.clavePublica,
        ),
      );
    },
    skip: hayLib
        ? false
        : 'Compila primero el núcleo: cd rust && cargo build --release',
  );
}
