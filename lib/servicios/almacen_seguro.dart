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
}

class AlmacenSeguroCifrado implements AlmacenSeguro {
  static const _nombreClave = 'clave_maestra_v1';
  static const _prefijo = 'cifrado.';

  final _seguro = const FlutterSecureStorage();
  Uint8List? _clave;

  Future<Uint8List> _obtenerClave() async {
    if (_clave != null) return _clave!;
    final guardada = await _seguro.read(key: _nombreClave);
    if (guardada != null) {
      return _clave = base64Decode(guardada);
    }
    final nueva = await generarClave();
    await _seguro.write(key: _nombreClave, value: base64Encode(nueva));
    return _clave = nueva;
  }

  @override
  Future<String?> leer(String nombre) async {
    final prefs = await SharedPreferences.getInstance();
    final guardado = prefs.getString('$_prefijo$nombre');
    if (guardado == null) return null;
    final datos = await descifrar(
      clave: await _obtenerClave(),
      mensaje: base64Decode(guardado),
    );
    return utf8.decode(datos);
  }

  @override
  Future<void> escribir(String nombre, String valor) async {
    final cifrado = await cifrar(
      clave: await _obtenerClave(),
      datos: utf8.encode(valor),
    );
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('$_prefijo$nombre', base64Encode(cifrado));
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
}
