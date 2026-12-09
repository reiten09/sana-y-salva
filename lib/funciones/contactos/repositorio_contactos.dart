import 'package:material_ui/material_ui.dart';

import '../../src/rust/api/contactos.dart';

/// Lista de contactos en memoria.
///
/// Pendiente: persistir cifrado con `cifrar`/`descifrar` del núcleo Rust y
/// la clave en `flutter_secure_storage`.
class RepositorioContactos extends ChangeNotifier {
  RepositorioContactos._();
  static final instancia = RepositorioContactos._();

  final List<ContactoConfianza> _contactos = [];
  List<ContactoConfianza> get contactos => List.unmodifiable(_contactos);

  /// Valida en Rust y agrega. Lanza una excepción si los datos no son válidos.
  void agregar({required String nombre, required String telefono}) {
    final contacto = validarContacto(
      contacto: ContactoConfianza(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        nombre: nombre,
        telefono: telefono,
        avisarEnSos: true,
        verRuta: true,
      ),
    );
    _contactos.add(contacto);
    notifyListeners();
  }

  void eliminar(String id) {
    _contactos.removeWhere((c) => c.id == id);
    notifyListeners();
  }
}
