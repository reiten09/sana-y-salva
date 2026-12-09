import 'package:app_segura/app/tema.dart';
import 'package:app_segura/funciones/patrones/ajustes_patrones.dart';
import 'package:app_segura/funciones/patrones/capa_cuenta_atras.dart';
import 'package:app_segura/funciones/patrones/controlador_patrones.dart';
import 'package:app_segura/funciones/patrones/detector_patrones.dart';
import 'package:app_segura/funciones/patrones/pantalla_patrones.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AjustesPatrones.instancia.cargar();
  });

  testWidgets('Android: muestra los patrones por defecto', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await tester.pumpWidget(
      MaterialApp(theme: crearTema(), home: const PantallaPatrones()),
    );
    expect(find.text('Subir volumen 3 veces'), findsOneWidget);
    expect(find.text('Bajar volumen 3 veces'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Funcionar con la pantalla apagada'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Funcionar con la pantalla apagada'), findsOneWidget);
  });

  testWidgets('iOS: explica Atajos y Tocar atrás', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await tester.pumpWidget(
      MaterialApp(theme: crearTema(), home: const PantallaPatrones()),
    );
    await tester.scrollUntilVisible(
      find.textContaining('sanaysalva://app/sos'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('sanaysalva://app/sos'), findsOneWidget);
  });

  testWidgets('en la pantalla de ajustes los patrones no envían nada', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await tester.pumpWidget(
      MaterialApp(
        theme: crearTema(),
        home: const PantallaPatrones(),
        builder: (context, child) => CapaCuentaAtras(child: child!),
      ),
    );
    ControladorPatrones.instancia.solicitar(AccionBoton.sos);
    await tester.pump();
    expect(ControladorPatrones.instancia.pendiente, isNull);
    await tester.scrollUntilVisible(
      find.textContaining('Reconocido: Enviar SOS'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('Reconocido: Enviar SOS'), findsOneWidget);
  });

  testWidgets('cuenta atrás: se puede cancelar', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: crearTema(),
        home: const Scaffold(),
        builder: (context, child) => CapaCuentaAtras(child: child!),
      ),
    );
    final control = ControladorPatrones.instancia;
    control.solicitar(AccionBoton.sos);
    await tester.pump();
    expect(find.text('Enviando SOS en 5 s'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Enviando SOS en 3 s'), findsOneWidget);
    await tester.tap(find.text('Cancelar, fue sin querer'));
    await tester.pump();
    expect(control.pendiente, isNull);
    expect(find.textContaining('Enviando SOS'), findsNothing);
  });

  testWidgets(
    'un enlace sanaysalva:// siempre deja tiempo para cancelar, aunque la '
    'cuenta atrás esté en 0',
    (tester) async {
      await AjustesPatrones.instancia.cambiarCuentaAtras(0);
      await tester.pumpWidget(
        MaterialApp(
          theme: crearTema(),
          home: const Scaffold(),
          builder: (context, child) => CapaCuentaAtras(child: child!),
        ),
      );
      final control = ControladorPatrones.instancia;
      control.solicitar(AccionBoton.sos, desdeEnlace: true);
      await tester.pump();
      expect(control.pendiente, AccionBoton.sos);
      expect(control.restante, ControladorPatrones.cuentaAtrasMinimaEnlace);
      await tester.tap(find.text('Cancelar, fue sin querer'));
      await tester.pump();
      expect(control.pendiente, isNull);
    },
  );
}
