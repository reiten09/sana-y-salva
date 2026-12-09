import '../src/rust/api/sos.dart';

/// Envío de la alerta SOS a los contactos.
///
/// Pendiente: SMS (`telephony` en Android / `url_launcher` en iOS),
/// notificaciones (`flutter_local_notifications`) y servicio en segundo
/// plano (`flutter_background_service`) para que funcione con la pantalla
/// bloqueada.
abstract class ServicioAlertas {
  Future<void> enviar(AlertaSos alerta);
}

class ServicioAlertasSimulado implements ServicioAlertas {
  final List<AlertaSos> enviadas = [];

  @override
  Future<void> enviar(AlertaSos alerta) async => enviadas.add(alerta);
}
