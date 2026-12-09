import 'package:flutter/services.dart';

/// Impide capturas de pantalla y oculta la vista previa en "apps recientes"
/// mientras se ven las palabras de recuperación (Android, FLAG_SECURE).
///
/// Una captura de las palabras termina en la galería y, a veces, en la nube:
/// cualquiera con acceso al teléfono o a la cuenta de fotos podría robar la
/// cuenta. En iOS y en las pruebas no hace nada.
class PantallaPrivada {
  static const _canal = MethodChannel('sanaysalva/botones');

  static Future<void> activar() => _cambiar(true);
  static Future<void> desactivar() => _cambiar(false);

  static Future<void> _cambiar(bool activa) async {
    try {
      await _canal.invokeMethod<void>('pantallaPrivada', activa);
    } on MissingPluginException {
      // iOS o pruebas: no hay canal.
    } on PlatformException {
      // No debe impedir crear o recuperar la cuenta.
    }
  }
}
