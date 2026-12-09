import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Guarda la sesión en el teléfono para no pedir la contraseña cada vez que
/// se abre la app.
///
/// Se guardan dos cosas, ambas en el almacén seguro del sistema (Keystore en
/// Android, Keychain en iOS), nunca en texto plano:
///
/// - la clave de cuenta ya abierta, que es lo que la contraseña protege, y
/// - la sesión de Supabase (token de acceso y de renovación).
///
/// "Cerrar sesión" borra ambas: la próxima vez se pide la contraseña.
abstract class AlmacenSesion {
  Future<Uint8List?> leerClave();
  Future<void> guardarClave(Uint8List clave);
  Future<String?> leerServidor();
  Future<void> guardarServidor(String? json);
  Future<void> borrar();

  /// Pedir huella o patrón al abrir la app: `null` si aún no se preguntó.
  Future<bool?> leerBloqueo();
  Future<void> guardarBloqueo(bool activo);
}

class AlmacenSesionSeguro implements AlmacenSesion {
  static const _clave = 'sesion.clave_cuenta.v1';
  static const _servidor = 'sesion.supabase.v1';
  static const _bloqueo = 'sesion.bloqueo.v1';

  final _seguro = const FlutterSecureStorage();

  @override
  Future<Uint8List?> leerClave() async {
    try {
      final v = await _seguro.read(key: _clave);
      return v == null ? null : base64Decode(v);
    } catch (_) {
      // Si el almacén no se puede leer (p. ej. tras restaurar el teléfono),
      // simplemente se pide la contraseña.
      return null;
    }
  }

  @override
  Future<void> guardarClave(Uint8List clave) =>
      _seguro.write(key: _clave, value: base64Encode(clave));

  @override
  Future<String?> leerServidor() async {
    try {
      return await _seguro.read(key: _servidor);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> guardarServidor(String? json) => json == null
      ? _seguro.delete(key: _servidor)
      : _seguro.write(key: _servidor, value: json);

  @override
  Future<void> borrar() async {
    await _seguro.delete(key: _clave);
    await _seguro.delete(key: _servidor);
  }

  @override
  Future<bool?> leerBloqueo() async {
    try {
      final v = await _seguro.read(key: _bloqueo);
      return v == null ? null : v == '1';
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> guardarBloqueo(bool activo) =>
      _seguro.write(key: _bloqueo, value: activo ? '1' : '0');
}

/// Para pruebas.
class AlmacenSesionEnMemoria implements AlmacenSesion {
  Uint8List? clave;
  String? servidor;
  bool? bloqueo;

  @override
  Future<Uint8List?> leerClave() async => clave;
  @override
  Future<void> guardarClave(Uint8List c) async => clave = c;
  @override
  Future<String?> leerServidor() async => servidor;
  @override
  Future<void> guardarServidor(String? json) async => servidor = json;
  @override
  Future<void> borrar() async {
    clave = null;
    servidor = null;
  }

  @override
  Future<bool?> leerBloqueo() async => bloqueo;
  @override
  Future<void> guardarBloqueo(bool activo) async => bloqueo = activo;
}
