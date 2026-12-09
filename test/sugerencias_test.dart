import 'package:app_segura/app/tema.dart';
import 'package:app_segura/funciones/sugerencias/pantalla_sugerencias.dart';
import 'package:app_segura/servicios/info_dispositivo.dart';
import 'package:app_segura/servicios/servicios.dart';
import 'package:app_segura/servicios/servidor_cuentas.dart';
import 'package:app_segura/servicios/servidor_sugerencias.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late ServidorSugerenciasSimulado servidor;

  setUp(() {
    servidor = ServidorSugerenciasSimulado();
    Servicios.sugerencias = servidor;
    Servicios.infoDispositivo = const InfoDispositivoSimulado();
  });

  Future<void> abrir(WidgetTester tester, {bool haySesion = true}) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: crearTema(),
        home: PantallaSugerencias(haySesion: haySesion),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> verHasta(WidgetTester tester, Finder f) async {
    await tester.scrollUntilVisible(
      f,
      150,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
  }

  Future<void> tocarEnviar(WidgetTester tester) async {
    final boton = find.text('Enviar sugerencia');
    await verHasta(tester, boton);
    await tester.tap(boton);
    await tester.pumpAndSettle();
  }

  test('valida el largo del texto', () {
    expect(Sugerencia.validarTexto('   corto   '), isNotNull);
    expect(Sugerencia.validarTexto('esto ya es suficiente'), isNull);
    expect(Sugerencia.validarTexto('a' * 2001), isNotNull);
  });

  testWidgets('por defecto es anónima y sin datos del teléfono', (
    tester,
  ) async {
    await abrir(tester);
    await tester.enterText(
      find.byType(TextFormField),
      'Me gustaría un modo para caminar de noche',
    );
    await tocarEnviar(tester);

    expect(servidor.enviadas, hasLength(1));
    final s = servidor.enviadas.single;
    expect(s.anonima, isTrue);
    expect(s.categoria, CategoriaSugerencia.idea);
    expect(s.versionApp, isNull);
    expect(s.dispositivo, isNull);
    expect(s.valoracion, isNull);
    expect(find.text('¡Gracias por ayudarnos!'), findsOneWidget);
  });

  testWidgets('no envía un texto muy corto', (tester) async {
    await abrir(tester);
    await tester.enterText(find.byType(TextFormField), 'hola');
    await tocarEnviar(tester);
    expect(servidor.enviadas, isEmpty);
    expect(find.textContaining('al menos 10'), findsOneWidget);
  });

  testWidgets('categoría, estrellas, firma y datos del teléfono', (
    tester,
  ) async {
    await abrir(tester);
    await tester.tap(find.text('Algo no funciona'));
    await tester.tap(find.byTooltip('4 de 5'));
    await tester.enterText(
      find.byType(TextFormField),
      'El mapa no carga en mi teléfono',
    );
    await tester.pump();
    await verHasta(tester, find.text('Incluir versión y teléfono'));
    await tester.tap(find.text('Enviar de forma anónima'));
    await tester.tap(find.text('Incluir versión y teléfono'));
    await tester.pumpAndSettle();

    // El resumen muestra exactamente lo que se manda.
    expect(find.text('•  Valoración: 4 de 5'), findsOneWidget);
    expect(find.text('•  Teléfono: Pixel 8 · Android 15'), findsOneWidget);
    expect(find.text('•  Tu nombre de usuario'), findsOneWidget);

    await tocarEnviar(tester);
    final s = servidor.enviadas.single;
    expect(s.categoria, CategoriaSugerencia.problema);
    expect(s.valoracion, 4);
    expect(s.anonima, isFalse);
    expect(s.versionApp, '1.0.0 (1)');
    expect(s.dispositivo, 'Pixel 8 · Android 15');
  });

  testWidgets('sin sesión solo puede ser anónima', (tester) async {
    await abrir(tester, haySesion: false);
    await tester.enterText(
      find.byType(TextFormField),
      'Sugerencia sin cuenta iniciada',
    );
    await verHasta(tester, find.text('Incluir versión y teléfono'));
    // El interruptor está desactivado: tocarlo no cambia nada.
    await tester.tap(find.text('Enviar de forma anónima'));
    await tocarEnviar(tester);
    expect(servidor.enviadas.single.anonima, isTrue);
  });

  testWidgets('muestra el error del servidor', (tester) async {
    servidor.error = ErrorServidor('Ya enviaste varias sugerencias.');
    await abrir(tester);
    await tester.enterText(
      find.byType(TextFormField),
      'Una sugerencia cualquiera',
    );
    await tocarEnviar(tester);
    expect(find.text('Ya enviaste varias sugerencias.'), findsOneWidget);
    expect(find.text('¡Gracias por ayudarnos!'), findsNothing);
  });
}
