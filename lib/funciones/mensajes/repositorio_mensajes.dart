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
  final _claves = <String, Uint8List>{}; // "conversación/época" → clave

  /// Huella de la clave pública de cada contacto la primera vez que se vio.
  Map<String, String> _huellas = {};
  Set<String> _verificadas = {};

  /// Contactos cuya clave cambió desde la primera vez (posible ataque).
  final clavesCambiadas = <String>{};

  List<Mensaje> mensajesDe(String conversacion) =>
      _mensajes[conversacion] ?? const [];

  String nombreDe(String id) => perfiles[id]?.usuario ?? '…';

  bool estaVerificada(String id) => _verificadas.contains(id);

  String tituloDe(Conversacion c) {
    if (c.esGrupo) return c.nombre ?? 'Grupo';
    final otra = c.ids.firstWhere((i) => i != _yo, orElse: () => '');
    return nombreDe(otra);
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
    } catch (e) {
      error = mensajeErrorMensajes(e);
      notifyListeners();
    }
  }

  /// Cierra el canal y olvida las claves (al cerrar sesión).
  Future<void> detener() async {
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
    if (lista == null || lista.any((m) => m.id == fila['id'])) {
      notifyListeners();
      return;
    }
    if (!_claves.containsKey('$convId/${fila['epoca']}')) await recargar();
    lista.add(_descifrar(fila));
    lista.sort((a, b) => a.id.compareTo(b.id));
    notifyListeners();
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
    for (final c in convs) {
      if (c.esGrupo) c.nombre = _descifrarNombre(c);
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

  /// Mensajes de una conversación (los más recientes, del más viejo al
  /// más nuevo).
  Future<void> cargarMensajes(String conversacion, {int limite = 100}) async {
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
    _mensajes[conversacion] = [for (final f in filas.reversed) _descifrar(f)];
    notifyListeners();
  }

  Mensaje _descifrar(Map<String, dynamic> f) {
    final conv = f['conversacion'] as String;
    final epoca = f['epoca'] as int;
    final de = f['de'] as String;
    final clave = _claves['$conv/$epoca'];
    String? texto;
    String? error;
    if (bloqueadas.contains(de)) {
      error = 'Mensaje de una usuaria bloqueada';
    } else if (clave == null) {
      error = 'No se pudo descifrar este mensaje';
    } else {
      try {
        texto = descifrarMensaje(
          claveConversacion: clave,
          cifrado: base64Decode(f['cifrado'] as String),
          conversacion: conv,
          epoca: epoca,
          remitente: de,
        );
      } catch (_) {
        error = 'No se pudo descifrar este mensaje';
      }
    }
    return Mensaje(
      id: f['id'] as int,
      conversacion: conv,
      de: de,
      creado: DateTime.parse(f['creado_en'] as String).toLocal(),
      texto: texto,
      error: error,
    );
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

  /// Cifra y envía un mensaje. Si alguien salió del grupo, primero rota la
  /// clave para que quien salió no pueda leerlo.
  Future<void> enviar(String conversacion, String texto) async {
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
        texto: texto,
        conversacion: conversacion,
        epoca: c.epoca,
        remitente: yo,
      );
      try {
        final fila = await _c
            .from('mensajes')
            .insert({
              'conversacion': conversacion,
              'epoca': c.epoca,
              'cifrado': base64Encode(cifrado),
            })
            .select()
            .single();
        await _mensajeNuevo(fila);
        return;
      } on PostgrestException catch (e) {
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
