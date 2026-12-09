import 'package:app_segura/app/tema.dart';
import 'package:app_segura/funciones/admin/pantalla_admin.dart';
import 'package:app_segura/servicios/servicios.dart';
import 'package:app_segura/servicios/servidor_admin.dart';
import 'package:app_segura/servicios/servidor_cuentas.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class ServidorAdminSimulado implements ServidorAdmin {
  bool admin = true;
  final llamadas = <String>[];

  void _exigir() {
    if (!admin) {
      throw ErrorServidor('No tienes permisos de administración.', codigo: 403);
    }
  }

  @override
  Future<bool> soyAdministradora() async => admin;

  @override
  Future<ResumenAdmin> resumen() async {
    _exigir();
    return const ResumenAdmin(reportesNuevos: 1);
  }

  @override
  Future<List<ReporteAdmin>> reportes({String? estado}) async {
    _exigir();
    llamadas.add('reportes:$estado');
    return [
      ReporteAdmin(
        id: 7,
        creado: DateTime(2026, 12, 9, 10, 30),
        motivo: 'acoso',
        estado: 'nuevo',
        usuarioReportado: 'eva',
        reportada: 'id-eva',
        reportante: 'bea',
        reportesContra: 3,
        reportadaSuspendida: false,
        detalle: 'me escribe sin parar',
        mensajes: const [MensajeCompartido(de: 'eva', texto: 'contesta ya')],
      ),
    ];
  }

  @override
  Future<void> cambiarReporte(int id, String estado, String? nota) async {
    _exigir();
    llamadas.add('cambiarReporte:$id:$estado:$nota');
  }

  @override
  Future<List<SugerenciaAdmin>> sugerencias({String? estado}) async {
    _exigir();
    return [
      SugerenciaAdmin(
        id: 's1',
        creada: DateTime(2026, 12, 9),
        categoria: 'idea',
        texto: 'Que el mapa tenga modo noche',
        estado: 'nueva',
      ),
    ];
  }

  @override
  Future<void> cambiarSugerencia(String id, String estado, String? nota) async {
    _exigir();
    llamadas.add('cambiarSugerencia:$id:$estado');
  }

  @override
  Future<List<CuentaAdmin>> buscarCuentas(String texto) async {
    _exigir();
    return [];
  }

  @override
  Future<void> moderarCuenta(
    String usuaria,
    AccionCuenta accion, {
    int? dias,
    String? motivo,
  }) async {
    _exigir();
    llamadas.add('moderar:$usuaria:${accion.name}:$dias:$motivo');
  }

  @override
  Future<List<AccionAdmin>> registro() async {
    _exigir();
    return [];
  }
}

void main() {
  late ServidorAdminSimulado servidor;

  setUp(() {
    servidor = ServidorAdminSimulado();
    Servicios.admin = servidor;
  });

  Future<void> abrir(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(theme: crearTema(), home: const PantallaAdmin()),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('avisa que no se pueden leer mensajes ni evidencia', (
    tester,
  ) async {
    await abrir(tester);
    expect(
      find.textContaining('No puedes leer mensajes ni evidencia'),
      findsOneWidget,
    );
  });

  testWidgets('muestra un reporte con lo que se eligió compartir', (
    tester,
  ) async {
    await abrir(tester);
    expect(servidor.llamadas, contains('reportes:nuevo'));
    expect(find.text('@eva · Acoso'), findsOneWidget);
    expect(find.text('3 reportes'), findsOneWidget);
    await tester.tap(find.text('@eva · Acoso'));
    await tester.pumpAndSettle();
    expect(find.text('eva: contesta ya'), findsOneWidget);
    expect(find.text('Reportó: @bea'), findsOneWidget);
  });

  testWidgets('suspender pide motivo y llama al servidor', (tester) async {
    await abrir(tester);
    await tester.tap(find.text('@eva · Acoso'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Suspender'));
    await tester.pumpAndSettle();

    final boton = find.widgetWithText(FilledButton, 'Suspender');
    expect(tester.widget<FilledButton>(boton).onPressed, isNull);
    await tester.enterText(find.byType(TextField), 'acoso reiterado');
    await tester.pumpAndSettle();
    await tester.tap(boton);
    await tester.pumpAndSettle();

    expect(
      servidor.llamadas,
      contains('moderar:id-eva:suspender:7:acoso reiterado'),
    );
    expect(find.text('@eva quedó suspendida por 7 días.'), findsOneWidget);
  });

  testWidgets('cambia el estado de un reporte', (tester) async {
    await abrir(tester);
    await tester.tap(find.text('@eva · Acoso'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cambiar estado'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Revisado').last);
    await tester.enterText(find.byType(TextField), 'advertida');
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(servidor.llamadas, contains('cambiarReporte:7:revisado:advertida'));
  });

  testWidgets('sin rol muestra el error del servidor', (tester) async {
    servidor.admin = false;
    await abrir(tester);
    expect(find.text('No tienes permisos de administración.'), findsOneWidget);
  });
}
