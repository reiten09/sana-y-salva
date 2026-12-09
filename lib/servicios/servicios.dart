import 'servicio_alertas.dart';
import 'servicio_grabacion.dart';
import 'servicio_ubicacion.dart';

/// Punto único para obtener los servicios de plataforma.
/// Cambia las implementaciones simuladas por las reales cuando estén listas.
class Servicios {
  Servicios._();

  static ServicioUbicacion ubicacion = ServicioUbicacionSimulado();
  static ServicioAlertas alertas = ServicioAlertasSimulado();
  static ServicioGrabacion grabacion = ServicioGrabacionSimulado();
}
