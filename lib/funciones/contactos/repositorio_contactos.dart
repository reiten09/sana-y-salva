import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../../servicios/servicios.dart';
import '../../src/rust/api/contactos.dart';

/// Contactos de confianza, guardados cifrados en el teléfono.
class RepositorioContactos extends ChangeNotifier {
  RepositorioContactos._();
  static final instancia = RepositorioContactos._();

  static const _clave = 'contactos';

  final List<ContactoConfianza> _contactos = [];
  List<ContactoConfianza> get contactos => List.unmodifiable(_contactos);

  Future<void>? _carga;

  /// Termina cuando los contactos guardados ya están en memoria.
  Future<void> get listo => _carga ?? Future.value();

  /// Carga los contactos guardados. Se llama una vez al iniciar la app.
  Future<void> cargar() => _carga = _cargar();

  Future<void> _cargar() async {
    final json = await Servicios.almacen.leer(_clave);
    _contactos.clear();
    if (json != null) {
      for (final m in (jsonDecode(json) as List).cast<Map<String, dynamic>>()) {
        _contactos.add(
          ContactoConfianza(
            id: m['id'] as String,
            nombre: m['nombre'] as String,
            telefono: m['telefono'] as String,
            avisarEnSos: m['avisarEnSos'] as bool? ?? true,
            verRuta: m['verRuta'] as bool? ?? true,
          ),
        );
      }
    }
    notifyListeners();
  }

  Future<void> _guardar() => Servicios.almacen.escribir(
    _clave,
    jsonEncode([
      for (final c in _contactos)
        {
          'id': c.id,
          'nombre': c.nombre,
          'telefono': c.telefono,
          'avisarEnSos': c.avisarEnSos,
          'verRuta': c.verRuta,
        },
    ]),
  );

  /// Valida en Rust, agrega y guarda. Lanza una excepción si los datos no
  /// son válidos.
  Future<void> agregar({
    required String nombre,
    required String telefono,
  }) async {
    await listo; // No mezclar con una carga que aún no termina.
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
    await _guardar();
  }

  /// Teléfonos (E.164) ya guardados, para no duplicar.
  Set<String> get telefonosGuardados => {
    for (final c in _contactos) c.telefono,
  };

  /// Agrega varios contactos de una vez (importados de la agenda). Cada uno
  /// se valida en Rust; se omiten los inválidos y los repetidos. Devuelve
  /// cuántos se agregaron. Se guarda una sola vez, cifrado.
  Future<int> agregarVarios(
    List<({String nombre, String telefono})> nuevos,
  ) async {
    await listo;
    final yaEstan = telefonosGuardados;
    var agregados = 0;
    var semilla = DateTime.now().microsecondsSinceEpoch;
    for (final n in nuevos) {
      final ContactoConfianza contacto;
      try {
        contacto = validarContacto(
          contacto: ContactoConfianza(
            id: (semilla++).toString(),
            nombre: n.nombre,
            telefono: n.telefono,
            avisarEnSos: true,
            verRuta: true,
          ),
        );
      } catch (_) {
        continue;
      }
      if (!yaEstan.add(contacto.telefono)) continue;
      _contactos.add(contacto);
      agregados++;
    }
    if (agregados > 0) {
      notifyListeners();
      await _guardar();
    }
    return agregados;
  }

  Future<void> eliminar(String id) async {
    await listo;
    _contactos.removeWhere((c) => c.id == id);
    notifyListeners();
    await _guardar();
  }
}
