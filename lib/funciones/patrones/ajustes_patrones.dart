import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'detector_patrones.dart';

/// Preferencias de los atajos con botones, guardadas en el teléfono.
class AjustesPatrones extends ChangeNotifier {
  AjustesPatrones._();
  static final instancia = AjustesPatrones._();

  static const _clActivos = 'botones.activos';
  static const _clSos = 'botones.sos';
  static const _clRuta = 'botones.ruta';
  static const _clCuenta = 'botones.cuenta_atras';
  static const _clFondo = 'botones.segundo_plano';

  /// Valores por defecto: lo que pidió la usuaria para el SOS, y la misma
  /// idea con el otro botón para la ruta.
  static const sosPorDefecto = 'subir3';
  static const rutaPorDefecto = 'bajar3';
  static const cuentaPorDefecto = 5;
  static const opcionesCuenta = [0, 3, 5, 10];

  bool _activos = true;
  String? _sos = sosPorDefecto;
  String? _ruta = rutaPorDefecto;
  int _cuentaAtras = cuentaPorDefecto;
  bool _segundoPlano = false;

  bool get activos => _activos;
  Patron? get patronSos => patronPorId(_sos);
  Patron? get patronRuta => patronPorId(_ruta);

  /// Segundos para cancelar antes de que se envíe algo. 0 = al instante.
  int get cuentaAtras => _cuentaAtras;

  /// Android: seguir escuchando con la pantalla apagada.
  bool get segundoPlano => _segundoPlano;

  /// Patrones en uso, listos para el detector.
  Map<AccionBoton, Patron> get patrones => {
    if (_activos && patronSos != null) AccionBoton.sos: patronSos!,
    if (_activos && patronRuta != null) AccionBoton.ruta: patronRuta!,
  };

  Future<void> cargar() async {
    final p = await SharedPreferences.getInstance();
    _activos = p.getBool(_clActivos) ?? true;
    // Cadena vacía = desactivado a propósito; sin valor = por defecto.
    _sos = _leerPatron(p.getString(_clSos), sosPorDefecto);
    _ruta = _leerPatron(p.getString(_clRuta), rutaPorDefecto);
    final c = p.getInt(_clCuenta) ?? cuentaPorDefecto;
    _cuentaAtras = opcionesCuenta.contains(c) ? c : cuentaPorDefecto;
    _segundoPlano = p.getBool(_clFondo) ?? false;
    notifyListeners();
  }

  static String? _leerPatron(String? guardado, String porDefecto) {
    if (guardado == null) return porDefecto;
    return patronPorId(guardado)?.id;
  }

  Future<void> cambiarActivos(bool v) async {
    _activos = v;
    notifyListeners();
    await (await SharedPreferences.getInstance()).setBool(_clActivos, v);
  }

  /// Cambia el patrón de una acción (`null` = desactivado). Devuelve un
  /// mensaje de error si choca con el de la otra acción, sin guardar.
  Future<String?> cambiarPatron(AccionBoton accion, Patron? patron) async {
    final otro = accion == AccionBoton.sos ? patronRuta : patronSos;
    if (patron != null && otro != null && patron.chocaCon(otro)) {
      return patron.id == otro.id
          ? 'Ese patrón ya se usa para la otra acción.'
          : '"${patron.nombre}" se confunde con "${otro.nombre}". '
                'Elige otro.';
    }
    if (accion == AccionBoton.sos) {
      _sos = patron?.id;
    } else {
      _ruta = patron?.id;
    }
    notifyListeners();
    await (await SharedPreferences.getInstance()).setString(
      accion == AccionBoton.sos ? _clSos : _clRuta,
      patron?.id ?? '',
    );
    return null;
  }

  Future<void> cambiarCuentaAtras(int segundos) async {
    _cuentaAtras = segundos;
    notifyListeners();
    await (await SharedPreferences.getInstance()).setInt(_clCuenta, segundos);
  }

  Future<void> cambiarSegundoPlano(bool v) async {
    _segundoPlano = v;
    notifyListeners();
    await (await SharedPreferences.getInstance()).setBool(_clFondo, v);
  }
}
