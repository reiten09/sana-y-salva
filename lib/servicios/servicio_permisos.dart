import 'dart:io' show Platform;

import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'canal_distribucion.dart';

/// Permisos que usa la app, con la explicación que se muestra antes de
/// pedirlos.
enum PermisoApp {
  ubicacion(
    'Ubicación',
    Icons.location_on,
    'Para incluir dónde estás en la alerta SOS y en el trayecto que '
        'compartes. Solo se usa cuando tú activas una de esas funciones.',
  ),
  sms(
    'Enviar SMS',
    Icons.sms,
    'Para que la alerta SOS llegue a tus contactos por SMS sin que tengas '
        'que tocar nada más, incluso sin internet.',
  ),
  notificaciones(
    'Notificaciones',
    Icons.notifications,
    'Para avisarte de mensajes, solicitudes y alertas SOS de tus contactos '
        'aunque la app esté cerrada (sin mostrar lo que dicen), y para el '
        'aviso mientras compartes tu trayecto.',
  ),
  microfono(
    'Micrófono',
    Icons.mic,
    'Para grabar audio como evidencia cuando tú lo pidas.',
  ),
  contactos(
    'Contactos',
    Icons.contacts,
    'Para que elijas a tus contactos de confianza desde tu agenda. Solo se '
        'guardan los que selecciones; el resto no se guarda en ningún lado.',
  );

  const PermisoApp(this.titulo, this.icono, this.explicacion);

  final String titulo;
  final IconData icono;
  final String explicacion;

  /// En iOS no hay permiso de SMS (se abre Mensajes) y la notificación del
  /// trayecto no hace falta (iOS muestra el indicador azul). La versión de
  /// Google Play tampoco pide SMS (ver [smsDirectoPermitido]).
  bool get aplica => switch (this) {
    PermisoApp.sms => Platform.isAndroid && smsDirectoPermitido,
    PermisoApp.notificaciones => Platform.isAndroid,
    _ => Platform.isAndroid || Platform.isIOS,
  };
}

/// Estado de un permiso, simplificado para la interfaz.
enum EstadoPermiso { concedido, pendiente, bloqueado }

/// Consulta y pide permisos.
///
/// La ubicación se maneja con `geolocator` (es el plugin que la usa); el
/// resto con `permission_handler`.
class ServicioPermisos {
  const ServicioPermisos();

  Permission _permiso(PermisoApp p) => switch (p) {
    PermisoApp.ubicacion => Permission.locationWhenInUse,
    PermisoApp.sms => Permission.sms,
    PermisoApp.notificaciones => Permission.notification,
    PermisoApp.microfono => Permission.microphone,
    PermisoApp.contactos => Permission.contacts,
  };

  Future<EstadoPermiso> estado(PermisoApp p) async {
    if (!p.aplica) return EstadoPermiso.concedido;
    if (p == PermisoApp.ubicacion) {
      return switch (await Geolocator.checkPermission()) {
        LocationPermission.always ||
        LocationPermission.whileInUse => EstadoPermiso.concedido,
        LocationPermission.deniedForever => EstadoPermiso.bloqueado,
        _ => EstadoPermiso.pendiente,
      };
    }
    final s = await _permiso(p).status;
    if (s.isGranted || s.isLimited || s.isProvisional) {
      return EstadoPermiso.concedido;
    }
    return s.isPermanentlyDenied || s.isRestricted
        ? EstadoPermiso.bloqueado
        : EstadoPermiso.pendiente;
  }

  /// Muestra el diálogo del sistema. Devuelve el estado final.
  Future<EstadoPermiso> pedir(PermisoApp p) async {
    if (!p.aplica) return EstadoPermiso.concedido;
    if (p == PermisoApp.ubicacion) {
      final r = await Geolocator.requestPermission();
      return switch (r) {
        LocationPermission.always ||
        LocationPermission.whileInUse => EstadoPermiso.concedido,
        LocationPermission.deniedForever => EstadoPermiso.bloqueado,
        _ => EstadoPermiso.pendiente,
      };
    }
    await _permiso(p).request();
    return estado(p);
  }

  Future<void> abrirAjustes() => openAppSettings();

  /// Pide en contexto: si falta el permiso, explica para qué sirve y luego
  /// muestra el diálogo del sistema. Si está bloqueado, ofrece abrir los
  /// ajustes. Devuelve `true` si quedó concedido.
  ///
  /// En una emergencia (SOS) no se usa: ahí se pide directo, sin explicación,
  /// para no perder tiempo.
  Future<bool> asegurar(BuildContext context, PermisoApp p) async {
    var e = await estado(p);
    if (e == EstadoPermiso.concedido) return true;
    if (!context.mounted) return false;
    final bloqueado = e == EstadoPermiso.bloqueado;
    final seguir = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: Icon(p.icono),
        title: Text('Permiso: ${p.titulo}'),
        content: Text(
          bloqueado
              ? '${p.explicacion}\n\nLo desactivaste antes. Actívalo en los '
                    'ajustes del teléfono.'
              : p.explicacion,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Ahora no'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(bloqueado ? 'Abrir ajustes' : 'Continuar'),
          ),
        ],
      ),
    );
    if (seguir != true) return false;
    if (bloqueado) {
      await abrirAjustes();
      return false;
    }
    e = await pedir(p);
    return e == EstadoPermiso.concedido;
  }

  static const _claveRevisados = 'permisos.revisados_v1';

  /// Indica si ya se mostró la pantalla de permisos al menos una vez.
  Future<bool> yaRevisados() async =>
      (await SharedPreferences.getInstance()).getBool(_claveRevisados) ?? false;

  Future<void> marcarRevisados() async =>
      (await SharedPreferences.getInstance()).setBool(_claveRevisados, true);
}
