import '../src/rust/api/ubicacion.dart';

/// Acceso al GPS del teléfono.
///
/// Pendiente: implementar con el plugin `geolocator` y pedir permisos
/// (incluida ubicación en segundo plano para compartir ruta).
abstract class ServicioUbicacion {
  Future<PuntoGeo?> ubicacionActual();
  Stream<PuntoGeo> seguirUbicacion();
}

/// Implementación provisional que devuelve un punto fijo en Santiago.
class ServicioUbicacionSimulado implements ServicioUbicacion {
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
