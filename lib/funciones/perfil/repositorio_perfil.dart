import 'package:material_ui/material_ui.dart';

import '../../servicios/servicios.dart';

/// Datos de la usuaria que aparecen en la alerta (por ahora, su nombre).
class RepositorioPerfil extends ChangeNotifier {
  RepositorioPerfil._();
  static final instancia = RepositorioPerfil._();

  static const _clave = 'perfil.nombre';

  String _nombre = '';
  String get nombre => _nombre;

  Future<void> cargar() async {
    _nombre = await Servicios.almacen.leer(_clave) ?? '';
    notifyListeners();
  }

  Future<void> cambiarNombre(String nombre) async {
    _nombre = nombre.trim();
    notifyListeners();
    await Servicios.almacen.escribir(_clave, _nombre);
  }
}
