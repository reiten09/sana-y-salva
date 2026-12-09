import 'almacen_seguro.dart';
import 'info_dispositivo.dart';
import 'servicio_agenda.dart';
import 'servicio_alertas.dart';
import 'servicio_grabacion.dart';
import 'servicio_permisos.dart';
import 'servicio_ubicacion.dart';
import 'servidor_admin.dart';
import 'servidor_cuentas.dart';
import 'servidor_evidencia.dart';
import 'servidor_sugerencias.dart';
import 'servidor_trayectos.dart';

/// Punto único para obtener los servicios de plataforma.
///
/// Las pruebas pueden reemplazarlos por las versiones simuladas.
class Servicios {
  Servicios._();

  static ServicioUbicacion ubicacion = ServicioUbicacionGps();
  static ServicioAlertas alertas = ServicioAlertasSms();
  static ServicioGrabacion grabacion = ServicioGrabacionAudio();
  static ServicioPermisos permisos = const ServicioPermisos();
  static ServicioAgenda agenda = ServicioAgendaTelefono();
  static AlmacenSeguro almacen = AlmacenSeguroCifrado();

  /// `null` mientras la app no tenga un proyecto Supabase configurado.
  static ServidorCuentas? cuentas = crearServidorCuentas();

  /// Trayecto en vivo para el enlace de WhatsApp.
  static ServidorTrayectos trayectos = ServidorTrayectosSupabase();

  /// Sube audios de evidencia para mandarlos con un enlace.
  static ServidorEvidencia evidencia = ServidorEvidenciaSupabase();

  /// Sugerencias para mejorar la app (solo se pueden enviar, no leer).
  static ServidorSugerencias sugerencias = ServidorSugerenciasSupabase();

  /// Funciones solo para administradoras (el servidor revisa el rol).
  static ServidorAdmin admin = ServidorAdminSupabase();

  /// Versión de la app y modelo del teléfono, para las sugerencias.
  static InfoDispositivo infoDispositivo = InfoDispositivoReal();
}
