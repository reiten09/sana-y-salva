import 'package:geolocator/geolocator.dart';

import '../src/rust/api/ubicacion.dart';

/// Acceso al GPS del teléfono.
abstract class ServicioUbicacion {
  /// Pide permiso si hace falta. Devuelve `false` si la usuaria lo negó o
  /// el GPS está apagado.
  Future<bool> asegurarPermiso();

  /// Posición actual, o `null` si no se puede obtener.
  Future<PuntoGeo?> ubicacionActual();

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

  @override
  Stream<PuntoGeo> seguirUbicacion() => Geolocator.getPositionStream(
    locationSettings: const LocationSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: 20,
    ),
  ).map(_aPunto);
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
  Stream<PuntoGeo> seguirUbicacion() => Stream.periodic(
    const Duration(seconds: 5),
    (i) => PuntoGeo(
      latitud: -33.4489 + i * 0.0001,
      longitud: -70.6693,
      marcaTiempoMs: DateTime.now().millisecondsSinceEpoch,
    ),
  );
}
