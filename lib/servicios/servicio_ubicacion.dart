import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import '../src/rust/api/ubicacion.dart';

/// Acceso al GPS del teléfono.
abstract class ServicioUbicacion {
  /// Pide permiso si hace falta. Devuelve `false` si la usuaria lo negó o
  /// el GPS está apagado.
  Future<bool> asegurarPermiso();

  /// Posición actual, o `null` si no se puede obtener.
  Future<PuntoGeo?> ubicacionActual();

  /// Ubicación para la alerta SOS: prioriza responder rápido. Usa una
  /// posición reciente si existe y si no espera el GPS poco tiempo.
  Future<PuntoGeo?> ubicacionParaSos();

  Stream<PuntoGeo> seguirUbicacion();
}

PuntoGeo _aPunto(Position p) => PuntoGeo(
  latitud: p.latitude,
  longitud: p.longitude,
  marcaTiempoMs: p.timestamp.millisecondsSinceEpoch,
);

/// Implementación real con el plugin `geolocator`.
class ServicioUbicacionGps implements ServicioUbicacion {
  @override
  Future<bool> asegurarPermiso() async {
    if (!await Geolocator.isLocationServiceEnabled()) return false;
    var permiso = await Geolocator.checkPermission();
    if (permiso == LocationPermission.denied) {
      permiso = await Geolocator.requestPermission();
    }
    return permiso == LocationPermission.always ||
        permiso == LocationPermission.whileInUse;
  }

  @override
  Future<PuntoGeo?> ubicacionActual() async {
    if (!await asegurarPermiso()) return null;
    try {
      final p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 10),
        ),
      );
      return _aPunto(p);
    } catch (_) {
      // Si no hay señal a tiempo, usa la última posición conocida.
      final ultima = await Geolocator.getLastKnownPosition();
      return ultima == null ? null : _aPunto(ultima);
    }
  }

  /// Una posición de hace menos que esto se considera vigente para el SOS.
  static const _antiguedadMaximaSos = Duration(minutes: 2);

  /// Precisión mínima (en metros) para usar la última posición conocida.
  static const _precisionMinimaSos = 100.0;

  /// Lo máximo que el SOS espera al GPS antes de enviar sin posición nueva.
  static const _esperaMaximaSos = Duration(seconds: 5);

  @override
  Future<PuntoGeo?> ubicacionParaSos() async {
    if (!await asegurarPermiso()) return null;
    Position? ultima;
    try {
      ultima = await Geolocator.getLastKnownPosition();
    } catch (_) {}
    if (ultima != null &&
        DateTime.now().difference(ultima.timestamp) < _antiguedadMaximaSos &&
        ultima.accuracy <= _precisionMinimaSos) {
      // Posición reciente y precisa: no hay que esperar al GPS.
      return _aPunto(ultima);
    }
    try {
      final p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: _esperaMaximaSos,
        ),
      );
      return _aPunto(p);
    } catch (_) {
      return ultima == null ? null : _aPunto(ultima);
    }
  }

  @override
  Stream<PuntoGeo> seguirUbicacion() =>
      Geolocator.getPositionStream(locationSettings: _ajustesSeguimiento())
          .map(_aPunto);

  /// Ajustes del seguimiento de ruta pensados para la batería: el GPS solo
  /// entrega una posición cada 10 s y cuando la persona se movió 20 m.
  static LocationSettings _ajustesSeguimiento() {
    const precision = LocationAccuracy.high;
    const filtroMetros = 20;
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return AndroidSettings(
          accuracy: precision,
          distanceFilter: filtroMetros,
          intervalDuration: const Duration(seconds: 10),
          // Servicio en primer plano: el trayecto sigue con la pantalla
          // apagada y Android muestra esta notificación mientras dure.
          foregroundNotificationConfig: const ForegroundNotificationConfig(
            notificationTitle: 'Compartiendo tu trayecto',
            notificationText:
                'Sana y Salva envía tu ubicación a tus contactos hasta que '
                'toques "Llegué bien".',
            notificationChannelName: 'Trayecto compartido',
            enableWakeLock: true,
            setOngoing: true,
          ),
        );
      case TargetPlatform.iOS:
        return AppleSettings(
          accuracy: precision,
          distanceFilter: filtroMetros,
          // Le dice a iOS que es un trayecto a pie o en vehículo, para que
          // ajuste el consumo del GPS.
          activityType: ActivityType.otherNavigation,
          // No pausar: si la persona se detiene, el seguimiento debe seguir.
          pauseLocationUpdatesAutomatically: false,
          // Sigue con el teléfono bloqueado; iOS muestra el indicador azul.
          allowBackgroundLocationUpdates: true,
          showBackgroundLocationIndicator: true,
        );
      default:
        return const LocationSettings(
          accuracy: precision,
          distanceFilter: filtroMetros,
        );
    }
  }
}

/// Implementación para pruebas: punto fijo en Santiago.
class ServicioUbicacionSimulado implements ServicioUbicacion {
  @override
  Future<bool> asegurarPermiso() async => true;

  @override
  Future<PuntoGeo?> ubicacionActual() async => PuntoGeo(
    latitud: -33.4489,
    longitud: -70.6693,
    marcaTiempoMs: DateTime.now().millisecondsSinceEpoch,
  );

  @override
  Future<PuntoGeo?> ubicacionParaSos() => ubicacionActual();

  @override
  Stream<PuntoGeo> seguirUbicacion() => Stream.periodic(
    const Duration(seconds: 5),
    (i) => PuntoGeo(
      latitud: -33.4489 + i * 0.0001,
      longitud: -70.6693,
      marcaTiempoMs: DateTime.now().millisecondsSinceEpoch,
    ),
  );
}
