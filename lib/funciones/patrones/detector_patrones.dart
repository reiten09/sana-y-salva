/// Botones físicos que se pueden usar en un patrón.
enum Tecla { subir, bajar }

/// Lo que puede activar un patrón.
enum AccionBoton {
  sos('Enviar SOS'),
  ruta('Compartir ruta en vivo');

  const AccionBoton(this.titulo);
  final String titulo;
}

/// Una secuencia de pulsaciones rápidas, por ejemplo subir volumen 3 veces.
class Patron {
  const Patron(this.id, this.nombre, this.secuencia);

  final String id;
  final String nombre;
  final List<Tecla> secuencia;

  /// `true` si escribir uno de los dos ya completa el otro (por ejemplo
  /// "subir 3 veces" dentro de "subir 5 veces"): no se pueden usar juntos.
  bool chocaCon(Patron otro) =>
      _terminaEn(secuencia, otro.secuencia) ||
      _terminaEn(otro.secuencia, secuencia);

  static bool _terminaEn(List<Tecla> a, List<Tecla> b) {
    if (b.length > a.length) return false;
    for (var i = 1; i <= b.length; i++) {
      if (a[a.length - i] != b[b.length - i]) return false;
    }
    return true;
  }
}

const _s = Tecla.subir;
const _b = Tecla.bajar;

/// Patrones que se pueden elegir en los ajustes.
const patronesDisponibles = <Patron>[
  Patron('subir3', 'Subir volumen 3 veces', [_s, _s, _s]),
  Patron('bajar3', 'Bajar volumen 3 veces', [_b, _b, _b]),
  Patron('subir5', 'Subir volumen 5 veces', [_s, _s, _s, _s, _s]),
  Patron('bajar5', 'Bajar volumen 5 veces', [_b, _b, _b, _b, _b]),
  Patron('subir_bajar', 'Subir, bajar, subir, bajar', [_s, _b, _s, _b]),
  Patron('bajar_subir', 'Bajar, subir, bajar, subir', [_b, _s, _b, _s]),
];

Patron? patronPorId(String? id) {
  for (final p in patronesDisponibles) {
    if (p.id == id) return p;
  }
  return null;
}

/// Reconoce patrones en las pulsaciones de los botones de volumen.
///
/// Para no dispararse por accidente:
/// - las pulsaciones tienen que ser seguidas: si pasan más de [maxEntre]
///   entre dos, se empieza de cero;
/// - mantener el botón apretado (para subir el volumen de a poco) no cuenta:
///   las repeticiones automáticas llegan a menos de [minEntre] y borran lo
///   que se llevaba.
class DetectorPatrones {
  DetectorPatrones({
    this.maxEntre = const Duration(milliseconds: 700),
    this.minEntre = const Duration(milliseconds: 90),
  });

  final Duration maxEntre;
  final Duration minEntre;

  final _teclas = <Tecla>[];
  int? _ultimaMs;
  Tecla? _ultimaTecla;

  void reiniciar() {
    _teclas.clear();
    _ultimaMs = null;
    _ultimaTecla = null;
  }

  /// Registra una pulsación ([ms] en un reloj que no retrocede) y devuelve
  /// la acción cuyo patrón se acaba de completar, o `null`.
  AccionBoton? registrar(
    Tecla tecla,
    int ms,
    Map<AccionBoton, Patron> patrones,
  ) {
    final anterior = _ultimaMs;
    final mismaTecla = _ultimaTecla == tecla;
    _ultimaMs = ms;
    _ultimaTecla = tecla;

    if (anterior != null) {
      final entre = ms - anterior;
      if (mismaTecla && entre < minEntre.inMilliseconds) {
        // Botón mantenido: está ajustando el volumen, no haciendo un patrón.
        _teclas.clear();
        return null;
      }
      if (entre > maxEntre.inMilliseconds) _teclas.clear();
    }
    _teclas.add(tecla);

    // Primero los patrones más largos (no deberían chocar, pero por si acaso).
    final ordenados = patrones.entries.toList()
      ..sort((a, b) => b.value.secuencia.length - a.value.secuencia.length);
    for (final MapEntry(key: accion, value: patron) in ordenados) {
      if (Patron._terminaEn(_teclas, patron.secuencia)) {
        _teclas.clear();
        return accion;
      }
    }
    // No hace falta guardar más que el patrón más largo.
    const maximo = 5;
    if (_teclas.length > maximo) {
      _teclas.removeRange(0, _teclas.length - maximo);
    }
    return null;
  }
}
