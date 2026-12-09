import 'dart:convert';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'config_supabase.dart';

/// Error del servidor con un mensaje para mostrar.
class ErrorServidor implements Exception {
  ErrorServidor(this.mensaje, {this.codigo});
  final String mensaje;
  final int? codigo;
  @override
  String toString() => mensaje;
}

/// Fila de la tabla `cuentas` (los binarios van en base64).
typedef FilaCuenta = Map<String, dynamic>;

/// Habla con Supabase. Nunca recibe la contraseña ni las palabras: solo las
/// claves que deriva el núcleo Rust.
abstract class ServidorCuentas {
  Future<void> crear(FilaCuenta fila, String claveAcceso);
  Future<FilaCuenta> iniciarSesion(String usuario, String claveAcceso);

  /// Comprueba el verificador y devuelve la clave envuelta con las palabras.
  Future<String> verificarPalabras(String usuario, String verificador);

  Future<void> cambiarPorPalabras({
    required String usuario,
    required String verificador,
    required String nuevaClaveAcceso,
    required String nuevaClaveEnvueltaContrasena,
  });

  /// Sesión del servidor como JSON (con su token de renovación), para
  /// guardarla en el teléfono. Emite `null` cuando la sesión se cierra.
  Stream<String?> get cambiosSesion;

  /// Vuelve a abrir una sesión guardada. `false` si ya no sirve o no hay
  /// conexión (la app sigue funcionando sin servidor).
  Future<bool> restaurarSesion(String json);

  Future<void> cerrarSesionServidor();

  /// Elimina la cuenta de la sesión actual y todos sus datos del servidor.
  Future<void> eliminarCuenta();
}

class ServidorSupabase implements ServidorCuentas {
  ServidorSupabase()
    : _cliente = SupabaseClient(
        urlSupabase,
        llavePublicableSupabase,
        // La mensajería mantiene la sesión abierta (y el canal en tiempo
        // real), así que el token se renueva solo.
        authOptions: const AuthClientOptions(autoRefreshToken: true),
      );

  final SupabaseClient _cliente;

  /// Cliente con la sesión de la usuaria (para la mensajería).
  SupabaseClient get cliente => _cliente;

  /// Supabase Auth exige un correo: se usa uno que nunca recibe nada.
  static String correo(String usuario) =>
      '$usuario@usuarios.app-segura.invalid';

  Future<Map<String, dynamic>> _funcion(
    String nombre,
    Map<String, dynamic> cuerpo,
  ) async {
    try {
      final r = await _cliente.functions.invoke(nombre, body: cuerpo);
      return (r.data as Map).cast<String, dynamic>();
    } on FunctionException catch (e) {
      final detalle = e.details;
      final mensaje = detalle is Map && detalle['error'] is String
          ? detalle['error'] as String
          : 'No se pudo conectar con el servidor.';
      throw ErrorServidor(mensaje, codigo: e.status);
    } catch (_) {
      throw ErrorServidor('No se pudo conectar con el servidor.');
    }
  }

  @override
  Future<void> crear(FilaCuenta fila, String claveAcceso) async {
    await _funcion('crear-cuenta', {...fila, 'clave_acceso': claveAcceso});
  }

  @override
  Future<FilaCuenta> iniciarSesion(String usuario, String claveAcceso) async {
    try {
      await _cliente.auth.signInWithPassword(
        email: correo(usuario),
        password: claveAcceso,
      );
    } on AuthException {
      throw ErrorServidor('Usuario o contraseña incorrectos.', codigo: 401);
    } catch (_) {
      throw ErrorServidor('No se pudo conectar con el servidor.');
    }
    return await _cliente.from('cuentas').select().single();
  }

  @override
  Future<String> verificarPalabras(String usuario, String verificador) async {
    final r = await _funcion('recuperar-cuenta', {
      'usuario': usuario,
      'verificador': verificador,
    });
    return r['clave_envuelta_palabras'] as String;
  }

  @override
  Future<void> cambiarPorPalabras({
    required String usuario,
    required String verificador,
    required String nuevaClaveAcceso,
    required String nuevaClaveEnvueltaContrasena,
  }) async {
    await _funcion('recuperar-cuenta', {
      'usuario': usuario,
      'verificador': verificador,
      'nueva_clave_acceso': nuevaClaveAcceso,
      'nueva_clave_envuelta_contrasena': nuevaClaveEnvueltaContrasena,
    });
  }

  @override
  Stream<String?> get cambiosSesion => _cliente.auth.onAuthStateChange
      // `initialSession` llega vacío al abrir la app: no debe borrar nada.
      .where(
        (e) => const {
          AuthChangeEvent.signedIn,
          AuthChangeEvent.tokenRefreshed,
          AuthChangeEvent.signedOut,
        }.contains(e.event),
      )
      .map((e) => e.session == null ? null : jsonEncode(e.session!.toJson()));

  @override
  Future<bool> restaurarSesion(String json) async {
    try {
      // Si el token venció, lo renueva con el token de renovación.
      await _cliente.auth.recoverSession(json);
      return _cliente.auth.currentSession != null;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> eliminarCuenta() async {
    await _funcion('eliminar-cuenta', const {});
  }

  @override
  Future<void> cerrarSesionServidor() async {
    try {
      await _cliente.auth.signOut(scope: SignOutScope.local);
    } catch (_) {}
  }
}

/// `null` si la app aún no tiene un proyecto Supabase configurado.
ServidorCuentas? crearServidorCuentas() =>
    urlSupabase.isEmpty ? null : ServidorSupabase();
