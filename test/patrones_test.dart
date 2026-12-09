import 'package:app_segura/funciones/patrones/ajustes_patrones.dart';
import 'package:app_segura/funciones/patrones/detector_patrones.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final sos3 = patronPorId('subir3')!;
  final ruta3 = patronPorId('bajar3')!;
  final patrones = {AccionBoton.sos: sos3, AccionBoton.ruta: ruta3};

  /// Registra pulsaciones separadas por [entre] ms y devuelve la última
  /// acción reconocida.
  AccionBoton? pulsar(
    DetectorPatrones d,
    List<Tecla> teclas, {
    int entre = 250,
    int desde = 1000,
  }) {
    AccionBoton? r;
    var t = desde;
    for (final tecla in teclas) {
      r = d.registrar(tecla, t, patrones) ?? r;
      t += entre;
    }
    return r;
  }

  group('DetectorPatrones', () {
    test('subir 3 veces rápido = SOS', () {
      final d = DetectorPatrones();
      expect(
        pulsar(d, [Tecla.subir, Tecla.subir, Tecla.subir]),
        AccionBoton.sos,
      );
    });

    test('bajar 3 veces rápido = ruta', () {
      final d = DetectorPatrones();
      expect(
        pulsar(d, [Tecla.bajar, Tecla.bajar, Tecla.bajar]),
        AccionBoton.ruta,
      );
    });

    test('pulsaciones lentas no cuentan', () {
      final d = DetectorPatrones();
      expect(
        pulsar(d, [Tecla.subir, Tecla.subir, Tecla.subir], entre: 900),
        isNull,
      );
    });

    test('mantener el botón apretado no cuenta', () {
      final d = DetectorPatrones();
      // Una pulsación y luego la repetición automática cada 50 ms.
      expect(pulsar(d, List.filled(10, Tecla.subir), entre: 50), isNull);
    });

    test('mezclar botones no dispara', () {
      final d = DetectorPatrones();
      expect(pulsar(d, [Tecla.subir, Tecla.bajar, Tecla.subir]), isNull);
    });

    test('después de reconocerlo empieza de cero', () {
      final d = DetectorPatrones();
      expect(
        d.registrar(Tecla.subir, 0, patrones) ??
            d.registrar(Tecla.subir, 200, patrones) ??
            d.registrar(Tecla.subir, 400, patrones),
        AccionBoton.sos,
      );
      // Una cuarta pulsación no vuelve a disparar.
      expect(d.registrar(Tecla.subir, 600, patrones), isNull);
    });

    test('patrón alternado de 4', () {
      final d = DetectorPatrones();
      final alt = {AccionBoton.sos: patronPorId('subir_bajar')!};
      var t = 0;
      AccionBoton? r;
      for (final k in [Tecla.subir, Tecla.bajar, Tecla.subir, Tecla.bajar]) {
        r = d.registrar(k, t += 200, alt);
      }
      expect(r, AccionBoton.sos);
    });
  });

  test('patrones que se confunden', () {
    expect(sos3.chocaCon(patronPorId('subir5')!), isTrue);
    expect(sos3.chocaCon(ruta3), isFalse);
    expect(
      patronPorId('subir_bajar')!.chocaCon(patronPorId('bajar_subir')!),
      isFalse,
    );
  });

  group('AjustesPatrones', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('por defecto: subir x3 = SOS, bajar x3 = ruta, 5 s', () async {
      final a = AjustesPatrones.instancia;
      await a.cargar();
      expect(a.patronSos?.id, 'subir3');
      expect(a.patronRuta?.id, 'bajar3');
      expect(a.cuentaAtras, 5);
      expect(a.segundoPlano, isFalse);
    });

    test('no deja elegir un patrón que se confunde', () async {
      final a = AjustesPatrones.instancia;
      await a.cargar();
      final error = await a.cambiarPatron(
        AccionBoton.ruta,
        patronPorId('subir5'),
      );
      expect(error, isNotNull);
      expect(a.patronRuta?.id, 'bajar3');
    });

    test('desactivar un patrón se guarda', () async {
      final a = AjustesPatrones.instancia;
      await a.cargar();
      await a.cambiarPatron(AccionBoton.ruta, null);
      await a.cargar();
      expect(a.patronRuta, isNull);
      expect(a.patrones.keys, [AccionBoton.sos]);
    });
  });
}
