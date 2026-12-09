import 'almacen_seguro.dart';
import 'servicio_alertas.dart';
import 'servicio_grabacion.dart';
import 'servicio_ubicacion.dart';

/// Punto único para obtener los servicios de plataforma.
///
/// Las pruebas pueden reemplazarlos por las versiones simuladas.
class Servicios {
  Servicios._();

  static ServicioUbicacion ubicacion = ServicioUbicacionGps();
  static ServicioAlertas alertas = ServicioAlertasSms();
  static ServicioGrabacion grabacion = ServicioGrabacionSimulado();
  static AlmacenSeguro almacen = AlmacenSeguroCifrado();
}
