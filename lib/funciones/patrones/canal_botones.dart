import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';

/// Lo que avisa la parte nativa (Android).
sealed class EventoBoton {
  const EventoBoton();
}

/// Se apretó un botón de volumen. [ms] es un reloj del sistema que no
/// retrocede.
class PulsacionBoton extends EventoBoton {
  const PulsacionBoton(this.subir, this.ms);
  final bool subir;
  final int ms;
}

/// La usuaria tocó "Cancelar" en la notificación de la cuenta atrás.
class CancelarDesdeNotificacion extends EventoBoton {
  const CancelarDesdeNotificacion();
}

/// Se abrió un enlace `sanaysalva://app/sos` o `sanaysalva://app/ruta`.
class EnlaceAccion extends EventoBoton {
  const EnlaceAccion(this.ruta);
  final String ruta;
}

/// Alarma o botón de la notificación de "Avísame si no llego":
/// `recordatorio`, `vencido` o `confirmar`.
class EventoLlegada extends EventoBoton {
  const EventoLlegada(this.tipo);
  final String tipo;
}

/// Puente con el código Android de los botones: escucha de teclas, servicio
/// en segundo plano, vibración y notificación de cuenta atrás.
///
/// En iOS (y en las pruebas) no hace nada: iOS no deja a las apps leer los
/// botones de volumen.
class CanalBotones {
  CanalBotones._();
  static final instancia = CanalBotones._();

  static const _metodos = MethodChannel('sanaysalva/botones');
  static const _eventos = EventChannel('sanaysalva/botones/eventos');

  bool get disponible => !kIsWeb && Platform.isAndroid;

  Stream<EventoBoton>? _flujo;

  Stream<EventoBoton> get eventos {
    if (!disponible) return const Stream.empty();
    return _flujo ??= _eventos
        .receiveBroadcastStream()
        .map(_convertir)
        .where((e) => e != null)
        .cast<EventoBoton>()
        .asBroadcastStream();
  }

  static EventoBoton? _convertir(dynamic e) {
    if (e is! Map) return null;
    return switch (e['evento']) {
      'tecla' => PulsacionBoton(e['tecla'] == 'subir', e['ms'] as int),
      'cancelar' => const CancelarDesdeNotificacion(),
      'enlace' => EnlaceAccion(e['ruta'] as String? ?? ''),
      'llegada' => EventoLlegada(e['tipo'] as String? ?? ''),
      _ => null,
    };
  }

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

  /// Servicio en primer plano que escucha el volumen con la pantalla
  /// apagada. Devuelve `true` si quedó funcionando.
  Future<bool> iniciarServicio() async =>
      await _llamar<bool>('iniciarServicio') ?? false;

  Future<void> detenerServicio() => _llamar<void>('detenerServicio');

  Future<bool> servicioActivo() async =>
      await _llamar<bool>('servicioActivo') ?? false;

  /// `detectado`, `cancelado`, `enviado` o `prueba`.
  Future<void> vibrar(String tipo) => _llamar<void>('vibrar', tipo);

  /// Mantiene la CPU despierta para que la cuenta atrás y el envío no se
  /// detengan con la pantalla apagada.
  Future<void> despertar(Duration duracion) =>
      _llamar<void>('despertar', duracion.inMilliseconds);

  Future<void> mostrarAviso({
    required String titulo,
    required String texto,
    bool cancelable = false,
  }) => _llamar<void>('mostrarAviso', {
    'titulo': titulo,
    'texto': texto,
    'cancelable': cancelable,
  });

  Future<void> quitarAviso() => _llamar<void>('quitarAviso');
}
