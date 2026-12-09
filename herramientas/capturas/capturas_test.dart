// Vive fuera de test/, así que el analizador no la reconoce como prueba.
// ignore_for_file: invalid_use_of_visible_for_testing_member

// Capturas de las pantallas principales, para comparar el diseño.
//
// No es una prueba de regresión: genera PNG en herramientas/capturas/salida/.
// Está fuera de test/ para que `flutter test` no la corra.
//   cd rust && cargo build
//   flutter test herramientas/capturas --update-goldens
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
import 'package:app_segura/funciones/cuenta/pantallas_cuenta.dart';
import 'package:app_segura/funciones/mensajes/modelos.dart';
import 'package:app_segura/funciones/mensajes/pantallas_mensajes.dart';
import 'package:app_segura/funciones/mensajes/repositorio_mensajes.dart';
import 'package:app_segura/funciones/patrones/ajustes_patrones.dart';
import 'package:app_segura/funciones/patrones/capa_cuenta_atras.dart';
import 'package:app_segura/funciones/patrones/controlador_patrones.dart';
import 'package:app_segura/funciones/patrones/detector_patrones.dart';
import 'package:app_segura/funciones/patrones/pantalla_patrones.dart';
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
    _cargarChatsDemo();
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

    testWidgets('lista de chats $modo', (tester) async {
      await tamanoTelefono(tester);
      await tester.pumpWidget(app(const PantallaMensajes(), brillo));
      await capturar(tester, '8-chats-$modo');
    });

    testWidgets('chat directo $modo', (tester) async {
      await tamanoTelefono(tester);
      await tester.pumpWidget(
        app(const PantallaChat(conversacion: 'directo'), brillo),
      );
      await capturar(tester, '9-chat-$modo');
    });

    testWidgets('chat grupo $modo', (tester) async {
      await tamanoTelefono(tester);
      await tester.pumpWidget(
        app(const PantallaChat(conversacion: 'grupo'), brillo),
      );
      await tester.pump();
      await tester.longPress(find.text('¿Alguien me acompaña al paradero?'));
      await tester.pump(const Duration(milliseconds: 500));
      await capturar(tester, '10-chat-grupo-reaccionar-$modo');
    });

    testWidgets('crear cuenta $modo', (tester) async {
      await tamanoTelefono(tester);
      await tester.pumpWidget(app(const PantallaCrearCuenta(), brillo));
      await capturar(tester, '6-crear-cuenta-$modo');
    });

    testWidgets('atajos con botones $modo', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      await tamanoTelefono(tester);
      await AjustesPatrones.instancia.cargar();
      await tester.pumpWidget(app(const PantallaPatrones(), brillo));
      await capturar(tester, '11-atajos-$modo');
    });

    testWidgets('cuenta atras $modo', (tester) async {
      await tamanoTelefono(tester);
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: crearTema(brillo),
          home: const Inicio(),
          builder: (context, child) => CapaCuentaAtras(child: child!),
        ),
      );
      ControladorPatrones.instancia.solicitar(AccionBoton.sos);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('salida/12-cuenta-atras-$modo.png'),
      );
      ControladorPatrones.instancia.cancelar();
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(minutes: 1));
    });

    testWidgets('iniciar sesion $modo', (tester) async {
      await tamanoTelefono(tester);
      await tester.pumpWidget(app(const PantallaIniciarSesion(), brillo));
      await capturar(tester, '7-iniciar-sesion-$modo');
    });
  }
}

/// Chats de ejemplo (sin servidor) para las capturas de la mensajería.
void _cargarChatsDemo() {
  final ahora = DateTime.now();
  final ayer = ahora.subtract(const Duration(days: 1));
  DateTime hace(int min, [DateTime? base]) =>
      (base ?? ahora).subtract(Duration(minutes: min));
  Integrante i(String u, {bool admin = false}) =>
      Integrante(usuaria: u, admin: admin, desdeEpoca: 0);
  Mensaje m(
    int id,
    String conv,
    String de,
    DateTime t,
    String texto, {
    EstadoEnvio estado = EstadoEnvio.enviado,
  }) => Mensaje(
    id: id,
    conversacion: conv,
    de: de,
    creado: t,
    texto: texto,
    estado: estado,
  );

  final directo = Conversacion(
    id: 'directo',
    tipo: TipoConversacion.directa,
    epoca: 1,
    requiereRotacion: false,
    actualizada: hace(2),
    integrantes: [i('yo'), i('vale')],
    lecturas: {'yo': 10, 'vale': 8},
  );
  final grupo = Conversacion(
    id: 'grupo',
    tipo: TipoConversacion.grupo,
    epoca: 1,
    requiereRotacion: false,
    actualizada: hace(30),
    integrantes: [i('yo', admin: true), i('vale'), i('jose'), i('mama')],
    lecturas: {'yo': 22, 'vale': 24, 'jose': 21},
  )..nombre = 'Vuelta a casa';
  final mamaChat = Conversacion(
    id: 'mama',
    tipo: TipoConversacion.directa,
    epoca: 1,
    requiereRotacion: false,
    actualizada: ayer,
    integrantes: [i('yo'), i('mama')],
    lecturas: {'yo': 30, 'mama': 31},
  );

  final directos = [
    m(1, 'directo', 'vale', hace(60 * 20, ayer), '¿Llegaste bien anoche?'),
    m(
      2,
      'directo',
      'yo',
      hace(60 * 20 - 3, ayer),
      'Sí, gracias por esperarme 💛',
    ),
    m(3, 'directo', 'vale', hace(40), 'Hoy salgo a las 7 de la pega'),
    m(4, 'directo', 'vale', hace(39), '¿Te paso a buscar y caminamos juntas?'),
    m(5, 'directo', 'yo', hace(20), 'Dale, te espero en la entrada del metro'),
    m(6, 'directo', 'yo', hace(19), 'Te comparto mi trayecto cuando salga'),
    m(8, 'directo', 'vale', hace(5), 'Perfecto, nos vemos ahí'),
    m(9, 'directo', 'yo', hace(2), 'Voy saliendo 🚶‍♀️'),
    Mensaje(
      id: 10,
      conversacion: 'directo',
      de: 'vale',
      creado: hace(1),
      texto:
          '🚨 Valentina activó una alerta de emergencia y necesita ayuda. '
          'Última ubicación: https://maps.google.com/?q=-33.448900,-70.669300',
      sos: true,
      enlace: 'https://maps.google.com/?q=-33.448900,-70.669300',
    ),
    m(
      -1,
      'directo',
      'yo',
      hace(0),
      'Llego en 10',
      estado: EstadoEnvio.enviando,
    ),
  ];
  final grupales = [
    m(20, 'grupo', 'jose', hace(70), 'Hoy me toca salir tarde de la U'),
    m(21, 'grupo', 'jose', hace(69), '¿Alguien me acompaña al paradero?'),
    m(22, 'grupo', 'vale', hace(50), 'Yo voy, salgo a la misma hora'),
    m(23, 'grupo', 'yo', hace(32), 'Avísenme cuando lleguen a casa'),
    m(24, 'grupo', 'yo', hace(30), 'Las quiero ❤️'),
  ];
  final mama = [
    m(30, 'mama', 'mama', hace(60, ayer), 'Hija, avísame cuando llegues'),
    m(31, 'mama', 'yo', hace(50, ayer), 'Ya llegué, mamá. Buenas noches'),
  ];
  directo
    ..ultimo = directos[8]
    ..ultimoId = 10;
  grupo
    ..ultimo = grupales.last
    ..ultimoId = 24;
  mamaChat
    ..ultimo = mama.last
    ..ultimoId = 31;
  grupo.lecturas['yo'] = 22; // hay mensajes de otras sin leer
  final noLeido =
      Conversacion(
          id: 'nuevo',
          tipo: TipoConversacion.directa,
          epoca: 1,
          requiereRotacion: false,
          actualizada: hace(1),
          integrantes: [i('yo'), i('jose')],
        )
        ..ultimo = m(
          40,
          'nuevo',
          'jose',
          hace(1),
          'Ya estoy en la micro, te aviso',
        )
        ..ultimoId = 40;

  RepositorioMensajes.instancia.cargarDemo(
    yo: 'yo',
    perfiles: const [
      Perfil(id: 'yo', usuario: 'camila'),
      Perfil(id: 'vale', usuario: 'valentina.rojas'),
      Perfil(id: 'jose', usuario: 'josefa'),
      Perfil(id: 'mama', usuario: 'mama_carmen'),
    ],
    conversaciones: [noLeido, directo, grupo, mamaChat],
    mensajes: {'directo': directos, 'grupo': grupales, 'mama': mama},
    reacciones: {
      'directo': {
        2: {'vale': '❤️'},
        5: {'vale': '👍'},
      },
      'grupo': {
        21: {'vale': '🙏', 'mama': '🙏'},
        24: {'vale': '❤️', 'jose': '❤️', 'mama': '😢'},
      },
    },
  );
}
