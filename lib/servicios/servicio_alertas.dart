import 'dart:io' show Platform;

import 'package:another_telephony/telephony.dart';
import 'package:url_launcher/url_launcher.dart';

import '../src/rust/api/sos.dart';
import 'canal_distribucion.dart';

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

/// Abre WhatsApp con un mensaje escrito; la usuaria elige a quién mandarlo.
Future<bool> abrirWhatsApp(String mensaje) async {
  final texto = Uri.encodeComponent(mensaje);
  // Primero la app; si no está instalada, wa.me abre WhatsApp Web o la tienda.
  final app = Uri.parse('whatsapp://send?text=$texto');
  if (await canLaunchUrl(app)) {
    return launchUrl(app, mode: LaunchMode.externalApplication);
  }
  return launchUrl(
    Uri.parse('https://wa.me/?text=$texto'),
    mode: LaunchMode.externalApplication,
  );
}

abstract class ServicioAlertas {
  /// Indica si los mensajes salen sin que la usuaria toque "Enviar".
  bool get enviaAutomaticamente;

  Future<ResultadoEnvio> enviarMensaje(
    String mensaje,
    List<String> destinatarios,
  );

  Future<ResultadoEnvio> enviar(AlertaSos alerta) =>
      enviarMensaje(alerta.mensaje, alerta.destinatarios);
}

/// Envía la alerta por SMS.
///
/// - Android, sabor `sideload`: envía directo con `another_telephony`
///   (permiso SEND_SMS).
/// - Android, sabor `play`: Google Play no permite SEND_SMS a una app que no
///   es la de SMS predeterminada, así que se abre Mensajes con todo escrito
///   (ver [smsDirectoPermitido]).
/// - iOS: Apple no permite enviar SMS sin intervención, así que se abre la
///   app Mensajes con los destinatarios y el texto ya escritos.
class ServicioAlertasSms extends ServicioAlertas {
  @override
  bool get enviaAutomaticamente => Platform.isAndroid && smsDirectoPermitido;

  @override
  Future<ResultadoEnvio> enviarMensaje(
    String mensaje,
    List<String> destinatarios,
  ) async {
    if (destinatarios.isEmpty) return ResultadoEnvio.sinDestinatarios;

    if (smsDirectoPermitido && Platform.isAndroid) {
      final telefonia = Telephony.instance;
      final permiso = await telefonia.requestSmsPermissions ?? false;
      if (permiso) {
        try {
          // Se envían todos a la vez, no uno tras otro.
          await Future.wait([
            for (final numero in destinatarios)
              telefonia.sendSms(
                to: numero,
                message: mensaje,
                isMultipart: true,
              ),
          ]);
          return ResultadoEnvio.enviado;
        } catch (_) {
          // Si falla el envío directo, se intenta con la app de mensajes.
        }
      }
    }
    return _abrirMensajes(mensaje, destinatarios);
  }

  Future<ResultadoEnvio> _abrirMensajes(
    String mensaje,
    List<String> destinatarios,
  ) async {
    // iOS usa "&" para el cuerpo y Android "?"; ambos aceptan varios
    // destinatarios separados por coma.
    final separador = Platform.isIOS ? '&' : '?';
    final numeros = destinatarios.join(',');
    final cuerpo = Uri.encodeComponent(mensaje);
    final uri = Uri.parse('sms:$numeros${separador}body=$cuerpo');
    final ok = await launchUrl(uri);
    return ok ? ResultadoEnvio.abiertoEnMensajes : ResultadoEnvio.fallo;
  }
}

/// Implementación para pruebas: guarda las alertas en memoria.
class ServicioAlertasSimulado extends ServicioAlertas {
  /// Mensajes enviados, con sus destinatarios.
  final List<(String, List<String>)> enviados = [];

  @override
  bool get enviaAutomaticamente => true;

  @override
  Future<ResultadoEnvio> enviarMensaje(
    String mensaje,
    List<String> destinatarios,
  ) async {
    if (destinatarios.isEmpty) return ResultadoEnvio.sinDestinatarios;
    enviados.add((mensaje, destinatarios));
    return ResultadoEnvio.enviado;
  }
}
