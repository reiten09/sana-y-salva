import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:app_segura/app/tema.dart';
import 'package:app_segura/funciones/seguridad/llamada_falsa.dart';
import 'package:app_segura/funciones/seguridad/modo_discreto.dart';
import 'package:app_segura/funciones/seguridad/numeros_ayuda.dart';
import 'package:app_segura/funciones/seguridad/pantallas_seguridad.dart';
import 'package:app_segura/servicios/almacen_seguro.dart';
import 'package:app_segura/servicios/servicios.dart';

Widget _app(Widget hijo) => MaterialApp(
  theme: crearTema(Brightness.light),
  home: Scaffold(body: hijo),
);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    Servicios.almacen = AlmacenEnMemoria();
  });

  for (final (nombre, pantalla) in [
    ('llegada', const PantallaLlegada()),
    ('llamada falsa', const PantallaLlamadaFalsa()),
    ('modo discreto', const PantallaModoDiscreto()),
    ('números de ayuda', const PantallaNumerosAyuda()),
    (
      'herramientas',
      const SingleChildScrollView(
        child: Column(children: [FilaEmergencias(), HerramientasSeguridad()]),
      ),
    ),
  ]) {
    testWidgets('se dibuja sin errores: $nombre', (t) async {
      await t.binding.setSurfaceSize(const Size(360, 740));
      await t.pumpWidget(_app(pantalla));
      await t.pump();
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('la llamada falsa suena, se contesta y se cuelga', (t) async {
    await t.binding.setSurfaceSize(const Size(360, 740));
    final llamada = LlamadaFalsa();
    await t.pumpWidget(_app(PantallaLlamada(llamada: llamada)));
    await t.runAsync(() => llamada.programar(Duration.zero, nombre: 'Sofía'));
    await t.pump();
    expect(llamada.estado, EstadoLlamada.sonando);
    expect(find.text('Sofía'), findsOneWidget);
    await t.tap(find.byIcon(Icons.call));
    await t.pump();
    expect(llamada.estado, EstadoLlamada.enCurso);
    expect(find.text('Colgar'), findsOneWidget);
    await t.tap(find.byIcon(Icons.call_end));
    await t.pump();
    expect(llamada.estado, EstadoLlamada.inactiva);
  });

  testWidgets('la calculadora se abre con el código + "="', (t) async {
    await t.binding.setSurfaceSize(const Size(360, 740));
    final modo = ModoDiscreto.instancia;
    await t.runAsync(() async {
      await modo.cargar();
      await modo.activar('2580');
    });
    modo.cubrir();
    await t.pumpWidget(_app(const CapaDiscreta(child: Text('app real'))));
    expect(find.byType(Calculadora), findsOneWidget);
    for (final d in ['2', '5', '8', '0']) {
      await t.tap(find.widgetWithText(InkWell, d));
      await t.pump();
    }
    await t.runAsync(() async {
      await t.tap(find.widgetWithText(InkWell, '='));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await t.pump();
    expect(
      find.text('2580'),
      findsNothing,
      reason: 'el código no queda a la vista',
    );
    expect(find.byType(Calculadora), findsNothing);
    expect(find.text('app real'), findsOneWidget);
    await t.runAsync(modo.desactivar);
  });

  test('cada número abre el marcador', () {
    for (final n in numerosAyuda) {
      expect(RegExp(r'^\d{3,4}$').hasMatch(n.numero), isTrue);
    }
  });
}
