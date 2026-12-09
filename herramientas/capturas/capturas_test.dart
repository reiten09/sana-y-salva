// Capturas de las pantallas principales, para comparar el diseño.
//
// No es una prueba de regresión: genera PNG en herramientas/capturas/salida/.
// Está fuera de test/ para que `flutter test` no la corra.
//   cd rust && cargo build
//   flutter test herramientas/capturas --update-goldens
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:app_segura/app/app.dart';
import 'package:app_segura/app/tema.dart';
import 'package:app_segura/funciones/contactos/repositorio_contactos.dart';
import 'package:app_segura/funciones/cuenta/pantallas_cuenta.dart';
import 'package:app_segura/funciones/perfil/repositorio_perfil.dart';
import 'package:app_segura/servicios/almacen_seguro.dart';
import 'package:app_segura/servicios/servicios.dart';
import 'package:app_segura/src/rust/frb_generated.dart';

const _lib = 'rust/target/debug/libnucleo_seguro.so';

Future<void> _cargarFuente(String familia, List<String> archivos) async {
  final cargador = FontLoader(familia);
  for (final a in archivos) {
    final bytes = File(a).readAsBytesSync();
    cargador.addFont(Future.value(ByteData.sublistView(bytes)));
  }
  await cargador.load();
}

Future<void> _cargarFuentes() async {
  final sdk = Platform.environment['FLUTTER_ROOT']!;
  final fuentesSdk = '$sdk/bin/cache/artifacts/material_fonts';
  await _cargarFuente('Roboto', [
    for (final p in ['Regular', 'Medium', 'Bold']) '$fuentesSdk/Roboto-$p.ttf',
  ]);
  await _cargarFuente('MaterialIcons', [
    '$fuentesSdk/MaterialIcons-Regular.otf',
  ]);
  final propias = Directory('assets/fuentes');
  if (propias.existsSync()) {
    for (final familia in ['Fraunces', 'Manrope']) {
      final archivos = propias
          .listSync()
          .map((f) => f.path)
          .where((p) => p.contains('$familia-') && p.endsWith('.ttf'))
          .toList();
      await _cargarFuente(familia, archivos);
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (_) async => Directory.systemTemp.createTempSync('capturas').path,
      );

  setUpAll(() async {
    await RustLib.init(externalLibrary: ExternalLibrary.open(_lib));
    await _cargarFuentes();
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    final almacen = AlmacenEnMemoria();
    almacen.datos['perfil.nombre'] = 'Camila';
    almacen.datos['contactos'] =
        '[{"id":"1","nombre":"Mamá","telefono":"+56 9 8765 4321"},'
        '{"id":"2","nombre":"Valentina Rojas","telefono":"+56 9 1234 5678"},'
        '{"id":"3","nombre":"Josefa (hermana)","telefono":"+56 9 5555 0101"}]';
    Servicios.almacen = almacen;
    await RepositorioContactos.instancia.cargar();
    await RepositorioPerfil.instancia.cargar();
  });

  Future<void> tamanoTelefono(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
  }

  Widget app(Widget hijo, Brightness brillo) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: crearTema(brillo),
    home: hijo,
  );

  Future<void> capturar(WidgetTester tester, String nombre) async {
    await tester.pump(const Duration(milliseconds: 600));
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('salida/$nombre.png'),
    );
    // Deja correr los temporizadores pendientes (mapa, animaciones).
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
  }

  const pestanas = ['panico', 'contactos', 'mensajes', 'ruta', 'evidencia'];

  for (final brillo in Brightness.values) {
    final modo = brillo == Brightness.light ? 'claro' : 'oscuro';

    for (var i = 0; i < pestanas.length; i++) {
      testWidgets('${pestanas[i]} $modo', (tester) async {
        await tamanoTelefono(tester);
        await tester.pumpWidget(app(const Inicio(), brillo));
        await tester.pump();
        if (i > 0) {
          await tester.tap(find.byType(NavigationDestination).at(i));
          await tester.pump(const Duration(milliseconds: 400));
        }
        await capturar(tester, '${i + 1}-${pestanas[i]}-$modo');
      });
    }

    testWidgets('crear cuenta $modo', (tester) async {
      await tamanoTelefono(tester);
      await tester.pumpWidget(app(const PantallaCrearCuenta(), brillo));
      await capturar(tester, '6-crear-cuenta-$modo');
    });

    testWidgets('iniciar sesion $modo', (tester) async {
      await tamanoTelefono(tester);
      await tester.pumpWidget(app(const PantallaIniciarSesion(), brillo));
      await capturar(tester, '7-iniciar-sesion-$modo');
    });
  }
}
