import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../servicios/servicio_alertas.dart';
import '../../servicios/servidor_trayectos.dart';
import '../../servicios/servicios.dart';
import '../../src/rust/api/ruta.dart';
import '../../src/rust/api/ubicacion.dart';
import '../contactos/repositorio_contactos.dart';
import '../perfil/repositorio_perfil.dart';

/// Estado del trayecto compartido. Vive fuera de la pantalla para que el
/// trayecto siga aunque la usuaria cambie de pestaña.
class ControladorTrayecto extends ChangeNotifier {
  ControladorTrayecto._();
  static final instancia = ControladorTrayecto._();

  StreamSubscription<PuntoGeo>? _suscripcion;
  final List<PuntoGeo> _recorrido = [];
  PuntoGeo? _ultimoAviso;
  int _avisosEnviados = 0;
  String? _ultimoError;
  double _distanciaM = 0;
  final _reglas = reglasPorDefecto();

  /// Enlace en vivo (WhatsApp). `null` si no se está publicando.
  TrayectoEnVivo? _enVivo;
  DateTime _ultimaPublicacion = DateTime.fromMillisecondsSinceEpoch(0);

  /// Como mucho una posición cada 10 s al servidor.
  static const _intervaloPublicacion = Duration(seconds: 10);

  /// Avisos por SMS durante el trayecto (no, si solo se comparte por
  /// WhatsApp).
  bool _avisarPorSms = true;

  TrayectoEnVivo? get enVivo => _enVivo;

  bool get activo => _suscripcion != null;
  List<PuntoGeo> get recorrido => List.unmodifiable(_recorrido);
  PuntoGeo? get ultimo => _recorrido.isEmpty ? null : _recorrido.last;
  int get avisosEnviados => _avisosEnviados;
  String? get ultimoError => _ultimoError;

  /// Se acumula al llegar cada punto: así no se envía el recorrido entero a
  /// Rust en cada redibujo (crecía con la duración del trayecto).
  double get distanciaM => _distanciaM;

  void _agregarPunto(PuntoGeo punto) {
    final anterior = ultimo;
    if (anterior != null) {
      _distanciaM += distanciaMetros(a: anterior, b: punto);
    }
    _recorrido.add(punto);
  }

  List<String> get _destinatarios => [
    for (final c in RepositorioContactos.instancia.contactos)
      if (c.verRuta) c.telefono,
  ];

  String get _nombre {
    final n = RepositorioPerfil.instancia.nombre;
    return n.isEmpty ? 'Tu contacto' : n;
  }

  Future<ResultadoEnvio> _enviar(String mensaje) async {
    final r = await Servicios.alertas.enviarMensaje(mensaje, _destinatarios);
    if (r == ResultadoEnvio.enviado || r == ResultadoEnvio.abiertoEnMensajes) {
      _avisosEnviados++;
    }
    return r;
  }

  /// Comienza a compartir. Devuelve el resultado del primer aviso.
  Future<ResultadoEnvio> iniciar({bool avisarPorSms = true}) async {
    if (activo) return ResultadoEnvio.enviado;
    _avisarPorSms = avisarPorSms;
    if (!await Servicios.ubicacion.asegurarPermiso()) {
      _ultimoError = 'Activa la ubicación para compartir tu trayecto.';
      notifyListeners();
      return ResultadoEnvio.fallo;
    }
    _recorrido.clear();
    _distanciaM = 0;
    _avisosEnviados = 0;
    _ultimoError = null;

    // Igual que el SOS: posición reciente al instante o GPS 5 s como máximo.
    final inicio = await Servicios.ubicacion.ubicacionParaSos();
    if (inicio != null) _agregarPunto(inicio);
    _ultimoAviso = inicio;
    _suscripcion = Servicios.ubicacion.seguirUbicacion().listen(
      _nuevaPosicion,
      onError: (Object e) {
        _ultimoError = 'Se perdió la señal de GPS.';
        notifyListeners();
      },
    );
    notifyListeners();
    if (!avisarPorSms) return ResultadoEnvio.enviado;
    final r = await _enviar(
      mensajeInicioTrayecto(nombre: _nombre, punto: inicio),
    );
    notifyListeners();
    return r;
  }

  /// Crea (si hace falta) el enlace en vivo y abre WhatsApp con el mensaje.
  /// Si el trayecto no había empezado, lo empieza sin avisar por SMS.
  ///
  /// Devuelve `null` si salió bien, o el mensaje de error para mostrar.
  Future<String?> compartirPorWhatsApp() async {
    if (!activo) {
      final r = await iniciar(avisarPorSms: false);
      if (r == ResultadoEnvio.fallo) return _ultimoError;
    }
    try {
      _enVivo ??= await Servicios.trayectos.iniciar(_nombre);
    } catch (e) {
      return e.toString();
    }
    final punto = ultimo;
    if (punto != null) await _publicar(punto, forzar: true);
    notifyListeners();
    final ok = await abrirWhatsApp(
      '📍 $_nombre te comparte su trayecto en vivo con Sana y Salva. '
      'Puedes ver dónde va hasta que llegue: ${_enVivo!.enlace}',
    );
    return ok ? null : 'No se pudo abrir WhatsApp.';
  }

  Future<void> _publicar(PuntoGeo punto, {bool forzar = false}) async {
    final vivo = _enVivo;
    if (vivo == null) return;
    final ahora = DateTime.now();
    if (!forzar &&
        ahora.difference(_ultimaPublicacion) < _intervaloPublicacion) {
      return;
    }
    if (ahora.isAfter(vivo.venceEn)) {
      _enVivo = null;
      notifyListeners();
      return;
    }
    _ultimaPublicacion = ahora;
    try {
      await Servicios.trayectos.publicar(vivo.id, punto);
    } catch (_) {
      // Sin señal: se reintenta con la próxima posición.
    }
  }

  Future<void> _nuevaPosicion(PuntoGeo punto) async {
    _agregarPunto(punto);
    _ultimoError = null;
    notifyListeners();
    unawaited(_publicar(punto));

    if (!_avisarPorSms) return;
    // En iOS cada aviso abre Mensajes, así que solo se envían a mano.
    if (!Servicios.alertas.enviaAutomaticamente) return;
    final ultimoAviso = _ultimoAviso;
    if (ultimoAviso == null ||
        debeEnviarActualizacion(
          ultimoAviso: ultimoAviso,
          actual: punto,
          reglas: _reglas,
        )) {
      _ultimoAviso = punto;
      await _enviar(mensajeActualizacion(nombre: _nombre, punto: punto));
      notifyListeners();
    }
  }

  /// Envía la posición actual ahora mismo.
  Future<ResultadoEnvio> enviarAhora() async {
    final punto = ultimo ?? await Servicios.ubicacion.ubicacionActual();
    if (punto == null) return ResultadoEnvio.fallo;
    _ultimoAviso = punto;
    final r = await _enviar(
      mensajeActualizacion(nombre: _nombre, punto: punto),
    );
    notifyListeners();
    return r;
  }

  /// Termina el trayecto y avisa que llegó bien.
  Future<ResultadoEnvio> terminar() async {
    await _suscripcion?.cancel();
    _suscripcion = null;
    final vivo = _enVivo;
    _enVivo = null;
    notifyListeners();
    if (vivo != null) {
      try {
        // La página del enlace pasa a decir que llegó bien y deja de
        // mostrar la ubicación.
        await Servicios.trayectos.terminar(vivo.id);
      } catch (_) {}
    }
    if (!_avisarPorSms) return ResultadoEnvio.enviado;
    final r = await _enviar(mensajeLlegada(nombre: _nombre, punto: ultimo));
    notifyListeners();
    return r;
  }
}
