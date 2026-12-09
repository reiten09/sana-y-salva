import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../src/rust/api/cifrado.dart';

/// Guarda textos cifrados en el teléfono.
///
/// La clave vive en el almacén seguro del sistema (Keychain en iOS,
/// Keystore en Android). Los datos se cifran en el núcleo Rust con
/// ChaCha20-Poly1305 y se guardan en `SharedPreferences` como base64.
abstract class AlmacenSeguro {
  Future<String?> leer(String nombre);
  Future<void> escribir(String nombre, String valor);

  /// Borra todo lo guardado y la clave (al eliminar la cuenta).
  Future<void> borrarTodo();
}

class AlmacenSeguroCifrado implements AlmacenSeguro {
  static const _nombreClave = 'clave_maestra_v1';
  static const _prefijo = 'cifrado.';

  final _seguro = const FlutterSecureStorage();

  // Se guardan los Future (no solo el resultado) para que las lecturas que
  // ocurren a la vez al iniciar la app compartan un único acceso al
  // Keychain/Keystore, que es lento. Además evita que dos escrituras
  // simultáneas en el primer uso generen dos claves distintas.
  Future<Uint8List>? _clave;
  Future<SharedPreferences>? _prefs;

  Future<Uint8List> _obtenerClave() =>
      _clave ??= _cargarClave().catchError((Object e) {
        _clave = null; // Permite reintentar si el almacén falló.
        throw e;
      });

  Future<Uint8List> _cargarClave() async {
    final guardada = await _seguro.read(key: _nombreClave);
    if (guardada != null) return base64Decode(guardada);
    final nueva = generarClave();
    await _seguro.write(key: _nombreClave, value: base64Encode(nueva));
    return nueva;
  }

  Future<SharedPreferences> _preferencias() =>
      _prefs ??= SharedPreferences.getInstance();

  @override
  Future<String?> leer(String nombre) async {
    final prefs = await _preferencias();
    final guardado = prefs.getString('$_prefijo$nombre');
    if (guardado == null) return null;
    // Cifrar y descifrar son llamadas síncronas a Rust (< 10 µs).
    final datos = descifrar(
      clave: await _obtenerClave(),
      mensaje: base64Decode(guardado),
    );
    return utf8.decode(datos);
  }

  @override
  Future<void> escribir(String nombre, String valor) async {
    final cifrado = cifrar(
      clave: await _obtenerClave(),
      datos: utf8.encode(valor),
    );
    final prefs = await _preferencias();
    await prefs.setString('$_prefijo$nombre', base64Encode(cifrado));
  }

  @override
  Future<void> borrarTodo() async {
    final prefs = await _preferencias();
    // Todas las preferencias, no solo las cifradas: ajustes, patrones,
    // permisos revisados, etc. La app queda como recién instalada.
    await prefs.clear();
    await _seguro.deleteAll();
    _clave = null;
  }
}

/// Implementación en memoria para pruebas.
class AlmacenEnMemoria implements AlmacenSeguro {
  final Map<String, String> datos = {};

  @override
  Future<String?> leer(String nombre) async => datos[nombre];

  @override
  Future<void> escribir(String nombre, String valor) async =>
      datos[nombre] = valor;

  @override
  Future<void> borrarTodo() async => datos.clear();
}
