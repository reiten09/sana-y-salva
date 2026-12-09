import 'dart:io' show Platform;

import 'package:another_telephony/telephony.dart';
import 'package:url_launcher/url_launcher.dart';

import '../src/rust/api/sos.dart';

/// Resultado de un envío de alerta.
enum ResultadoEnvio {
  /// Los SMS salieron directamente (Android con permiso).
  enviado,

  /// Se abrió la app de mensajes con el texto listo; la usuaria debe tocar
  /// "Enviar" (siempre en iOS, o en Android sin permiso de SMS).
  abiertoEnMensajes,

  /// No había destinatarios.
  sinDestinatarios,

  fallo,
}

abstract class ServicioAlertas {
  Future<ResultadoEnvio> enviar(AlertaSos alerta);
}

/// Envía la alerta por SMS.
///
/// - Android: envía directo con `another_telephony` (permiso SEND_SMS).
/// - iOS: Apple no permite enviar SMS sin intervención, así que se abre la
///   app Mensajes con los destinatarios y el texto ya escritos.
class ServicioAlertasSms implements ServicioAlertas {
  @override
  Future<ResultadoEnvio> enviar(AlertaSos alerta) async {
    if (alerta.destinatarios.isEmpty) return ResultadoEnvio.sinDestinatarios;

    if (Platform.isAndroid) {
      final telefonia = Telephony.instance;
      final permiso = await telefonia.requestSmsPermissions ?? false;
      if (permiso) {
        try {
          // Se envían todos a la vez, no uno tras otro.
          await Future.wait([
            for (final numero in alerta.destinatarios)
              telefonia.sendSms(
                to: numero,
                message: alerta.mensaje,
                isMultipart: true,
              ),
          ]);
          return ResultadoEnvio.enviado;
        } catch (_) {
          // Si falla el envío directo, se intenta con la app de mensajes.
        }
      }
    }
    return _abrirMensajes(alerta);
  }

  Future<ResultadoEnvio> _abrirMensajes(AlertaSos alerta) async {
    // iOS usa "&" para el cuerpo y Android "?"; ambos aceptan varios
    // destinatarios separados por coma.
    final separador = Platform.isIOS ? '&' : '?';
    final destinatarios = alerta.destinatarios.join(',');
    final cuerpo = Uri.encodeComponent(alerta.mensaje);
    final uri = Uri.parse('sms:$destinatarios${separador}body=$cuerpo');
    final ok = await launchUrl(uri);
    return ok ? ResultadoEnvio.abiertoEnMensajes : ResultadoEnvio.fallo;
  }
}

/// Implementación para pruebas: guarda las alertas en memoria.
class ServicioAlertasSimulado implements ServicioAlertas {
  final List<AlertaSos> enviadas = [];

  @override
  Future<ResultadoEnvio> enviar(AlertaSos alerta) async {
    if (alerta.destinatarios.isEmpty) return ResultadoEnvio.sinDestinatarios;
    enviadas.add(alerta);
    return ResultadoEnvio.enviado;
  }
}
