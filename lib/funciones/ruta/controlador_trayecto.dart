import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../servicios/servicio_alertas.dart';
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
  Future<ResultadoEnvio> iniciar() async {
    if (activo) return ResultadoEnvio.enviado;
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
    final r = await _enviar(
      mensajeInicioTrayecto(nombre: _nombre, punto: inicio),
    );
    notifyListeners();
    return r;
  }

  Future<void> _nuevaPosicion(PuntoGeo punto) async {
    _agregarPunto(punto);
    _ultimoError = null;
    notifyListeners();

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
    notifyListeners();
    final r = await _enviar(mensajeLlegada(nombre: _nombre, punto: ultimo));
    notifyListeners();
    return r;
  }
}
