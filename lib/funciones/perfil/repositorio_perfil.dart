import 'package:material_ui/material_ui.dart';

import '../../servicios/servicios.dart';

/// Datos de la usuaria que aparecen en la alerta (por ahora, su nombre).
class RepositorioPerfil extends ChangeNotifier {
  RepositorioPerfil._();
  static final instancia = RepositorioPerfil._();

  static const _clave = 'perfil.nombre';

  String _nombre = '';
  String get nombre => _nombre;

  Future<void>? _carga;

  /// Termina cuando el perfil guardado ya está en memoria.
  Future<void> get listo => _carga ?? Future.value();

  Future<void> cargar() => _carga = _cargar();

  Future<void> _cargar() async {
    _nombre = await Servicios.almacen.leer(_clave) ?? '';
    notifyListeners();
  }

  Future<void> cambiarNombre(String nombre) async {
    await listo; // No mezclar con una carga que aún no termina.
    _nombre = nombre.trim();
    notifyListeners();
    await Servicios.almacen.escribir(_clave, _nombre);
  }
}
