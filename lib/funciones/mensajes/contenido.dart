import 'dart:convert';

/// Qué va dentro de un mensaje cifrado.
///
/// Un mensaje normal es su texto tal cual. Una reacción es un mensaje
/// cifrado más, que empieza con el carácter de control U+0001 seguido de
/// JSON: `{"t":"r","m":<id del mensaje>,"e":"❤️"}` (`"e":""` la quita).
/// Así el servidor no distingue una reacción de un mensaje corto: no hace
/// falta ninguna tabla nueva ni se revela nada más.
sealed class Contenido {
  const Contenido();

  static const _marca = '\u0001';

  static Contenido leer(String claro) {
    if (claro.startsWith(_marca)) {
      try {
        final j = jsonDecode(claro.substring(1));
        if (j is Map && j['t'] == 'r' && j['m'] is int && j['e'] is String) {
          return Reaccion(j['m'] as int, j['e'] as String);
        }
      } catch (_) {}
      return const Desconocido();
    }
    return Texto(claro);
  }

  String escribir();
}

class Texto extends Contenido {
  const Texto(this.texto);
  final String texto;

  @override
  String escribir() =>
      // Nadie puede hacer pasar su texto por una reacción.
      texto.replaceAll(Contenido._marca, '');
}

class Reaccion extends Contenido {
  const Reaccion(this.mensaje, this.emoji);
  final int mensaje;

  /// Vacío = quitar la reacción.
  final String emoji;

  @override
  String escribir() =>
      '${Contenido._marca}${jsonEncode({'t': 'r', 'm': mensaje, 'e': emoji})}';
}

/// Un tipo de contenido de una versión más nueva de la app.
class Desconocido extends Contenido {
  const Desconocido();
  @override
  String escribir() => '';
}

/// Emojis disponibles para reaccionar.
const emojisReaccion = ['❤️', '👍', '😂', '😮', '😢', '🙏'];
