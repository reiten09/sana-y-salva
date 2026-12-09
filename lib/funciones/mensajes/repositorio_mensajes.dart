import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../servicios/servicios.dart';
import '../../servicios/servidor_cuentas.dart';
import '../../src/rust/api/mensajeria.dart';
import '../cuenta/repositorio_cuenta.dart';
import 'contenido.dart';
import 'modelos.dart';

/// Mensajería cifrada de extremo a extremo.
///
/// - El cifrado vive en el núcleo Rust (`rust/src/api/mensajeria.rs`).
/// - Supabase guarda solo texto cifrado; las tablas tienen RLS y los cambios
///   de contactos e integrantes pasan por funciones que validan permisos
///   (`supabase/migrations/20261209010000_mensajeria.sql`).
/// - Los mensajes nuevos llegan en tiempo real (Supabase Realtime).
class RepositorioMensajes extends ChangeNotifier {
  RepositorioMensajes._();
  static final instancia = RepositorioMensajes._();

  static const _claveHuellas = 'mensajes.huellas';
  static const _claveVerificadas = 'mensajes.verificadas';
  static const _claveSosPendientes = 'mensajes.sos_pendientes';
  static const _claveSosExcluidas = 'mensajes.sos_excluidas';

  SupabaseClient? _cliente;
  String? _yo;
  Uint8List? _clavePrivada;
  Uint8List? _clavePublica;
  RealtimeChannel? _canal;
  Future<void>? _iniciando;
  bool _escuchandoCuenta = false;

  /// Error que impide usar la mensajería (sin servidor, sin conexión…).
  String? error;
  bool get lista => _clavePrivada != null;
  String get yo => _yo ?? '';

  final perfiles = <String, Perfil>{};
  List<String> contactos = [];
  List<String> bloqueadas = [];
  List<Solicitud> solicitudes = [];
  List<Conversacion> conversaciones = [];
  final _mensajes = <String, List<Mensaje>>{};

  /// conversación → mensaje → usuaria → (id de la reacción, emoji).
  final _reacciones = <String, Map<int, Map<String, (int, String)>>>{};
  int _locales = 0;
  final _claves = <String, Uint8List>{}; // "conversación/época" → clave

  /// Huella de la clave pública de cada contacto la primera vez que se vio.
  Map<String, String> _huellas = {};
  Set<String> _verificadas = {};

  /// Contactos cuya clave cambió desde la primera vez (posible ataque).
  final clavesCambiadas = <String>{};

  List<Mensaje> mensajesDe(String conversacion) =>
      _mensajes[conversacion] ?? const [];

  String nombreDe(String id) => perfiles[id]?.usuario ?? '…';

  /// Reacciones a un mensaje: emoji → quiénes (en orden de llegada).
  Map<String, List<String>> reaccionesDe(String conversacion, int mensaje) {
    final r = _reacciones[conversacion]?[mensaje];
    if (r == null) return const {};
    final porEmoji = <String, List<String>>{};
    final orden = r.entries.toList()
      ..sort((a, b) => a.value.$1.compareTo(b.value.$1));
    for (final e in orden) {
      if (e.value.$2.isEmpty) continue;
      (porEmoji[e.value.$2] ??= []).add(e.key);
    }
    return porEmoji;
  }

  String? miReaccion(String conversacion, int mensaje) {
    final e = _reacciones[conversacion]?[mensaje]?[_yo]?.$2;
    return (e == null || e.isEmpty) ? null : e;
  }

  /// Estado de un mensaje mío: enviando, enviado, leído por alguna o por
  /// todas las demás.
  Lectura lecturaDe(Conversacion c, Mensaje m) {
    if (m.estado == EstadoEnvio.enviando) return Lectura.enviando;
    if (m.estado == EstadoEnvio.fallido) return Lectura.fallido;
    final otras = c.ids.where((i) => i != _yo).toList();
    if (otras.isEmpty) return Lectura.enviado;
    final leyeron = otras.where((o) => (c.lecturas[o] ?? 0) >= m.id).length;
    if (leyeron == otras.length) return Lectura.leido;
    return leyeron > 0 ? Lectura.leidoPorAlguna : Lectura.enviado;
  }

  /// `true` si hay mensajes de otras que no he leído.
  bool tieneNoLeidos(Conversacion c) {
    final ultimo = c.ultimo;
    return ultimo != null &&
        ultimo.de != _yo &&
        ultimo.id > (c.lecturas[_yo] ?? 0);
  }

  /// Texto corto para la lista de chats.
  String vistaPrevia(Conversacion c) {
    final m = c.ultimo;
    if (m == null) {
      return c.esGrupo
          ? '${c.integrantes.length} personas'
          : 'Chat cifrado de extremo a extremo';
    }
    final texto = (m.texto ?? m.error ?? '').replaceAll('\n', ' ');
    if (m.de == _yo) return 'Tú: $texto';
    return c.esGrupo ? '${nombreDe(m.de)}: $texto' : texto;
  }

  bool estaVerificada(String id) => _verificadas.contains(id);

  String tituloDe(Conversacion c) {
    if (c.esGrupo) return c.nombre ?? 'Grupo';
    final otra = c.ids.firstWhere((i) => i != _yo, orElse: () => '');
    return nombreDe(otra);
  }

  /// Datos de ejemplo sin servidor, solo para las capturas de diseño.
  bool _demo = false;

  @visibleForTesting
  void cargarDemo({
    required String yo,
    required List<Perfil> perfiles,
    required List<Conversacion> conversaciones,
    required Map<String, List<Mensaje>> mensajes,
    Map<String, Map<int, Map<String, String>>> reacciones = const {},
  }) {
    _demo = true;
    _yo = yo;
    _clavePrivada = Uint8List(32);
    _iniciando = Future.value();
    for (final p in perfiles) {
      this.perfiles[p.id] = p;
    }
    contactos = [
      for (final p in perfiles)
        if (p.id != yo) p.id,
    ];
    this.conversaciones = conversaciones;
    _mensajes
      ..clear()
      ..addAll(mensajes);
    var n = 0;
    _reacciones.clear();
    reacciones.forEach((conv, porMensaje) {
      porMensaje.forEach((m, porUsuaria) {
        porUsuaria.forEach((u, e) {
          ((_reacciones[conv] ??= {})[m] ??= {})[u] = (n++, e);
        });
      });
    });
    notifyListeners();
  }

  // ------------------------------------------------------------ inicio

  /// Abre (o crea la primera vez) la identidad y se suscribe a los cambios.
  /// Se puede llamar varias veces.
  Future<void> iniciar() => _iniciando ??= _iniciar().whenComplete(() {
    if (!lista) _iniciando = null;
  });

  Future<void> _iniciar() async {
    error = null;
    final cuenta = RepositorioCuenta.instancia;
    final servidor = Servicios.cuentas;
    final claveCuenta = cuenta.claveCuenta;
    if (servidor is! ServidorSupabase || claveCuenta == null) {
      error = 'La mensajería necesita una cuenta conectada al servidor.';
      notifyListeners();
      return;
    }
    if (!await cuenta.esperarSesionServidor()) {
      error = 'Sin conexión con el servidor. Inténtalo de nuevo.';
      notifyListeners();
      return;
    }
    final cliente = servidor.cliente;
    final yo = cliente.auth.currentUser?.id;
    if (yo == null) {
      error = 'Vuelve a iniciar sesión.';
      notifyListeners();
      return;
    }
    try {
      // Un solo viaje al servidor trae la identidad y todo lo demás.
      final estado = await _pedirEstado(cliente);
      final fila = estado['identidad'] as Map<String, dynamic>?;
      final Identidad id;
      if (fila == null) {
        id = generarIdentidad(
          claveCuenta: claveCuenta,
          usuario: cuenta.usuario,
        );
        await cliente.from('identidades').insert({
          'id': yo,
          'clave_publica': base64Encode(id.clavePublica),
          'clave_privada_envuelta': base64Encode(id.clavePrivadaEnvuelta),
        });
      } else {
        id = abrirIdentidad(
          claveCuenta: claveCuenta,
          usuario: cuenta.usuario,
          clavePrivadaEnvuelta: base64Decode(
            fila['clave_privada_envuelta'] as String,
          ),
        );
        if (base64Encode(id.clavePublica) != fila['clave_publica']) {
          throw Exception('La clave pública del servidor no coincide.');
        }
      }
      if (!_escuchandoCuenta) {
        _escuchandoCuenta = true;
        cuenta.addListener(() {
          if (!cuenta.sesionIniciada && _cliente != null) detener();
        });
        // Al volver a la app se pone al día (el teléfono pudo cortar la
        // conexión en tiempo real mientras estaba en segundo plano).
        AppLifecycleListener(
          onResume: () {
            _vaciarSos().ignore();
            if (_cliente == null) return;
            _asegurarCanal();
            recargar().ignore();
          },
        );
      }
      _cliente = cliente;
      _yo = yo;
      _clavePrivada = id.clavePrivada;
      _clavePublica = id.clavePublica;
      await _cargarPreferencias();
      _aplicar(estado);
      _suscribir();
      _vaciarSos().ignore();
    } catch (e) {
      error = mensajeErrorMensajes(e);
      notifyListeners();
    }
  }

  /// Cierra el canal y olvida las claves (al cerrar sesión).
  Future<void> detener() async {
    _reintentoSos?.cancel();
    _reintentoSos = null;
    _cuentaSos = null;
    _colaSos = [];
    _reintento?.cancel();
    _respaldo?.cancel();
    final canal = _canal;
    _canal = null;
    if (canal != null) await _cliente?.removeChannel(canal);
    _cliente = null;
    _yo = null;
    _clavePrivada = null;
    _clavePublica = null;
    _iniciando = null;
    perfiles.clear();
    _mensajes.clear();
    _reacciones.clear();
    _leer?.cancel();
    _claves.clear();
    contactos = [];
    bloqueadas = [];
    solicitudes = [];
    conversaciones = [];
    notifyListeners();
  }

  SupabaseClient get _c {
    final c = _cliente;
    if (c == null) throw StateError('La mensajería no está lista.');
    return c;
  }

  // ------------------------------------------------------------ tiempo real

  Timer? _recarga;
  Timer? _reintento;
  Timer? _respaldo;
  int _fallosCanal = 0;

  /// `true` mientras el canal en tiempo real está conectado.
  bool enVivo = false;

  void _suscribir() {
    final yo = _yo;
    if (yo == null) return;
    // Realtime aplica RLS: solo llegan las filas que la usuaria puede leer.
    final canal = _c
        .channel('mensajeria-$yo-${DateTime.now().millisecondsSinceEpoch}')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'mensajes',
          callback: (p) => _mensajeNuevo(p.newRecord).ignore(),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.delete,
          schema: 'public',
          table: 'mensajes',
          callback: (p) {
            final id = p.oldRecord['id'];
            for (final lista in _mensajes.values) {
              lista.removeWhere((m) => m.id == id);
            }
            notifyListeners();
          },
        )
        // Alguien leyó: se actualiza el visto sin recargar todo.
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'lecturas',
          callback: (p) {
            final f = p.newRecord;
            final c = conversacion(f['conversacion'] as String? ?? '');
            final hasta = f['hasta'];
            if (c == null || hasta is! int) return;
            final u = f['usuaria'] as String;
            if (hasta > (c.lecturas[u] ?? 0)) {
              c.lecturas[u] = hasta;
              notifyListeners();
            }
          },
        )
        // Cambios de contactos, solicitudes, bloqueos o grupos: el servidor
        // toca la fila de avisos de cada afectada (ver la migración
        // 20261209020000_avisos_tiempo_real.sql).
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'avisos',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'usuaria',
            value: yo,
          ),
          callback: (_) => _recargarPronto(),
        );
    _canal = canal;
    canal.subscribe((estado, [_]) {
      if (_canal != canal) return;
      switch (estado) {
        case RealtimeSubscribeStatus.subscribed:
          final reconexion = _fallosCanal > 0;
          _fallosCanal = 0;
          enVivo = true;
          _respaldo?.cancel();
          // Lo que pasó mientras no había canal se trae una vez.
          if (reconexion) _recargarPronto();
          _vaciarSos().ignore();
          notifyListeners();
        case RealtimeSubscribeStatus.channelError ||
            RealtimeSubscribeStatus.timedOut ||
            RealtimeSubscribeStatus.closed:
          enVivo = false;
          _programarReintento();
          notifyListeners();
      }
    });
  }

  /// Vuelve a conectar con espera creciente (2, 4, 8… hasta 60 s) y,
  /// mientras tanto, consulta el servidor cada 15 s para no perder nada.
  void _programarReintento() {
    if (_cliente == null || (_reintento?.isActive ?? false)) return;
    _fallosCanal++;
    final espera = Duration(seconds: min(60, 1 << min(_fallosCanal, 6)));
    _reintento = Timer(espera, _asegurarCanal);
    _respaldo ??= Timer.periodic(const Duration(seconds: 15), (_) {
      if (enVivo) {
        _respaldo?.cancel();
        _respaldo = null;
      } else {
        recargar().ignore();
      }
    });
  }

  Future<void> _asegurarCanal() async {
    if (_cliente == null || enVivo) return;
    final viejo = _canal;
    _canal = null;
    if (viejo != null) await _cliente?.removeChannel(viejo);
    _suscribir();
  }

  void _recargarPronto() {
    _recarga?.cancel();
    _recarga = Timer(const Duration(milliseconds: 150), () {
      recargar().ignore();
    });
  }

  Future<void> _mensajeNuevo(Map<String, dynamic> fila) async {
    final convId = fila['conversacion'] as String;
    final conv = conversacion(convId);
    if (conv == null) {
      // Conversación nueva para mí: se trae todo.
      await recargar();
      return;
    }
    // Sube la conversación al principio de la lista.
    conversaciones = [conv, ...conversaciones.where((c) => c.id != convId)];
    final lista = _mensajes[convId];
    if (lista != null && lista.any((m) => m.id == fila['id'])) return;
    if (!_claves.containsKey('$convId/${fila['epoca']}')) await recargar();
    final m = _procesar(fila);
    final id = fila['id'] as int;
    if (id > conv.ultimoId) conv.ultimoId = id;
    if (m != null) {
      if (id >= (conv.ultimo?.id ?? 0)) conv.ultimo = m;
      if (lista != null) {
        lista.add(m);
        lista.sort(_orden);
      }
    }
    notifyListeners();
  }

  /// Los míos que aún se envían (id negativo) van al final.
  static int _orden(Mensaje a, Mensaje b) {
    if ((a.id < 0) != (b.id < 0)) return a.id < 0 ? 1 : -1;
    return a.id < 0 ? b.id.compareTo(a.id) : a.id.compareTo(b.id);
  }

  // ------------------------------------------------------------ carga

  static Future<Map<String, dynamic>> _pedirEstado(SupabaseClient c) async =>
      (await c.rpc('estado_mensajeria') as Map).cast<String, dynamic>();

  Future<void>? _recargando;
  bool _otraRecarga = false;

  /// Vuelve a leer contactos, solicitudes, bloqueos y conversaciones (una
  /// sola llamada al servidor). Si ya hay una en curso, hace otra al final
  /// en vez de dos a la vez.
  Future<void> recargar() {
    if (_cliente == null) return Future.value();
    if (_recargando != null) {
      _otraRecarga = true;
      return _recargando!;
    }
    return _recargando = () async {
      try {
        do {
          _otraRecarga = false;
          _aplicar(await _pedirEstado(_c));
        } while (_otraRecarga && _cliente != null);
      } finally {
        _recargando = null;
      }
    }();
  }

  void _aplicar(Map<String, dynamic> e) {
    contactos = (e['contactos'] as List).cast<String>();
    bloqueadas = (e['bloqueos'] as List).cast<String>();
    solicitudes = [
      for (final f in e['solicitudes'] as List)
        Solicitud(
          de: f['de'] as String,
          para: f['para'] as String,
          recibida: f['para'] == _yo,
          creada: DateTime.parse(f['creada_en'] as String),
        ),
    ];
    final convs = [
      for (final f in e['conversaciones'] as List)
        Conversacion(
          id: f['id'] as String,
          tipo: f['tipo'] == 'grupo'
              ? TipoConversacion.grupo
              : TipoConversacion.directa,
          epoca: f['epoca'] as int,
          requiereRotacion: f['requiere_rotacion'] as bool,
          actualizada: DateTime.parse(f['actualizada_en'] as String),
          nombreCifrado: f['nombre_cifrado'] == null
              ? null
              : base64Decode(f['nombre_cifrado'] as String),
          integrantes: [
            for (final m in (f['miembros'] as List?) ?? const [])
              Integrante(
                usuaria: m['usuaria'] as String,
                admin: m['rol'] == 'admin',
                desdeEpoca: m['desde_epoca'] as int,
              ),
          ],
        ),
    ]..sort((a, b) => b.actualizada.compareTo(a.actualizada));

    for (final f in e['claves'] as List) {
      final k = '${f['conversacion']}/${f['epoca']}';
      if (_claves.containsKey(k)) continue;
      try {
        _claves[k] = abrirClaveConversacion(
          clavePrivada: _clavePrivada!,
          claveEnvuelta: base64Decode(f['clave_envuelta'] as String),
          conversacion: f['conversacion'] as String,
          epoca: f['epoca'] as int,
          destinataria: _yo!,
        );
      } catch (_) {
        // Sobre dañado o falso: los mensajes de esa época no se podrán leer.
      }
    }
    final porId = {for (final f in e['conversaciones'] as List) f['id']: f};
    for (final c in convs) {
      if (c.esGrupo) c.nombre = _descifrarNombre(c);
      final f = porId[c.id] as Map;
      for (final l in (f['lecturas'] as List?) ?? const []) {
        c.lecturas[l['usuaria'] as String] = l['hasta'] as int;
      }
      // Lo leído en este teléfono que aún no llega al servidor.
      final mio = conversacion(c.id)?.lecturas[_yo] ?? 0;
      if (mio > (c.lecturas[_yo] ?? 0)) c.lecturas[_yo!] = mio;
      for (final u in (f['ultimos'] as List?) ?? const []) {
        final fila = (u as Map).cast<String, dynamic>();
        final id = fila['id'] as int;
        if (id > c.ultimoId) c.ultimoId = id;
        final m = _procesar(fila, aplicarReacciones: false);
        if (m != null && id >= (c.ultimo?.id ?? 0)) c.ultimo = m;
      }
    }
    conversaciones = convs;
    for (final f in e['perfiles'] as List) {
      final p = _aPerfil(f as Map<String, dynamic>);
      perfiles[p.id] = p;
      _revisarHuella(p);
    }
    notifyListeners();
  }

  String? _descifrarNombre(Conversacion c) {
    final clave = _claves['${c.id}/${c.epoca}'];
    final cifrado = c.nombreCifrado;
    if (clave == null || cifrado == null) return null;
    try {
      return descifrarNombreGrupo(
        claveConversacion: clave,
        cifrado: cifrado,
        conversacion: c.id,
        epoca: c.epoca,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _cargarPerfiles(Set<String> ids) async {
    ids.removeAll(
      perfiles.keys.where((k) => perfiles[k]!.clavePublica != null),
    );
    if (ids.isEmpty) return;
    final filas = await _c.rpc('perfiles', params: {'p_ids': ids.toList()});
    for (final f in filas as List) {
      final p = _aPerfil(f as Map<String, dynamic>);
      perfiles[p.id] = p;
      _revisarHuella(p);
    }
  }

  static Perfil _aPerfil(Map<String, dynamic> f) => Perfil(
    id: f['id'] as String,
    usuario: f['usuario'] as String,
    clavePublica: f['clave_publica'] == null
        ? null
        : base64Decode(f['clave_publica'] as String),
  );

  /// Guarda la huella de la clave la primera vez y avisa si luego cambia.
  void _revisarHuella(Perfil p) {
    final clave = p.clavePublica;
    if (clave == null || p.id == _yo) return;
    final huella = huellaClave(clavePublica: clave);
    final anterior = _huellas[p.id];
    if (anterior == null) {
      _huellas[p.id] = huella;
      _guardarPreferencias();
    } else if (anterior != huella) {
      clavesCambiadas.add(p.id);
    }
  }

  Future<void> _cargarPreferencias() async {
    final h = await Servicios.almacen.leer('$_claveHuellas.$_yo');
    final v = await Servicios.almacen.leer('$_claveVerificadas.$_yo');
    _huellas = h == null ? {} : (jsonDecode(h) as Map).cast<String, String>();
    _verificadas = v == null
        ? {}
        : (jsonDecode(v) as List).cast<String>().toSet();
    final x = await Servicios.almacen.leer('$_claveSosExcluidas.$_yo');
    sosExcluidas = x == null
        ? {}
        : (jsonDecode(x) as List).cast<String>().toSet();
  }

  Future<void> _guardarPreferencias() async {
    await Servicios.almacen.escribir(
      '$_claveHuellas.$_yo',
      jsonEncode(_huellas),
    );
    await Servicios.almacen.escribir(
      '$_claveVerificadas.$_yo',
      jsonEncode(_verificadas.toList()),
    );
  }

  // ------------------------------------------------------------ SOS

  /// Contactos de la app que NO reciben mis alertas SOS (por defecto
  /// todas las reciben). Se guarda solo en este teléfono.
  Set<String> sosExcluidas = {};

  bool recibeSos(String contacto) => !sosExcluidas.contains(contacto);

  Future<void> cambiarRecibeSos(String contacto, bool recibe) async {
    recibe ? sosExcluidas.remove(contacto) : sosExcluidas.add(contacto);
    notifyListeners();
    await Servicios.almacen.escribir(
      '$_claveSosExcluidas.$_yo',
      jsonEncode(sosExcluidas.toList()),
    );
  }

  /// Cuántos contactos de la app recibirían ahora una alerta SOS.
  int get contactosSos =>
      contactos.where((c) => recibeSos(c) && !bloqueadas.contains(c)).length;

  Timer? _reintentoSos;
  Future<void>? _vaciando;

  /// Alertas pendientes, en memoria y guardadas en el teléfono (por si la
  /// app se cierra sin conexión).
  List<Map<String, dynamic>> _colaSos = [];
  String? _cuentaSos;

  Future<List<Map<String, dynamic>>> _cola(String cuenta) async {
    if (_cuentaSos != cuenta) {
      _cuentaSos = cuenta;
      final t = await Servicios.almacen.leer('$_claveSosPendientes.$cuenta');
      try {
        _colaSos = t == null
            ? []
            : (jsonDecode(t) as List).cast<Map<String, dynamic>>();
      } catch (_) {
        _colaSos = [];
      }
    }
    return _colaSos;
  }

  Future<void> _guardarCola(String cuenta) => Servicios.almacen.escribir(
    '$_claveSosPendientes.$cuenta',
    jsonEncode(_colaSos),
  );

  /// Envía la alerta SOS, cifrada, a cada contacto aceptado por su chat
  /// directo. Nunca lanza: lo que no se pueda enviar queda guardado en el
  /// teléfono y se reintenta (al conectar, al volver a la app y cada 20 s)
  /// durante 24 horas.
  Future<ResultadoSosApp> enviarAlertaSos({
    required String texto,
    String? enlace,
  }) async {
    try {
      final cuenta = RepositorioCuenta.instancia.usuario;
      if (cuenta.isEmpty) return const ResultadoSosApp(0, 0);
      final alerta = <String, dynamic>{
        'creada': DateTime.now().toUtc().toIso8601String(),
        'contenido': AlertaSos(texto, enlace).escribir(),
        // null = aún no se sabe a quién (sin conexión): se decide al
        // conectar, con los contactos de ese momento.
        'para': lista ? _destinatariosSos() : null,
        'listos': <String>[],
      };
      (await _cola(cuenta)).add(alerta);
      await _guardarCola(cuenta);
      try {
        await iniciar().timeout(const Duration(seconds: 20));
      } catch (_) {}
      // Si ya había una pasada en curso, espera y hace otra con esta alerta.
      await _vaciando;
      await _vaciarSos();
      final para = (alerta['para'] as List?)?.length;
      final listos = (alerta['listos'] as List).length;
      return ResultadoSosApp(listos, para == null ? -1 : para - listos);
    } catch (_) {
      return const ResultadoSosApp(0, -1);
    }
  }

  List<String> _destinatariosSos() => [
    for (final c in contactos)
      if (recibeSos(c) && !bloqueadas.contains(c)) c,
  ];

  /// Intenta enviar las alertas pendientes. Una sola pasada a la vez.
  Future<void> _vaciarSos() =>
      _vaciando ??= _vaciarSosUnaVez().catchError((_) {}).whenComplete(() {
        _vaciando = null;
      });

  Future<void> _vaciarSosUnaVez() async {
    final cuenta = RepositorioCuenta.instancia.usuario;
    if (cuenta.isEmpty || _demo) return;
    final cola = await _cola(cuenta);
    final limite = DateTime.now().toUtc().subtract(const Duration(hours: 24));
    cola.removeWhere(
      (a) => !DateTime.parse(a['creada'] as String).isAfter(limite),
    );
    if (cola.isEmpty) {
      _reintentoSos?.cancel();
      _reintentoSos = null;
      await _guardarCola(cuenta);
      return;
    }
    // Reintento periódico mientras quede algo (aunque la mensajería no
    // haya podido iniciar por falta de conexión).
    _reintentoSos ??= Timer.periodic(const Duration(seconds: 20), (_) {
      if (!lista) iniciar().ignore();
      _vaciarSos().ignore();
    });
    if (!lista) return;
    for (final a in [...cola]) {
      final para = ((a['para'] as List?) ?? _destinatariosSos()).cast<String>();
      a['para'] = para;
      final listos = (a['listos'] as List).cast<String>().toSet();
      // A todas a la vez: una conexión lenta con una no frena a las demás.
      final enviadas = await Future.wait([
        for (final c in para.where((c) => !listos.contains(c)))
          _enviarSosA(c, a['contenido'] as String)
              .timeout(const Duration(seconds: 15))
              .then((_) => c, onError: (Object _) => ''),
      ]);
      a['listos'] = [...listos, ...enviadas.where((c) => c.isNotEmpty)];
      if ((a['listos'] as List).length >= para.length) cola.remove(a);
    }
    await _guardarCola(cuenta);
    if (cola.isEmpty) {
      _reintentoSos?.cancel();
      _reintentoSos = null;
    }
    notifyListeners();
  }

  Future<void> _enviarSosA(String contacto, String contenido) async {
    final conv = await chatCon(contacto);
    final fila = await _enviarCifrado(conv, contenido, aviso: 'sos');
    await _mensajeNuevo(fila);
  }

  /// Mensajes de una conversación (los más recientes, del más viejo al
  /// más nuevo). Incluye las reacciones, que viajan como mensajes.
  Future<void> cargarMensajes(String conversacion, {int limite = 300}) async {
    if (_demo) return;
    final filas =
        (await _c
                .from('mensajes')
                .select()
                .eq('conversacion', conversacion)
                .order('id', ascending: false)
                .limit(limite))
            .cast<Map<String, dynamic>>();
    // Si falta la clave de alguna época, se pide una sola vez.
    if (filas.any((f) => !_claves.containsKey('$conversacion/${f['epoca']}'))) {
      await recargar();
    }
    _reacciones.remove(conversacion);
    final pendientes = (_mensajes[conversacion] ?? const <Mensaje>[]).where(
      (m) => m.id < 0,
    );
    _mensajes[conversacion] = [
      for (final f in filas.reversed) ?_procesar(f),
      ...pendientes,
    ];
    notifyListeners();
  }

  /// Descifra una fila. Las reacciones se aplican y devuelven `null`.
  Mensaje? _procesar(Map<String, dynamic> f, {bool aplicarReacciones = true}) {
    final conv = f['conversacion'] as String;
    final epoca = f['epoca'] as int;
    final de = f['de'] as String;
    final id = f['id'] as int;
    final clave = _claves['$conv/$epoca'];
    Mensaje fallo(String error) => Mensaje(
      id: id,
      conversacion: conv,
      de: de,
      creado: DateTime.parse(f['creado_en'] as String).toLocal(),
      error: error,
    );
    if (clave == null) return fallo('No se pudo descifrar este mensaje');
    final String claro;
    try {
      claro = descifrarMensaje(
        claveConversacion: clave,
        cifrado: base64Decode(f['cifrado'] as String),
        conversacion: conv,
        epoca: epoca,
        remitente: de,
      );
    } catch (_) {
      return fallo('No se pudo descifrar este mensaje');
    }
    switch (Contenido.leer(claro)) {
      case Reaccion(:final mensaje, :final emoji):
        if (aplicarReacciones && !bloqueadas.contains(de)) {
          final porUsuaria = (_reacciones[conv] ??= {})[mensaje] ??= {};
          final previa = porUsuaria[de];
          if (previa == null || previa.$1 <= id) porUsuaria[de] = (id, emoji);
        }
        return null;
      case Desconocido():
        return null;
      case AlertaSos(:final texto, :final enlace):
        if (bloqueadas.contains(de)) {
          return fallo('Mensaje de una usuaria bloqueada');
        }
        return Mensaje(
          id: id,
          conversacion: conv,
          de: de,
          creado: DateTime.parse(f['creado_en'] as String).toLocal(),
          texto: texto,
          sos: true,
          enlace: enlace,
        );
      case Texto(:final texto):
        if (bloqueadas.contains(de)) {
          return fallo('Mensaje de una usuaria bloqueada');
        }
        return Mensaje(
          id: id,
          conversacion: conv,
          de: de,
          creado: DateTime.parse(f['creado_en'] as String).toLocal(),
          texto: texto,
        );
    }
  }

  // ------------------------------------------------------------ leído

  Timer? _leer;

  /// Marca como leído todo lo que hay en la conversación (lo llama la
  /// pantalla del chat). Se agrupa para no llamar al servidor por cada
  /// mensaje.
  void marcarLeido(String conversacion) {
    final c = this.conversacion(conversacion);
    final yo = _yo;
    if (c == null || yo == null) return;
    var hasta = c.ultimoId;
    for (final m in mensajesDe(conversacion)) {
      if (m.id > hasta) hasta = m.id;
    }
    if (hasta <= (c.lecturas[yo] ?? 0)) return;
    c.lecturas[yo] = hasta;
    notifyListeners();
    _leer?.cancel();
    if (_demo) return;
    _leer = Timer(const Duration(milliseconds: 600), () {
      _c
          .rpc(
            'marcar_leido',
            params: {'p_conversacion': conversacion, 'p_hasta': hasta},
          )
          .then((_) {}, onError: (_) {});
    });
  }

  // ------------------------------------------------------------ contactos

  /// Envía una solicitud. Devuelve un texto para mostrar.
  Future<String> enviarSolicitud(String usuario) async {
    final r = await _c.rpc('enviar_solicitud', params: {'p_usuario': usuario});
    await recargar();
    return switch (r) {
      'aceptada' =>
        'Ya son contactos: ella también te había enviado una solicitud.',
      'ya_contactos' => 'Ya son contactos.',
      _ => 'Solicitud enviada. Cuando la acepte, podrán escribirse.',
    };
  }

  Future<void> responderSolicitud(String de, {required bool aceptar}) async {
    await _c.rpc(
      'responder_solicitud',
      params: {'p_de': de, 'p_aceptar': aceptar},
    );
    await recargar();
  }

  Future<void> cancelarSolicitud(String para) async {
    await _c.from('solicitudes').delete().eq('de', yo).eq('para', para);
    await recargar();
  }

  Future<void> eliminarContacto(String id) async {
    await _c.rpc('eliminar_contacto', params: {'p_contacto': id});
    await recargar();
  }

  Future<void> bloquear(String id) async {
    await _c.rpc('bloquear', params: {'p_usuaria': id});
    await recargar();
    _volverADescifrar();
  }

  Future<void> desbloquear(String id) async {
    await _c.rpc('desbloquear', params: {'p_usuaria': id});
    await recargar();
    _volverADescifrar();
  }

  void _volverADescifrar() {
    for (final c in _mensajes.keys.toList()) {
      _reacciones.remove(c);
      cargarMensajes(c).ignore();
    }
  }

  /// Reporta a una usuaria. Si [compartir] es `true`, envía al equipo de
  /// revisión los últimos mensajes de [conversacion] ya descifrados: el
  /// servidor no puede leerlos de otro modo.
  Future<void> reportar({
    required String usuaria,
    required String motivo,
    String? detalle,
    String? conversacion,
    bool compartir = false,
    bool bloquearTambien = true,
  }) async {
    List<Map<String, String>>? compartidos;
    if (compartir && conversacion != null) {
      compartidos = [
        for (final m in mensajesDe(
          conversacion,
        ).reversed.take(30).toList().reversed)
          if (m.texto != null)
            {
              'de': nombreDe(m.de),
              'fecha': m.creado.toUtc().toIso8601String(),
              'texto': m.texto!,
            },
      ];
    }
    await _c.rpc(
      'reportar',
      params: {
        'p_usuaria': usuaria,
        'p_motivo': motivo,
        'p_detalle': (detalle?.trim().isEmpty ?? true) ? null : detalle!.trim(),
        'p_conversacion': conversacion,
        'p_mensajes': compartidos,
        'p_bloquear': bloquearTambien,
      },
    );
    if (bloquearTambien) {
      await recargar();
      _volverADescifrar();
    }
  }

  Future<void> marcarVerificada(String id, bool verificada) async {
    verificada ? _verificadas.add(id) : _verificadas.remove(id);
    if (verificada) {
      // La clave actual pasa a ser la de referencia.
      final clave = perfiles[id]?.clavePublica;
      if (clave != null) _huellas[id] = huellaClave(clavePublica: clave);
      clavesCambiadas.remove(id);
    }
    await _guardarPreferencias();
    notifyListeners();
  }

  /// 60 cifras para comparar en persona con un contacto.
  String? codigoCon(String id) {
    final suya = perfiles[id]?.clavePublica;
    final mia = _clavePublica;
    if (suya == null || mia == null) return null;
    return codigoSeguridad(clavePublicaA: mia, clavePublicaB: suya);
  }

  // ------------------------------------------------------------ conversaciones

  /// Devuelve el chat directo con un contacto (lo crea si no existe).
  Future<String> chatCon(String contacto) async {
    // Si ya está en la lista, no hace falta preguntar al servidor.
    for (final c in conversaciones) {
      if (!c.esGrupo && c.ids.contains(contacto)) return c.id;
    }
    final existente = await _c.rpc(
      'chat_directo',
      params: {'p_otra': contacto},
    );
    if (existente is String) return existente;
    try {
      return await _crear(TipoConversacion.directa, [contacto], null);
    } on PostgrestException catch (e) {
      if (e.code != '23505') rethrow; // la otra lo creó al mismo tiempo
      final id = await _c.rpc('chat_directo', params: {'p_otra': contacto});
      await recargar();
      return id as String;
    }
  }

  Future<String> crearGrupo(String nombre, List<String> integrantes) =>
      _crear(TipoConversacion.grupo, integrantes, nombre);

  Future<String> _crear(
    TipoConversacion tipo,
    List<String> otras,
    String? nombre,
  ) async {
    await _cargarPerfiles({...otras});
    final id = _uuid();
    final clave = nuevaClaveConversacion();
    final claves = _envolverPara({...otras, yo}, clave, id, 1);
    await _c.rpc(
      'crear_conversacion',
      params: {
        'p_id': id,
        'p_tipo': tipo.name,
        'p_integrantes': otras,
        'p_claves': claves,
        'p_nombre_cifrado': nombre == null
            ? null
            : base64Encode(
                cifrarNombreGrupo(
                  claveConversacion: clave,
                  nombre: nombre,
                  conversacion: id,
                  epoca: 1,
                ),
              ),
      },
    );
    _claves['$id/1'] = clave;
    await recargar();
    return id;
  }

  Map<String, String> _envolverPara(
    Set<String> ids,
    Uint8List clave,
    String conversacion,
    int epoca,
  ) {
    return {
      for (final u in ids)
        u: base64Encode(
          envolverClavePara(
            clavePublica: u == yo ? _clavePublica! : _clavePublicaDe(u),
            claveConversacion: clave,
            conversacion: conversacion,
            epoca: epoca,
            destinataria: u,
          ),
        ),
    };
  }

  Uint8List _clavePublicaDe(String id) {
    final clave = perfiles[id]?.clavePublica;
    if (clave == null) {
      throw Exception(
        '${nombreDe(id)} todavía no abrió la mensajería en su teléfono.',
      );
    }
    if (clavesCambiadas.contains(id)) {
      throw Exception(
        'La clave de ${nombreDe(id)} cambió. Verifica el código de seguridad '
        'antes de seguir.',
      );
    }
    return clave;
  }

  Conversacion? conversacion(String id) {
    for (final c in conversaciones) {
      if (c.id == id) return c;
    }
    return null;
  }

  /// Crea una época nueva con una clave nueva para [integrantes] y ejecuta
  /// [funcion] en el servidor con ella. Reintenta si alguien cambió el
  /// grupo al mismo tiempo.
  Future<void> _rotar(
    String conversacion,
    Set<String> Function(Conversacion c) integrantes,
    String funcion,
    Map<String, dynamic> extra,
  ) async {
    for (var intento = 0; ; intento++) {
      final c = this.conversacion(conversacion);
      if (c == null) throw Exception('La conversación ya no existe.');
      final ids = integrantes(c);
      await _cargarPerfiles({...ids});
      final epoca = c.epoca + 1;
      final clave = nuevaClaveConversacion();
      try {
        await _c.rpc(
          funcion,
          params: {
            'p_conversacion': conversacion,
            'p_epoca': epoca,
            'p_claves': _envolverPara(ids, clave, conversacion, epoca),
            'p_nombre_cifrado': c.esGrupo
                ? base64Encode(
                    cifrarNombreGrupo(
                      claveConversacion: clave,
                      nombre: c.nombre ?? 'Grupo',
                      conversacion: conversacion,
                      epoca: epoca,
                    ),
                  )
                : null,
            ...extra,
          },
        );
        _claves['$conversacion/$epoca'] = clave;
        await recargar();
        return;
      } on PostgrestException catch (e) {
        if (intento >= 2 || (e.code != '40001' && e.code != '22023')) rethrow;
        await recargar();
      }
    }
  }

  Future<void> agregarAlGrupo(String conversacion, List<String> nuevas) =>
      _rotar(
        conversacion,
        (c) => {...c.ids, ...nuevas},
        'agregar_integrantes',
        {'p_nuevas': nuevas},
      );

  Future<void> quitarDelGrupo(String conversacion, String usuaria) => _rotar(
    conversacion,
    (c) => {...c.ids}..remove(usuaria),
    'quitar_integrante',
    {'p_usuaria': usuaria},
  );

  Future<void> salirDelGrupo(String conversacion) async {
    await _c.rpc('salir_de_grupo', params: {'p_conversacion': conversacion});
    _mensajes.remove(conversacion);
    await recargar();
  }

  Future<void> hacerAdmin(String conversacion, String usuaria) async {
    await _c.rpc(
      'hacer_admin',
      params: {'p_conversacion': conversacion, 'p_usuaria': usuaria},
    );
    await recargar();
  }

  Future<void> renombrarGrupo(String conversacion, String nombre) async {
    final c = this.conversacion(conversacion)!;
    final clave = _claves['$conversacion/${c.epoca}'];
    if (clave == null) throw Exception('Falta la clave del grupo.');
    await _c.rpc(
      'renombrar_grupo',
      params: {
        'p_conversacion': conversacion,
        'p_epoca': c.epoca,
        'p_nombre_cifrado': base64Encode(
          cifrarNombreGrupo(
            claveConversacion: clave,
            nombre: nombre,
            conversacion: conversacion,
            epoca: c.epoca,
          ),
        ),
      },
    );
    await recargar();
  }

  /// Envía un texto. Aparece al instante como "enviando" y cambia a
  /// enviado (o fallido, con opción de reintentar) cuando responde el
  /// servidor.
  Future<void> enviar(String conversacion, String texto) async {
    final provisorio = Mensaje(
      id: -(++_locales),
      conversacion: conversacion,
      de: yo,
      creado: DateTime.now(),
      texto: texto,
      estado: EstadoEnvio.enviando,
    );
    (_mensajes[conversacion] ??= []).add(provisorio);
    notifyListeners();
    try {
      final fila = await _enviarCifrado(conversacion, Texto(texto).escribir());
      _mensajes[conversacion]?.remove(provisorio);
      await _mensajeNuevo(fila);
      notifyListeners();
    } catch (e) {
      final lista = _mensajes[conversacion];
      final i = lista?.indexOf(provisorio) ?? -1;
      if (i >= 0) {
        lista![i] = Mensaje(
          id: provisorio.id,
          conversacion: conversacion,
          de: yo,
          creado: provisorio.creado,
          texto: texto,
          estado: EstadoEnvio.fallido,
        );
      }
      notifyListeners();
      rethrow;
    }
  }

  /// Vuelve a enviar un mensaje que falló.
  Future<void> reintentar(Mensaje m) {
    _mensajes[m.conversacion]?.remove(m);
    return enviar(m.conversacion, m.texto ?? '');
  }

  /// Quita de la pantalla un mensaje que no se pudo enviar.
  void descartar(Mensaje m) {
    _mensajes[m.conversacion]?.remove(m);
    notifyListeners();
  }

  /// Pone, cambia o quita (si es el mismo emoji) mi reacción a un mensaje.
  /// Va cifrada como un mensaje más.
  Future<void> reaccionar(Mensaje m, String emoji) async {
    final conv = m.conversacion;
    final porUsuaria = (_reacciones[conv] ??= {})[m.id] ??= {};
    final previa = porUsuaria[yo];
    final nuevo = previa?.$2 == emoji ? '' : emoji;
    porUsuaria[yo] = (previa?.$1 ?? 0, nuevo);
    notifyListeners();
    try {
      final fila = await _enviarCifrado(
        conv,
        Reaccion(m.id, nuevo).escribir(),
        aviso: 'silencioso',
      );
      _procesar(fila);
      notifyListeners();
    } catch (_) {
      if (previa == null) {
        porUsuaria.remove(yo);
      } else {
        porUsuaria[yo] = previa;
      }
      notifyListeners();
      rethrow;
    }
  }

  /// El servidor aún no tiene la columna `aviso` (falta la migración de push).
  bool _sinColumnaAviso = false;

  /// Cifra y guarda en el servidor. Si alguien salió del grupo, primero rota
  /// la clave para que quien salió no pueda leerlo.
  ///
  /// `aviso` decide la notificación push de las demás: 'normal', 'sos'
  /// (urgente, canal y sonido propios) o 'silencioso' (reacciones). Es lo
  /// único que el servidor sabe del mensaje.
  Future<Map<String, dynamic>> _enviarCifrado(
    String conversacion,
    String claro, {
    String aviso = 'normal',
  }) async {
    for (var intento = 0; ; intento++) {
      var c = this.conversacion(conversacion);
      if (c == null) {
        await recargar();
        c = this.conversacion(conversacion);
        if (c == null) throw Exception('La conversación ya no existe.');
      }
      if (c.requiereRotacion) {
        await _rotar(conversacion, (c) => {...c.ids}, 'rotar_clave', {});
        continue;
      }
      final clave = _claves['$conversacion/${c.epoca}'];
      if (clave == null) {
        throw Exception('Falta la clave de esta conversación.');
      }
      final cifrado = cifrarMensaje(
        claveConversacion: clave,
        texto: claro,
        conversacion: conversacion,
        epoca: c.epoca,
        remitente: yo,
      );
      try {
        return await _c
            .from('mensajes')
            .insert({
              'conversacion': conversacion,
              'epoca': c.epoca,
              'cifrado': base64Encode(cifrado),
              // Sin la migración de push la columna no existe: entonces
              // no se manda (ver abajo) y el mensaje sale igual.
              if (aviso != 'normal' && !_sinColumnaAviso) 'aviso': aviso,
            })
            .select()
            .single();
      } on PostgrestException catch (e) {
        if (e.code == 'PGRST204' && e.message.contains('aviso')) {
          _sinColumnaAviso = true;
          continue;
        }
        // RLS rechaza: cambió la época, alguien salió, o hay un bloqueo.
        if (intento >= 1 || e.code != '42501') {
          throw Exception(
            c.esGrupo ? 'No se pudo enviar. ¿Sigues en el grupo?' : 'No se pudo enviar. Puede que una de las dos haya bloqueado a la otra.',
          );
        }
        await recargar();
      }
    }
  }

  Future<void> borrarMensaje(Mensaje m) async {
    await _c.from('mensajes').delete().eq('id', m.id);
    _mensajes[m.conversacion]?.removeWhere((x) => x.id == m.id);
    notifyListeners();
  }

  /// Busca a alguien por su usuario exacto.
  Future<Perfil?> buscar(String usuario) async {
    final filas = await _c.rpc(
      'buscar_usuaria',
      params: {'p_usuario': usuario},
    );
    final lista = filas as List;
    return lista.isEmpty ? null : _aPerfil(lista.first as Map<String, dynamic>);
  }
}

/// UUID v4 al azar (el teléfono elige el id para poder cifrar con él).
String _uuid() {
  final r = Random.secure();
  final b = List<int>.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-'
      '${h.substring(16, 20)}-${h.substring(20)}';
}

/// Texto legible de un error de la mensajería.
String mensajeErrorMensajes(Object e) {
  if (e is PostgrestException) {
    return switch (e.code) {
      'P0002' || '42501' || '22023' || '54000' || '40001' => e.message,
      _ => 'No se pudo conectar con el servidor.',
    };
  }
  if (e is AuthException) return 'Vuelve a iniciar sesión.';
  return mensajeError(e);
}

/// Resultado del envío de una alerta SOS por la app.
class ResultadoSosApp {
  const ResultadoSosApp(this.enviadas, this.pendientes);

  /// Contactos a los que ya llegó.
  final int enviadas;

  /// Contactos a los que falta (se reintenta solo); -1 si aún no se sabe
  /// a cuántas (no hubo conexión para ver la lista de contactos).
  final int pendientes;
}
