import 'package:flutter_contacts/flutter_contacts.dart';

import '../src/rust/api/contactos.dart';

/// Una entrada de la agenda del teléfono con un número ya normalizado.
class EntradaAgenda {
  const EntradaAgenda({
    required this.nombre,
    required this.telefono,
    required this.etiqueta,
  });

  final String nombre;

  /// En formato E.164 (normalizado por el núcleo Rust, +56 por defecto).
  final String telefono;

  /// "Móvil", "Casa"… si la agenda lo indica.
  final String etiqueta;
}

/// Lee la agenda del teléfono. Solo lectura: nunca modifica contactos.
///
/// La lista que devuelve vive únicamente en la pantalla de importación;
/// no se guarda ni se envía a ningún servidor.
abstract class ServicioAgenda {
  Future<List<EntradaAgenda>> leer();
}

class ServicioAgendaTelefono implements ServicioAgenda {
  @override
  Future<List<EntradaAgenda>> leer() async {
    final contactos = await FlutterContacts.getAll(
      properties: {ContactProperty.name, ContactProperty.phone},
    );
    final vistos = <String>{};
    final entradas = <EntradaAgenda>[];
    for (final c in contactos) {
      final nombre = (c.displayName ?? '').trim();
      if (nombre.isEmpty) continue;
      for (final tel in c.phones) {
        final String normalizado;
        try {
          normalizado = normalizarTelefono(entrada: tel.number);
        } catch (_) {
          continue; // Números que no se pueden usar para SMS.
        }
        // Un mismo número guardado dos veces aparece una sola vez.
        if (!vistos.add('$nombre|$normalizado')) continue;
        entradas.add(
          EntradaAgenda(
            nombre: nombre,
            telefono: normalizado,
            etiqueta: _etiqueta(tel.label.label),
          ),
        );
      }
    }
    entradas.sort(
      (a, b) => a.nombre.toLowerCase().compareTo(b.nombre.toLowerCase()),
    );
    return entradas;
  }

  static String _etiqueta(PhoneLabel l) => switch (l) {
    PhoneLabel.mobile || PhoneLabel.iPhone => 'Móvil',
    PhoneLabel.home => 'Casa',
    PhoneLabel.work || PhoneLabel.workMobile => 'Trabajo',
    _ => '',
  };
}

/// Para pruebas.
class ServicioAgendaSimulada implements ServicioAgenda {
  ServicioAgendaSimulada(this.entradas);
  final List<EntradaAgenda> entradas;

  @override
  Future<List<EntradaAgenda>> leer() async => entradas;
}
