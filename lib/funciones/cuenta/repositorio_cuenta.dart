import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../servicios/servicios.dart';
import '../../src/rust/api/cuentas.dart';

/// Cuenta de la usuaria: solo usuario y contraseña, sin correo.
///
/// Toda la criptografía (Argon2id, palabras de recuperación, cifrado de la
/// clave de cuenta) ocurre en el núcleo Rust (`rust/src/api/cuentas.rs`).
/// Aquí solo se guarda el [RegistroCuenta], que va cifrado en el teléfono.
///
/// El registro tiene la misma forma que la tabla `cuentas` de Supabase
/// (`supabase/migrations/`), así que conectar el servidor solo cambia dónde
/// se guarda, no la criptografía.
class RepositorioCuenta extends ChangeNotifier {
  RepositorioCuenta._();
  static final instancia = RepositorioCuenta._();

  static const _clave = 'cuenta.registro';

  /// Tras este número de intentos fallidos seguidos se espera [_espera].
  static const _maxIntentos = 5;
  static const _espera = Duration(seconds: 30);

  bool _cargada = false;
  RegistroCuenta? _registro;
  Uint8List? _claveCuenta;
  int _fallos = 0;
  DateTime? _bloqueadaHasta;

  bool get cargada => _cargada;
  bool get tieneCuenta => _registro != null;
  bool get sesionIniciada => _claveCuenta != null;
  String get usuario => _registro?.usuario ?? '';

  /// Clave de cuenta de la sesión actual (para cifrar respaldos).
  Uint8List? get claveCuenta => _claveCuenta;

  Future<void> cargar() async {
    if (_cargada) return;
    final json = await Servicios.almacen.leer(_clave);
    if (json != null) _registro = _desdeJson(jsonDecode(json));
    _cargada = true;
    notifyListeners();
  }

  /// Crea la cuenta y devuelve las 6 palabras para mostrarlas una sola vez.
  /// Lanza una excepción con un mensaje legible si los datos no son válidos.
  Future<List<String>> crear({
    required String usuario,
    required String contrasena,
  }) async {
    final nueva = await crearCuenta(usuario: usuario, contrasena: contrasena);
    await _guardar(nueva.registro);
    _claveCuenta = nueva.claveCuenta;
    // No se notifica todavía: la pantalla debe mostrar las palabras primero.
    return nueva.palabras;
  }

  /// Avisa que la usuaria ya anotó las palabras y puede entrar a la app.
  void palabrasAnotadas() => notifyListeners();

  Future<void> iniciarSesion(String contrasena) async {
    final registro = _registro;
    if (registro == null) throw StateError('No hay cuenta en este teléfono.');
    _verificarBloqueo();
    try {
      final d = await derivarDesdeContrasena(
        usuario: registro.usuario,
        contrasena: contrasena,
      );
      _claveCuenta = abrirClaveCuenta(
        claveEnvoltura: d.claveEnvoltura,
        usuario: registro.usuario,
        claveEnvuelta: registro.claveEnvueltaContrasena,
      );
      _fallos = 0;
      notifyListeners();
    } catch (_) {
      _registrarFallo();
      throw Exception('Contraseña incorrecta.');
    }
  }

  /// Recupera la cuenta con las 6 palabras y pone una contraseña nueva.
  Future<void> recuperar({
    required List<String> palabras,
    required String nuevaContrasena,
  }) async {
    final registro = _registro;
    if (registro == null) throw StateError('No hay cuenta en este teléfono.');
    _verificarBloqueo();
    final (RegistroCuenta, String) resultado;
    try {
      resultado = await recuperarCuenta(
        registro: registro,
        palabras: palabras,
        nuevaContrasena: nuevaContrasena,
      );
    } catch (e) {
      // Errores de formato (palabra inexistente, contraseña corta) no
      // cuentan como intento fallido.
      if (e.toString().contains('incorrectos')) _registrarFallo();
      rethrow;
    }
    await _guardar(resultado.$1);
    _fallos = 0;
    // Abre la sesión con la contraseña nueva.
    await iniciarSesion(nuevaContrasena);
  }

  void cerrarSesion() {
    _claveCuenta = null;
    notifyListeners();
  }

  void _verificarBloqueo() {
    final hasta = _bloqueadaHasta;
    if (hasta != null && DateTime.now().isBefore(hasta)) {
      final s = hasta.difference(DateTime.now()).inSeconds + 1;
      throw Exception('Demasiados intentos. Espera $s segundos.');
    }
  }

  void _registrarFallo() {
    _fallos++;
    if (_fallos >= _maxIntentos) {
      _fallos = 0;
      _bloqueadaHasta = DateTime.now().add(_espera);
    }
  }

  Future<void> _guardar(RegistroCuenta registro) async {
    _registro = registro;
    await Servicios.almacen.escribir(_clave, jsonEncode(_aJson(registro)));
  }

  static Map<String, Object> _aJson(RegistroCuenta r) => {
    'version': r.version,
    'usuario': r.usuario,
    'claveEnvueltaContrasena': base64Encode(r.claveEnvueltaContrasena),
    'claveEnvueltaPalabras': base64Encode(r.claveEnvueltaPalabras),
    'hashVerificadorPalabras': base64Encode(r.hashVerificadorPalabras),
  };

  static RegistroCuenta _desdeJson(dynamic m) => RegistroCuenta(
    version: m['version'] as int,
    usuario: m['usuario'] as String,
    claveEnvueltaContrasena: base64Decode(
      m['claveEnvueltaContrasena'] as String,
    ),
    claveEnvueltaPalabras: base64Decode(m['claveEnvueltaPalabras'] as String),
    hashVerificadorPalabras: base64Decode(
      m['hashVerificadorPalabras'] as String,
    ),
  );
}

/// Texto legible de un error del núcleo Rust o de Dart.
String mensajeError(Object e) {
  var t = e.toString();
  for (final prefijo in ['AnyhowException(', 'Exception: ']) {
    if (t.startsWith(prefijo)) t = t.substring(prefijo.length);
  }
  if (t.endsWith(')') && e.toString().startsWith('AnyhowException(')) {
    t = t.substring(0, t.length - 1);
  }
  return t.split('\n').first;
}
