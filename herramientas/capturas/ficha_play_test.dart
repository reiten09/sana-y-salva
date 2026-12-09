// Vive fuera de test/, así que el analizador no la reconoce como prueba.
// ignore_for_file: invalid_use_of_visible_for_testing_member

// Capturas para la ficha de Google Play (1080x1920, sin servidor).
//
// Datos ficticios: perfil "Camila" y contactos +56 9 0000 00xx.
// Genera PNG en herramientas/capturas/salida/play/ (git lo ignora):
//   cd rust && cargo build
//   flutter test herramientas/capturas/ficha_play_test.dart --update-goldens
// Luego se copian a %USERPROFILE%\Documents\SanaySalva-play\capturas\.
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:app_segura/app/app.dart';
import 'package:app_segura/app/tema.dart';
import 'package:app_segura/funciones/contactos/repositorio_contactos.dart';
import 'package:app_segura/funciones/mensajes/modelos.dart';
import 'package:app_segura/funciones/mensajes/pantallas_mensajes.dart';
import 'package:app_segura/funciones/mensajes/repositorio_mensajes.dart';
import 'package:app_segura/funciones/patrones/ajustes_patrones.dart';
import 'package:app_segura/funciones/patrones/pantalla_patrones.dart';
import 'package:app_segura/funciones/perfil/repositorio_perfil.dart';
import 'package:app_segura/funciones/seguridad/numeros_ayuda.dart';
import 'package:app_segura/funciones/seguridad/pantallas_seguridad.dart';
import 'package:app_segura/servicios/almacen_seguro.dart';
import 'package:app_segura/servicios/servicios.dart';
import 'package:app_segura/src/rust/frb_generated.dart';

String get _lib => Platform.isWindows
    ? 'rust/target/debug/nucleo_seguro.dll'
    : Platform.isMacOS
    ? 'rust/target/debug/libnucleo_seguro.dylib'
    : 'rust/target/debug/libnucleo_seguro.so';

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
        '[{"id":"1","nombre":"Mamá","telefono":"+56 9 0000 0001"},'
        '{"id":"2","nombre":"Josefa","telefono":"+56 9 0000 0002"},'
        '{"id":"3","nombre":"Daniela","telefono":"+56 9 0000 0003"}]';
    Servicios.almacen = almacen;
    await RepositorioContactos.instancia.cargar();
    await RepositorioPerfil.instancia.cargar();
    _cargarChatsDemo();
  });

  // 1080x1920 px: Play no acepta capturas de más de 2:1.
  Future<void> tamanoTelefono(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 1920);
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
      matchesGoldenFile('salida/play/$nombre.png'),
    );
    // Deja correr los temporizadores pendientes (mapa, animaciones).
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
  }

  Future<void> pestana(
    WidgetTester tester,
    int i,
    String nombre, {
    Brightness brillo = Brightness.light,
    double desplazar = 0,
  }) async {
    await tamanoTelefono(tester);
    await tester.pumpWidget(app(const Inicio(), brillo));
    await tester.pump();
    // El logo es una imagen de assets: hay que cargarla antes de capturar.
    await tester.runAsync(() async {
      for (final e in find.byType(Image).evaluate()) {
        await precacheImage((e.widget as Image).image, e);
      }
    });
    await tester.pump();
    if (desplazar != 0) {
      await tester.drag(find.byType(Scrollable).first, Offset(0, -desplazar));
      await tester.pump(const Duration(milliseconds: 400));
    }
    if (i > 0) {
      await tester.tap(find.byType(NavigationDestination).at(i));
      await tester.pump(const Duration(milliseconds: 400));
    }
    await capturar(tester, nombre);
  }

  testWidgets('01 inicio', (t) => pestana(t, 0, '01-inicio'));
  testWidgets('02 contactos', (t) => pestana(t, 1, '02-contactos'));
  // La pestaña Ruta no va: sin red el mapa sale como una cuadrícula vacía.
  testWidgets(
    '03 herramientas de seguridad',
    (t) => pestana(t, 0, '03-herramientas', desplazar: 900),
  );
  testWidgets('04 evidencia', (t) => pestana(t, 4, '04-evidencia'));

  testWidgets('05 mensajes', (tester) async {
    await tamanoTelefono(tester);
    await tester.pumpWidget(
      app(const PantallaChat(conversacion: 'directo'), Brightness.light),
    );
    await capturar(tester, '05-mensajes');
  });

  testWidgets('06 avisame si no llego', (tester) async {
    await tamanoTelefono(tester);
    await tester.pumpWidget(app(const PantallaLlegada(), Brightness.light));
    await capturar(tester, '06-llegada');
  });

  testWidgets('07 numeros de ayuda', (tester) async {
    await tamanoTelefono(tester);
    await tester.pumpWidget(
      app(const PantallaNumerosAyuda(), Brightness.light),
    );
    await capturar(tester, '07-numeros-ayuda');
  });

  testWidgets('08 atajos con botones', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await tamanoTelefono(tester);
    await AjustesPatrones.instancia.cargar();
    await tester.pumpWidget(app(const PantallaPatrones(), Brightness.light));
    await capturar(tester, '08-atajos');
  });

  testWidgets(
    '09 inicio oscuro',
    (t) => pestana(t, 0, '09-inicio-oscuro', brillo: Brightness.dark),
  );
}

/// Chat de ejemplo (sin servidor). Sin emojis: el test no tiene fuente de
/// emojis y saldrían como cuadros.
void _cargarChatsDemo() {
  final ahora = DateTime.now();
  DateTime hace(int min) => ahora.subtract(Duration(minutes: min));
  Integrante i(String u) => Integrante(usuaria: u, admin: false, desdeEpoca: 0);
  Mensaje m(int id, String de, int min, String texto) => Mensaje(
    id: id,
    conversacion: 'directo',
    de: de,
    creado: hace(min),
    texto: texto,
    estado: EstadoEnvio.enviado,
  );

  final directo = Conversacion(
    id: 'directo',
    tipo: TipoConversacion.directa,
    epoca: 1,
    requiereRotacion: false,
    actualizada: hace(1),
    integrantes: [i('yo'), i('jose')],
    lecturas: {'yo': 8, 'jose': 7},
  );
  final mensajes = [
    m(1, 'jose', 45, 'Hoy salgo a las 7 de la pega'),
    m(2, 'jose', 44, '¿Caminamos juntas al metro?'),
    m(3, 'yo', 30, 'Dale, te espero en la entrada'),
    m(4, 'yo', 29, 'Te comparto mi trayecto cuando salga'),
    m(5, 'jose', 10, 'Perfecto, nos vemos ahí'),
    m(6, 'yo', 3, 'Voy saliendo'),
    m(7, 'jose', 2, 'Te sigo en el mapa'),
    m(8, 'yo', 1, 'Llego en 10 minutos'),
  ];
  directo
    ..ultimo = mensajes.last
    ..ultimoId = 8;

  RepositorioMensajes.instancia.cargarDemo(
    yo: 'yo',
    perfiles: const [
      Perfil(id: 'yo', usuario: 'camila'),
      Perfil(id: 'jose', usuario: 'josefa'),
    ],
    conversaciones: [directo],
    mensajes: {'directo': mensajes},
    reacciones: const {},
  );
}
