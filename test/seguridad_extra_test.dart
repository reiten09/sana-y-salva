import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:app_segura/funciones/patrones/canal_botones.dart';
import 'package:app_segura/funciones/seguridad/controlador_llegada.dart';
import 'package:app_segura/funciones/seguridad/modo_discreto.dart';
import 'package:app_segura/funciones/seguridad/numeros_ayuda.dart';
import 'package:app_segura/servicios/almacen_seguro.dart';
import 'package:app_segura/servicios/servicios.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Avísame si no llego', () {
    late DateTime ahora;
    late StreamController<EventoBoton> eventos;
    late List<String> enviados;

    ControladorLlegada crear() => ControladorLlegada(
      eventos: eventos.stream,
      reloj: () => ahora,
      enviarSos: enviados.add,
    );

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      ahora = DateTime(2026, 12, 9, 20);
      eventos = StreamController<EventoBoton>.broadcast();
      enviados = [];
    });

    test('recordatorio 5 min antes, o a la mitad si el plazo es corto', () {
      expect(
        ControladorLlegada.anticipacion(const Duration(minutes: 30)),
        const Duration(minutes: 5),
      );
      expect(
        ControladorLlegada.anticipacion(const Duration(minutes: 6)),
        const Duration(minutes: 3),
      );
    });

    test('la alarma de vencimiento envía el SOS con el destino', () async {
      final c = crear();
      await c.iniciar();
      await c.empezar(const Duration(minutes: 30), destino: 'casa');
      expect(c.activo, isTrue);
      eventos.add(const EventoLlegada('vencido'));
      await pumpEventQueue();
      expect(enviados, hasLength(1));
      expect(enviados.single, contains('"casa"'));
      expect(c.activo, isFalse);
      // Una segunda alarma (o el reloj de Dart) no lo repite.
      eventos.add(const EventoLlegada('vencido'));
      await pumpEventQueue();
      expect(enviados, hasLength(1));
      c.dispose();
    });

    test('"Llegué bien" desde la notificación no envía nada', () async {
      final c = crear();
      await c.iniciar();
      await c.empezar(const Duration(minutes: 30));
      eventos.add(const EventoLlegada('confirmar'));
      await pumpEventQueue();
      expect(c.activo, isFalse);
      eventos.add(const EventoLlegada('vencido'));
      await pumpEventQueue();
      expect(enviados, isEmpty);
      c.dispose();
    });

    test(
      'si la app se cerró y la hora pasó, envía al volver a abrir',
      () async {
        final c1 = crear();
        await c1.iniciar();
        await c1.empezar(const Duration(minutes: 15));
        c1.dispose();
        // Android cerró la app; vuelve a abrirse 20 minutos después.
        ahora = ahora.add(const Duration(minutes: 20));
        final c2 = crear();
        await c2.iniciar();
        expect(enviados, hasLength(1));
        expect(c2.activo, isFalse);
        c2.dispose();
      },
    );

    test('extender mueve la hora y sobrevive a un reinicio', () async {
      final c1 = crear();
      await c1.iniciar();
      await c1.empezar(const Duration(minutes: 15));
      await c1.extender(const Duration(minutes: 15));
      expect(c1.restante, const Duration(minutes: 30));
      c1.dispose();
      ahora = ahora.add(const Duration(minutes: 20));
      final c2 = crear();
      await c2.iniciar();
      expect(enviados, isEmpty);
      expect(c2.restante, const Duration(minutes: 10));
      c2.dispose();
    });
  });

  group('Modo discreto', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      Servicios.almacen = AlmacenEnMemoria();
    });

    test('valida el código', () {
      expect(ModoDiscreto.validarCodigo('12'), isNotNull);
      expect(ModoDiscreto.validarCodigo('1111'), isNotNull);
      expect(ModoDiscreto.validarCodigo('12a4'), isNotNull);
      expect(ModoDiscreto.validarCodigo('2580'), isNull);
    });

    test('solo el código correcto destapa la app', () async {
      final m = ModoDiscreto();
      await m.cargar();
      expect(await m.activar('2580'), isNull);
      m.cubrir();
      expect(m.cubierta, isTrue);
      expect(await m.probarCodigo('1234'), isFalse);
      expect(m.cubierta, isTrue);
      expect(await m.probarCodigo('2580'), isTrue);
      expect(m.cubierta, isFalse);
    });

    test('al abrir la app con el modo activo parte tapada', () async {
      SharedPreferences.setMockInitialValues({'discreto.activo': true});
      final m = ModoDiscreto();
      await m.cargar();
      expect(m.cubierta, isTrue);
    });
  });

  group('Calculadora', () {
    String calcular(String teclas) {
      final c = MotorCalculadora();
      for (final t in teclas.split(' ')) {
        c.tecla(t);
      }
      return c.pantalla;
    }

    test('hace cuentas de verdad', () {
      expect(calcular('1 2 + 3 0 ='), '42');
      expect(calcular('7 ÷ 2 ='), '3.5');
      expect(calcular('9 − 1 2 ='), '-3');
      expect(calcular('3 × 4 + 1 ='), '13');
      expect(calcular('5 ÷ 0 ='), 'Error');
      expect(calcular('5 0 %'), '0.5');
    });

    test('guarda los números escritos para el código', () {
      final c = MotorCalculadora();
      for (final t in ['2', '5', '8', '0']) {
        c.tecla(t);
      }
      expect(c.tecleado, '2580');
      c.tecla('+');
      expect(c.tecleado, '');
    });
  });

  test('números de ayuda de Chile', () {
    final numeros = numerosAyuda.map((n) => n.numero).toList();
    expect(numeros, containsAll(['133', '1455', '131', '132', '149']));
  });
}
