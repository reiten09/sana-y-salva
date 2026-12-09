import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';

/// Puente con el código nativo de las funciones de seguridad extra
/// (`PuenteSeguridad.kt` en Android, `SeguridadExtra` en `AppDelegate.swift`).
///
/// En las pruebas y en la web no hace nada.
class CanalSeguridad {
  CanalSeguridad._();
  static final instancia = CanalSeguridad._();

  static const _metodos = MethodChannel('sanaysalva/seguridad');

  bool get disponible => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  Future<T?> _llamar<T>(String metodo, [Object? args]) async {
    if (!disponible) return null;
    try {
      return await _metodos.invokeMethod<T>(metodo, args);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// Programa las alarmas del sistema del temporizador de llegada.
  /// Devuelve `false` si Android no deja alarmas exactas (pueden atrasarse).
  Future<bool> programarLlegada({
    required DateTime fin,
    DateTime? recordatorio,
  }) async =>
      await _llamar<bool>('programarLlegada', {
        'finMs': fin.millisecondsSinceEpoch,
        'recordatorioMs': recordatorio?.millisecondsSinceEpoch,
      }) ??
      true;

  Future<void> cancelarLlegada() => _llamar<void>('cancelarLlegada');

  Future<void> avisoLlegada({required String titulo, required String texto}) =>
      _llamar<void>('avisoLlegada', {'titulo': titulo, 'texto': texto});

  /// Android 12+: si la app puede programar alarmas exactas.
  Future<bool> alarmasExactas() async =>
      await _llamar<bool>('alarmasExactas') ?? true;

  /// Abre el ajuste de Android para permitir alarmas exactas.
  Future<void> pedirAlarmasExactas() => _llamar<void>('pedirAlarmasExactas');

  Future<void> sonarLlamada(String nombre) =>
      _llamar<void>('sonarLlamada', {'nombre': nombre});

  Future<void> pararLlamada() => _llamar<void>('pararLlamada');

  /// Cambia el ícono (y en Android el nombre) del lanzador.
  Future<void> cambiarIcono({required bool discreto}) =>
      _llamar<void>('cambiarIcono', discreto);

  /// Android: cierra la ventana y la quita de "apps recientes".
  Future<void> salirRapido() => _llamar<void>('salirRapido');
}
