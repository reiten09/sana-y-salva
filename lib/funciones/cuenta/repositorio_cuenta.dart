import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../servicios/servicios.dart';
import '../../servicios/servidor_cuentas.dart';
import '../../src/rust/api/cuentas.dart';
import 'sesion_guardada.dart';

/// Cuenta de la usuaria: solo usuario y contraseña, sin correo.
///
/// Toda la criptografía (Argon2id, palabras de recuperación, cifrado de la
/// clave de cuenta) ocurre en el núcleo Rust (`rust/src/api/cuentas.rs`).
///
/// El [RegistroCuenta] se guarda cifrado en el teléfono y, si hay un proyecto
/// Supabase configurado ([Servicios.cuentas]), también en la tabla `cuentas`.
/// Con servidor se puede entrar o recuperar la cuenta en un teléfono nuevo.
class RepositorioCuenta extends ChangeNotifier {
  RepositorioCuenta._();
  static final instancia = RepositorioCuenta._();

  /// Una instancia nueva, como si la app se abriera de nuevo (para pruebas).
  @visibleForTesting
  factory RepositorioCuenta.paraPruebas() => RepositorioCuenta._();

  static const _clave = 'cuenta.registro';

  /// Dónde se recuerda la sesión. Las pruebas usan [AlmacenSesionEnMemoria].
  static AlmacenSesion sesion = AlmacenSesionSeguro();

  /// Tras este número de intentos fallidos seguidos se espera [_espera].
  static const _maxIntentos = 5;
  static const _espera = Duration(seconds: 30);

  bool _cargada = false;
  RegistroCuenta? _registro;
  Uint8List? _claveCuenta;
  int _fallos = 0;
  DateTime? _bloqueadaHasta;
  Future<bool>? _sesionServidor;

  ServidorCuentas? get _servidor => Servicios.cuentas;

  bool get cargada => _cargada;
  bool get tieneCuenta => _registro != null;
  bool get sesionIniciada => _claveCuenta != null;
  bool get conServidor => _servidor != null;
  String get usuario => _registro?.usuario ?? '';

  /// Clave de cuenta de la sesión actual (para cifrar respaldos).
  Uint8List? get claveCuenta => _claveCuenta;

  Future<void> cargar() async {
    if (_cargada) return;
    final json = await Servicios.almacen.leer(_clave);
    final fila = json == null ? null : jsonDecode(json);
    if (fila is Map<String, dynamic>) _registro = desdeFila(fila);
    await _restaurarSesion();
    _cargada = true;
    notifyListeners();
  }

  /// Sesión restaurada del servidor: `true` si quedó abierta.
  Future<bool>? sesionServidorRestaurada;

  /// Abre la sesión guardada sin pedir la contraseña.
  Future<void> _restaurarSesion() async {
    final servidor = _servidor;
    servidor?.cambiosSesion.listen(sesion.guardarServidor);
    if (_registro == null) return;
    final clave = await sesion.leerClave();
    if (clave == null || clave.length != 32) return;
    _claveCuenta = clave;
    final json = await sesion.leerServidor();
    // No se espera: sin conexión la app abre igual.
    sesionServidorRestaurada = servidor != null && json != null
        ? servidor.restaurarSesion(json)
        : Future.value(false);
    _sesionServidor = sesionServidorRestaurada;
  }

  /// Cierra la sesión y la olvida: la próxima vez se pide la contraseña.
  Future<void> salir() async {
    await sesion.borrar();
    await _servidor?.cerrarSesionServidor();
    cerrarSesion();
  }

  /// Crea la cuenta y devuelve las 6 palabras para mostrarlas una sola vez.
  /// Lanza una excepción con un mensaje legible si algo falla.
  Future<List<String>> crear({
    required String usuario,
    required String contrasena,
  }) async {
    final nueva = await crearCuenta(usuario: usuario, contrasena: contrasena);
    final servidor = _servidor;
    if (servidor != null) {
      await servidor.crear(aFila(nueva.registro), nueva.claveAcceso);
      await servidor.iniciarSesion(nueva.registro.usuario, nueva.claveAcceso);
    }
    _sesionServidor = Future.value(servidor != null);
    await _guardar(nueva.registro);
    _claveCuenta = nueva.claveCuenta;
    await sesion.guardarClave(nueva.claveCuenta);
    // No se notifica todavía: la pantalla debe mostrar las palabras primero.
    return nueva.palabras;
  }

  /// Avisa que la usuaria ya anotó las palabras y puede entrar a la app.
  void palabrasAnotadas() => notifyListeners();

  /// Inicia sesión. Si la cuenta ya está en este teléfono, [usuario] se
  /// ignora y no hace falta conexión. Si no, se descarga del servidor.
  Future<void> iniciarSesion(String contrasena, {String? usuario}) async {
    _verificarBloqueo();
    final local = _registro;
    final nombre = local?.usuario ?? normalizarUsuario(usuario: usuario ?? '');
    final d = await derivarDesdeContrasena(
      usuario: nombre,
      contrasena: contrasena,
    );

    var registro = local;
    final servidor = _servidor;
    if (registro == null) {
      if (servidor == null) throw StateError('No hay cuenta en este teléfono.');
      try {
        registro = desdeFila(
          await servidor.iniciarSesion(nombre, d.claveAcceso),
        );
      } on ErrorServidor catch (e) {
        if (e.codigo == 401) _registrarFallo();
        rethrow;
      }
    }

    final Uint8List clave;
    try {
      clave = abrirClaveCuenta(
        claveEnvoltura: d.claveEnvoltura,
        usuario: nombre,
        claveEnvuelta: registro.claveEnvueltaContrasena,
      );
    } catch (_) {
      _registrarFallo();
      throw Exception('Contraseña incorrecta.');
    }
    if (local == null) await _guardar(registro);
    _claveCuenta = clave;
    await sesion.guardarClave(clave);
    _fallos = 0;
    notifyListeners();

    // Con la cuenta local, la sesión del servidor es opcional: si no hay
    // conexión, la app igual funciona.
    if (local != null && servidor != null) {
      _sesionServidor = servidor
          .iniciarSesion(nombre, d.claveAcceso)
          .then((_) => true, onError: (_) => false);
    } else {
      _sesionServidor = Future.value(servidor != null);
    }
  }

  /// Recupera la cuenta con las 6 palabras y pone una contraseña nueva.
  /// [usuario] solo se usa si la cuenta no está en este teléfono.
  Future<void> recuperar({
    required List<String> palabras,
    required String nuevaContrasena,
    String? usuario,
  }) async {
    _verificarBloqueo();
    final servidor = _servidor;
    final local = _registro;
    final nombre = local?.usuario ?? normalizarUsuario(usuario: usuario ?? '');
    if (servidor == null) {
      if (local == null) throw StateError('No hay cuenta en este teléfono.');
      await _recuperarLocal(local, palabras, nuevaContrasena);
    } else {
      await _recuperarEnServidor(servidor, nombre, palabras, nuevaContrasena);
    }
    _fallos = 0;
    // Abre la sesión con la contraseña nueva.
    await iniciarSesion(nuevaContrasena, usuario: nombre);
  }

  Future<void> _recuperarLocal(
    RegistroCuenta registro,
    List<String> palabras,
    String nuevaContrasena,
  ) async {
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
  }

  Future<void> _recuperarEnServidor(
    ServidorCuentas servidor,
    String usuario,
    List<String> palabras,
    String nuevaContrasena,
  ) async {
    // Valida la contraseña nueva antes de gastar un intento en el servidor.
    if (nuevaContrasena.length < 8) {
      throw Exception('La contraseña debe tener al menos 8 caracteres.');
    }
    // Las dos derivaciones Argon2id son independientes: corren a la vez.
    final nuevaF = derivarDesdeContrasena(
      usuario: usuario,
      contrasena: nuevaContrasena,
    );
    final Derivada p;
    try {
      p = await derivarDesdePalabras(usuario: usuario, palabras: palabras);
    } catch (_) {
      nuevaF.ignore();
      rethrow;
    }
    // El servidor cuenta los intentos y bloquea tras 5 fallos.
    final String envueltaPalabras;
    try {
      envueltaPalabras = await servidor.verificarPalabras(
        usuario,
        p.claveAcceso,
      );
    } catch (_) {
      nuevaF.ignore();
      rethrow;
    }
    final clave = abrirClaveCuenta(
      claveEnvoltura: p.claveEnvoltura,
      usuario: usuario,
      claveEnvuelta: base64Decode(envueltaPalabras),
    );
    final nueva = await nuevaF;
    final envueltaContrasena = envolverClaveCuenta(
      claveEnvoltura: nueva.claveEnvoltura,
      usuario: usuario,
      claveCuenta: clave,
    );
    await servidor.cambiarPorPalabras(
      usuario: usuario,
      verificador: p.claveAcceso,
      nuevaClaveAcceso: nueva.claveAcceso,
      nuevaClaveEnvueltaContrasena: base64Encode(envueltaContrasena),
    );
    // El registro local quedó viejo: se descarga de nuevo al iniciar sesión.
    _registro = null;
    await Servicios.almacen.escribir(_clave, 'null');
  }

  /// Termina cuando la sesión del servidor está abierta (`true`) o falló
  /// (`false`, por ejemplo sin conexión). La mensajería la necesita.
  Future<bool> esperarSesionServidor() =>
      _sesionServidor ?? Future.value(false);

  void cerrarSesion() {
    _claveCuenta = null;
    _sesionServidor = null;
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
    await Servicios.almacen.escribir(_clave, jsonEncode(aFila(registro)));
  }

  /// Mismo formato que la tabla `cuentas` de Supabase.
  static Map<String, Object> aFila(RegistroCuenta r) => {
    'version': r.version,
    'usuario': r.usuario,
    'clave_envuelta_contrasena': base64Encode(r.claveEnvueltaContrasena),
    'clave_envuelta_palabras': base64Encode(r.claveEnvueltaPalabras),
    'hash_verificador_palabras': base64Encode(r.hashVerificadorPalabras),
  };

  static RegistroCuenta desdeFila(Map<String, dynamic> m) => RegistroCuenta(
    version: m['version'] as int,
    usuario: m['usuario'] as String,
    claveEnvueltaContrasena: base64Decode(
      m['clave_envuelta_contrasena'] as String,
    ),
    claveEnvueltaPalabras: base64Decode(m['clave_envuelta_palabras'] as String),
    hashVerificadorPalabras: base64Decode(
      m['hash_verificador_palabras'] as String,
    ),
  );
}

/// Texto legible de un error del núcleo Rust, del servidor o de Dart.
String mensajeError(Object e) {
  var t = e.toString();
  if (t.startsWith('AnyhowException(') && t.endsWith(')')) {
    t = t.substring('AnyhowException('.length, t.length - 1);
  }
  for (final prefijo in ['Exception: ', 'Bad state: ']) {
    if (t.startsWith(prefijo)) t = t.substring(prefijo.length);
  }
  return t.split('\n').first;
}
