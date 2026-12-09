import 'package:supabase_flutter/supabase_flutter.dart';

import '../src/rust/api/ubicacion.dart';
import 'config_supabase.dart';
import 'servicios.dart';
import 'servidor_cuentas.dart';

/// Trayecto publicado en el servidor para verlo con un enlace.
class TrayectoEnVivo {
  const TrayectoEnVivo({
    required this.id,
    required this.token,
    required this.venceEn,
  });

  final String id;
  final String token;
  final DateTime venceEn;

  String get enlace => '$urlPaginaTrayecto#$token';
}

/// Publica el trayecto en Supabase (ver
/// `supabase/migrations/20261209050000_trayectos_compartidos.sql`).
abstract class ServidorTrayectos {
  Future<TrayectoEnVivo> iniciar(String nombre, {int horas = 8});
  Future<void> publicar(String trayecto, PuntoGeo punto);
  Future<void> terminar(String trayecto);
}

class ServidorTrayectosSupabase implements ServidorTrayectos {
  SupabaseClient get _c {
    final s = Servicios.cuentas;
    if (s is! ServidorSupabase) {
      throw ErrorServidor('El servidor no está configurado.');
    }
    if (s.cliente.auth.currentSession == null) {
      throw ErrorServidor('Inicia sesión para compartir tu trayecto en vivo.');
    }
    return s.cliente;
  }

  @override
  Future<TrayectoEnVivo> iniciar(String nombre, {int horas = 8}) async {
    try {
      final filas = await _c.rpc(
        'iniciar_trayecto',
        params: {'p_nombre': nombre, 'p_horas': horas},
      ) as List;
      final f = (filas.single as Map).cast<String, dynamic>();
      return TrayectoEnVivo(
        id: f['id'] as String,
        token: f['token'] as String,
        venceEn: DateTime.parse(f['vence_en'] as String),
      );
    } on ErrorServidor {
      rethrow;
    } catch (_) {
      throw ErrorServidor('No se pudo conectar con el servidor.');
    }
  }

  @override
  Future<void> publicar(String trayecto, PuntoGeo punto) => _c.rpc(
    'publicar_posicion',
    params: {
      'p_trayecto': trayecto,
      'p_latitud': punto.latitud,
      'p_longitud': punto.longitud,
    },
  );

  @override
  Future<void> terminar(String trayecto) =>
      _c.rpc('terminar_trayecto', params: {'p_trayecto': trayecto});
}

/// Para pruebas: guarda todo en memoria.
class ServidorTrayectosSimulado implements ServidorTrayectos {
  final List<PuntoGeo> publicados = [];
  final List<String> terminados = [];

  @override
  Future<TrayectoEnVivo> iniciar(String nombre, {int horas = 8}) async =>
      TrayectoEnVivo(
        id: 'prueba',
        token: 'a' * 48,
        venceEn: DateTime.now().add(Duration(hours: horas)),
      );

  @override
  Future<void> publicar(String trayecto, PuntoGeo punto) async =>
      publicados.add(punto);

  @override
  Future<void> terminar(String trayecto) async => terminados.add(trayecto);
}
