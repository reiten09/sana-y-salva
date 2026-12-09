import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../../servicios/servicio_push.dart';
import '../../servicios/servicios.dart';
import '../../servicios/servidor_cuentas.dart';
import '../../src/rust/api/cuentas.dart';
import 'desbloqueo.dart';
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

  /// Huella o bloqueo de pantalla. Las pruebas usan [DesbloqueoSimulado].
  static Desbloqueo desbloqueo = DesbloqueoDelTelefono();

  /// Tiempo en segundo plano tras el cual se vuelve a pedir la huella.
  static const esperaBloqueo = Duration(seconds: 30);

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
  bool get sesionIniciada => _claveCuenta != null && !_bloqueada;

  // ---------------------------------------------------------------- huella

  bool? _usarBloqueo;
  bool _bloqueada = false;
  bool _autenticando = false;
  DateTime _finAutenticacion = DateTime(2000);
  bool _preguntarBloqueo = false;

  /// La sesión está guardada pero falta la huella o el patrón.
  bool get bloqueada => _claveCuenta != null && _bloqueada;

  /// Si se pide huella o patrón al abrir la app.
  bool get usaBloqueo => _usarBloqueo == true;

  /// Hay que preguntar (una sola vez) si quiere usar huella o patrón.
  bool get debePreguntarBloqueo => _preguntarBloqueo && sesionIniciada;

  Future<bool> bloqueoDisponible() => desbloqueo.disponible();

  /// Pide la huella o el patrón y abre la app.
  Future<bool> desbloquear() async {
    if (!bloqueada || _autenticando) return !bloqueada;
    final ok = await _autenticar('Desbloquea Sana y Salva');
    if (ok) {
      _bloqueada = false;
      notifyListeners();
    }
    return ok;
  }

  /// Activa o desactiva la huella al abrir la app. Para cambiarlo se pide
  /// la huella o el patrón, así nadie más puede desactivarlo.
  Future<bool> cambiarBloqueo(bool activo) async {
    _preguntarBloqueo = false;
    // Activarlo, o desactivarlo si estaba activo, exige identificarse.
    if (activo || usaBloqueo) {
      final ok =
          await desbloqueo.disponible() &&
          await _autenticar(
            activo
                ? 'Confirma para abrir la app con tu huella o patrón'
                : 'Confirma para dejar de pedir la huella o patrón',
          );
      if (!ok) {
        notifyListeners();
        return false;
      }
    }
    _usarBloqueo = activo;
    await sesion.guardarBloqueo(activo);
    notifyListeners();
    return true;
  }

  Future<bool> _autenticar(String motivo) async {
    _autenticando = true;
    try {
      return await desbloqueo.autenticar(motivo);
    } finally {
      _autenticando = false;
      _finAutenticacion = DateTime.now();
    }
  }

  /// La app pasó a segundo plano o volvió. Si estuvo fuera más de
  /// [esperaBloqueo], se vuelve a pedir la huella.
  void alVolverDeSegundoPlano(Duration fuera) {
    if (!usaBloqueo || _autenticando || _claveCuenta == null) return;
    // El diálogo del patrón o PIN también saca la app a segundo plano.
    if (DateTime.now().difference(_finAutenticacion) <
        const Duration(seconds: 3)) {
      return;
    }
    if (fuera >= esperaBloqueo && !_bloqueada) {
      _bloqueada = true;
      notifyListeners();
    }
  }

  /// Tras iniciar sesión con contraseña: preguntar por la huella si nunca
  /// se preguntó.
  Future<void> _alIniciarSesion() async {
    _bloqueada = false;
    _usarBloqueo ??= await sesion.leerBloqueo();
    _preguntarBloqueo = _usarBloqueo == null && await desbloqueo.disponible();
  }

  // ---------------------------------------------------------------- fin huella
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
    _usarBloqueo = await sesion.leerBloqueo();
    _bloqueada = usaBloqueo;
    final json = await sesion.leerServidor();
    // No se espera: sin conexión la app abre igual.
    sesionServidorRestaurada = servidor != null && json != null
        ? servidor.restaurarSesion(json)
        : Future.value(false);
    _sesionServidor = sesionServidorRestaurada;
  }

  /// Cierra la sesión y la olvida: la próxima vez se pide la contraseña.
  Future<void> salir() async {
    // Antes de cerrar la sesión del servidor (después ya no se puede).
    await ServicioPush.instancia.olvidarDispositivo();
    await sesion.borrar();
    await _servidor?.cerrarSesionServidor();
    cerrarSesion();
  }

  /// Elimina la cuenta del servidor y borra todos los datos de la app en
  /// este teléfono (contactos, perfil, evidencia, ajustes).
  ///
  /// Pide la contraseña: un teléfono desbloqueado en manos de otra persona
  /// no basta para borrar la cuenta. Lanza una excepción legible si falla;
  /// en ese caso no se borra nada en el teléfono.
  Future<void> eliminarCuenta(String contrasena) async {
    _verificarBloqueo();
    final registro = _registro;
    if (registro == null) throw StateError('No hay cuenta en este teléfono.');
    final d = await derivarDesdeContrasena(
      usuario: registro.usuario,
      contrasena: contrasena,
    );
    try {
      abrirClaveCuenta(
        claveEnvoltura: d.claveEnvoltura,
        usuario: registro.usuario,
        claveEnvuelta: registro.claveEnvueltaContrasena,
      );
    } catch (_) {
      _registrarFallo();
      throw Exception('Contraseña incorrecta.');
    }
    _fallos = 0;

    final servidor = _servidor;
    if (servidor != null) {
      // Sesión nueva: así el servidor también comprueba la contraseña.
      await servidor.iniciarSesion(registro.usuario, d.claveAcceso);
      // El token de push se borra en cascada con la cuenta; además se
      // invalida en este teléfono.
      await ServicioPush.instancia.olvidarDispositivo();
      await servidor.eliminarCuenta();
      await servidor.cerrarSesionServidor();
    }

    await sesion.borrar();
    await Servicios.almacen.borrarTodo();
    try {
      final base = await getApplicationDocumentsDirectory();
      final evidencia = Directory('${base.path}/evidencia');
      if (await evidencia.exists()) await evidencia.delete(recursive: true);
    } catch (_) {
      // Sin acceso a la carpeta (p. ej. en pruebas): no hay nada que borrar.
    }
    _registro = null;
    _usarBloqueo = null;
    _preguntarBloqueo = false;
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
    await _alIniciarSesion();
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
    await _alIniciarSesion();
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
    _bloqueada = false;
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
