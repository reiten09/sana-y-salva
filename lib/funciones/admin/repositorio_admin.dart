import 'package:material_ui/material_ui.dart';

import '../../servicios/servicios.dart';
import '../cuenta/repositorio_cuenta.dart';

/// Si la usuaria actual es administradora.
///
/// Solo decide si la app muestra la sección de administración. La seguridad
/// está en el servidor: cada función revisa el rol en la tabla
/// `administradoras`, que la app no puede escribir.
class RepositorioAdmin extends ChangeNotifier {
  RepositorioAdmin._() {
    RepositorioCuenta.instancia.addListener(_alCambiarCuenta);
    _alCambiarCuenta();
  }
  static final instancia = RepositorioAdmin._();

  bool _esAdmin = false;
  bool get esAdmin => _esAdmin;

  bool? _sesionAnterior;

  void _alCambiarCuenta() {
    final sesion = RepositorioCuenta.instancia.sesionIniciada;
    if (sesion == _sesionAnterior) return;
    _sesionAnterior = sesion;
    if (sesion) {
      comprobar().ignore();
    } else if (_esAdmin) {
      _esAdmin = false;
      notifyListeners();
    }
  }

  /// Pregunta al servidor. Sin conexión, deja la sección oculta.
  Future<void> comprobar() async {
    final cuenta = RepositorioCuenta.instancia;
    var es = false;
    try {
      if (cuenta.sesionIniciada && await cuenta.esperarSesionServidor()) {
        es = await Servicios.admin.soyAdministradora();
      }
    } catch (_) {
      es = false;
    }
    if (es != _esAdmin) {
      _esAdmin = es;
      notifyListeners();
    }
  }
}
