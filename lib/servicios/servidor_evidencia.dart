import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'servicios.dart';
import 'servidor_cuentas.dart';

/// Enlace temporal para escuchar un audio de evidencia.
class EnlaceEvidencia {
  const EnlaceEvidencia({required this.url, required this.venceEn});
  final String url;
  final DateTime venceEn;
}

/// Sube un audio de evidencia y devuelve un enlace que vence.
///
/// Ver `supabase/migrations/20261209070000_evidencia_storage.sql`: el bucket
/// es privado y cada usuaria solo puede escribir en su propia carpeta. El
/// enlace firmado es la única forma de oírlo sin iniciar sesión.
abstract class ServidorEvidencia {
  Future<EnlaceEvidencia> subir(
    String ruta,
    String huellaSha256, {
    int dias = 7,
  });
}

class ServidorEvidenciaSupabase implements ServidorEvidencia {
  static const bucket = 'evidencia';

  SupabaseClient get _c {
    final s = Servicios.cuentas;
    if (s is! ServidorSupabase) {
      throw ErrorServidor('El servidor no está configurado.');
    }
    if (s.cliente.auth.currentSession == null) {
      throw ErrorServidor('Inicia sesión para enviar el audio con un enlace.');
    }
    return s.cliente;
  }

  @override
  Future<EnlaceEvidencia> subir(
    String ruta,
    String huellaSha256, {
    int dias = 7,
  }) async {
    final c = _c;
    // Carpeta = id de la usuaria (lo exige la política del bucket). El nombre
    // es la huella: subir dos veces el mismo audio no crea copias.
    final destino = '${c.auth.currentUser!.id}/$huellaSha256.m4a';
    try {
      try {
        // Sin "upsert": la evidencia ya subida no se puede reemplazar (el
        // servidor tampoco lo permite).
        await c.storage
            .from(bucket)
            .upload(
              destino,
              File(ruta),
              fileOptions: const FileOptions(contentType: 'audio/mp4'),
            );
      } on StorageException catch (e) {
        // Ya estaba subido (mismo nombre = misma huella = mismo audio).
        if (!esDuplicado(e)) rethrow;
      }
      final segundos = dias * 24 * 60 * 60;
      final url = await c.storage
          .from(bucket)
          .createSignedUrl(destino, segundos);
      return EnlaceEvidencia(
        url: url,
        venceEn: DateTime.now().add(Duration(seconds: segundos)),
      );
    } on StorageException catch (e) {
      throw ErrorServidor('No se pudo subir el audio (${e.message}).');
    } on SocketException {
      throw ErrorServidor('Sin conexión a internet.');
    } catch (_) {
      throw ErrorServidor('No se pudo conectar con el servidor.');
    }
  }
}

/// `true` si Storage rechazó la subida porque el archivo ya existe.
bool esDuplicado(StorageException e) =>
    e.statusCode == '409' ||
    e.message.toLowerCase().contains('already exists') ||
    e.message.toLowerCase().contains('duplicate');

/// Para pruebas: no sube nada.
class ServidorEvidenciaSimulado implements ServidorEvidencia {
  final List<String> subidos = [];

  @override
  Future<EnlaceEvidencia> subir(
    String ruta,
    String huellaSha256, {
    int dias = 7,
  }) async {
    subidos.add(ruta);
    return EnlaceEvidencia(
      url: 'https://ejemplo.invalid/$huellaSha256',
      venceEn: DateTime.now().add(Duration(days: dias)),
    );
  }
}
