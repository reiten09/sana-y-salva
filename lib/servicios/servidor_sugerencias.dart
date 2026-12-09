import 'package:supabase_flutter/supabase_flutter.dart';

import 'config_supabase.dart';
import 'servicios.dart';
import 'servidor_cuentas.dart';

/// Tipo de sugerencia. [clave] es el valor que guarda el servidor.
enum CategoriaSugerencia {
  idea('idea', 'Una idea'),
  problema('problema', 'Algo no funciona'),
  diseno('diseno', 'Diseño'),
  seguridad('seguridad', 'Seguridad y privacidad'),
  otro('otro', 'Otro');

  const CategoriaSugerencia(this.clave, this.nombre);
  final String clave;
  final String nombre;
}

/// Lo que se manda al servidor. Nada más que esto sale del teléfono.
class Sugerencia {
  const Sugerencia({
    required this.categoria,
    required this.texto,
    this.valoracion,
    this.versionApp,
    this.dispositivo,
    this.anonima = true,
  });

  static const minimo = 10;
  static const maximo = 2000;

  final CategoriaSugerencia categoria;
  final String texto;

  /// De 1 a 5, o `null` si no quiso valorar.
  final int? valoracion;
  final String? versionApp;
  final String? dispositivo;

  /// Si es `true`, se manda sin sesión: el servidor no sabe quién es.
  final bool anonima;

  /// Mensaje de error para mostrar, o `null` si está bien.
  static String? validarTexto(String texto) {
    final t = texto.trim();
    if (t.length < minimo) {
      return 'Cuéntanos un poco más (al menos $minimo letras).';
    }
    if (t.length > maximo) return 'Máximo $maximo caracteres.';
    return null;
  }

  Map<String, dynamic> aParametros() => {
    'p_categoria': categoria.clave,
    'p_texto': texto.trim(),
    'p_valoracion': valoracion,
    'p_version_app': versionApp,
    'p_dispositivo': dispositivo,
  };
}

/// Manda sugerencias a Supabase (ver
/// `supabase/migrations/20261209093000_sugerencias.sql`). Solo puede
/// insertar: nadie puede leerlas desde la app.
abstract class ServidorSugerencias {
  Future<void> enviar(Sugerencia sugerencia);
}

class ServidorSugerenciasSupabase implements ServidorSugerencias {
  @override
  Future<void> enviar(Sugerencia s) async {
    if (urlSupabase.isEmpty) {
      throw ErrorServidor('El servidor no está configurado.');
    }
    final cuentas = Servicios.cuentas;
    final conSesion =
        cuentas is ServidorSupabase &&
        cuentas.cliente.auth.currentSession != null;

    // Firmada: con la sesión de la cuenta. Anónima (o sin sesión): un
    // cliente nuevo, sin sesión, que no guarda nada en el teléfono.
    final SupabaseClient cliente;
    var temporal = false;
    if (!s.anonima && conSesion) {
      cliente = cuentas.cliente;
    } else {
      cliente = SupabaseClient(
        urlSupabase,
        llavePublicableSupabase,
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      );
      temporal = true;
    }
    try {
      await cliente.rpc('enviar_sugerencia', params: s.aParametros());
    } on PostgrestException catch (e) {
      // P0001: mensajes escritos para mostrarse (límite, texto corto...).
      throw ErrorServidor(
        e.code == 'P0001' ? e.message : 'No se pudo enviar. Prueba más tarde.',
      );
    } catch (_) {
      throw ErrorServidor('No se pudo conectar. Revisa tu internet.');
    } finally {
      if (temporal) await cliente.dispose();
    }
  }
}

/// Para pruebas: guarda en memoria.
class ServidorSugerenciasSimulado implements ServidorSugerencias {
  final List<Sugerencia> enviadas = [];
  ErrorServidor? error;

  @override
  Future<void> enviar(Sugerencia sugerencia) async {
    if (error != null) throw error!;
    enviadas.add(sugerencia);
  }
}
