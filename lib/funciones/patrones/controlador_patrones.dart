import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:material_ui/material_ui.dart';

import '../../servicios/servicio_alertas.dart';
import '../panico/disparador_sos.dart';
import '../ruta/controlador_trayecto.dart';
import 'ajustes_patrones.dart';
import 'canal_botones.dart';
import 'detector_patrones.dart';

/// Une todo: recibe las pulsaciones, reconoce el patrón, da unos segundos
/// para cancelar y después envía el SOS o empieza a compartir la ruta.
///
/// También atiende los enlaces `sanaysalva://app/sos` y
/// `sanaysalva://app/ruta` (para Atajos de iOS, "Tocar atrás", rutinas del
/// asistente, etc.), con la misma cuenta atrás.
class ControladorPatrones extends ChangeNotifier with WidgetsBindingObserver {
  ControladorPatrones._();
  static final instancia = ControladorPatrones._();

  final _ajustes = AjustesPatrones.instancia;
  final _canal = CanalBotones.instancia;
  final _detector = DetectorPatrones();
  StreamSubscription<EventoBoton>? _suscripcion;
  bool _iniciado = false;

  AccionBoton? _pendiente;
  int _restante = 0;
  Timer? _reloj;

  /// Acción esperando a que termine la cuenta atrás, o `null`.
  AccionBoton? get pendiente => _pendiente;

  /// Segundos que faltan para ejecutar [pendiente].
  int get restante => _restante;

  String? _motivo;
  String? _detalle;

  /// Por qué empezó la cuenta atrás, para la tarjeta y la notificación.
  /// `null` = con los botones del teléfono.
  String? get motivo => _motivo;

  /// Mientras no sea `null` (pantalla de ajustes abierta), los patrones solo
  /// se informan aquí y no envían nada.
  void Function(AccionBoton accion)? modoPrueba;

  Future<void> iniciar() async {
    if (_iniciado) return;
    _iniciado = true;
    WidgetsBinding.instance.addObserver(this);
    await _ajustes.cargar();
    _suscripcion = _canal.eventos.listen(_alEvento);
    _ajustes.addListener(_alCambiarAjustes);
    if (_ajustes.segundoPlano && !await _canal.servicioActivo()) {
      await _canal.iniciarServicio();
    }
    // iOS: si la app se abrió con un enlace, llega como ruta inicial.
    final inicial = PlatformDispatcher.instance.defaultRouteName;
    final accion = _accionDeEnlace(inicial);
    if (accion != null) solicitar(accion, desdeEnlace: true);
  }

  void _alCambiarAjustes() => _detector.reiniciar();

  void _alEvento(EventoBoton e) {
    switch (e) {
      case PulsacionBoton(:final subir, :final ms):
        final accion = _detector.registrar(
          subir ? Tecla.subir : Tecla.bajar,
          ms,
          _ajustes.patrones,
        );
        if (accion != null) solicitar(accion);
      case CancelarDesdeNotificacion():
        cancelar();
      case EnlaceAccion(:final ruta):
        final accion = _accionDeEnlace(ruta);
        if (accion != null) solicitar(accion, desdeEnlace: true);
      case EventoLlegada():
        break; // Lo atiende ControladorLlegada.
    }
  }

  /// iOS: enlaces con la app ya abierta.
  @override
  Future<bool> didPushRouteInformation(RouteInformation info) async {
    final accion = _accionDeEnlace(info.uri.toString());
    if (accion == null) return false;
    solicitar(accion, desdeEnlace: true);
    return true;
  }

  static AccionBoton? _accionDeEnlace(String enlace) {
    final uri = Uri.tryParse(enlace);
    if (uri == null) return null;
    final partes = [uri.host, ...uri.pathSegments].map((p) => p.toLowerCase());
    if (partes.contains('sos')) return AccionBoton.sos;
    if (partes.contains('ruta')) return AccionBoton.ruta;
    return null;
  }

  /// Cuenta atrás mínima cuando la acción llega por un enlace
  /// `sanaysalva://`. Cualquier página web o app puede abrir ese enlace, así
  /// que siempre queda tiempo para cancelar un SOS que no pediste.
  static const cuentaAtrasMinimaEnlace = 5;

  /// Empieza la cuenta atrás para [accion] (o la ejecuta al tiro si la
  /// cuenta atrás está en 0 y no vino de un enlace).
  ///
  /// [segundos] fija la cuenta atrás (p. ej. "Avísame si no llego"), [motivo]
  /// se muestra en la tarjeta y [detalle] se agrega al mensaje del SOS.
  void solicitar(
    AccionBoton accion, {
    bool desdeEnlace = false,
    int? segundos,
    String? motivo,
    String? detalle,
  }) {
    final prueba = modoPrueba;
    if (prueba != null) {
      _canal.vibrar('prueba');
      prueba(accion);
      return;
    }
    if (_pendiente != null) return;
    if (accion == AccionBoton.sos && DisparadorSos.instancia.enviando) return;
    if (accion == AccionBoton.ruta && ControladorTrayecto.instancia.activo) {
      // Ya se está compartiendo: una vibración corta lo confirma.
      _canal.vibrar('prueba');
      return;
    }

    final espera =
        segundos ??
        (desdeEnlace && _ajustes.cuentaAtras < cuentaAtrasMinimaEnlace
            ? cuentaAtrasMinimaEnlace
            : _ajustes.cuentaAtras);
    _motivo = motivo;
    _detalle = detalle;
    // Que el teléfono no se duerma durante la cuenta atrás y el envío.
    _canal.despertar(Duration(seconds: espera + 60));
    _canal.vibrar('detectado');
    if (espera == 0) {
      _ejecutar(accion);
      return;
    }
    _pendiente = accion;
    _restante = espera;
    notifyListeners();
    _avisarCuenta();
    _reloj = Timer.periodic(const Duration(seconds: 1), (_) {
      _restante--;
      if (_restante <= 0) {
        final a = _pendiente!;
        _limpiar();
        _ejecutar(a);
      } else {
        notifyListeners();
        _avisarCuenta();
      }
    });
  }

  void _avisarCuenta() {
    final a = _pendiente;
    if (a == null) return;
    _canal.mostrarAviso(
      titulo: a == AccionBoton.sos
          ? 'SOS en $_restante s'
          : 'Compartir ruta en $_restante s',
      texto: _motivo == null
          ? 'Se activó con los botones. Toca Cancelar si fue sin querer.'
          : '$_motivo. Toca Cancelar si estás bien.',
      cancelable: true,
    );
  }

  void cancelar() {
    if (_pendiente == null) return;
    _limpiar();
    _canal.quitarAviso();
    _canal.vibrar('cancelado');
  }

  void _limpiar() {
    _reloj?.cancel();
    _reloj = null;
    _pendiente = null;
    _restante = 0;
    _motivo = null;
    notifyListeners();
  }

  /// Ejecuta ya la acción pendiente (botón "Enviar ahora").
  void ejecutarAhora() {
    final a = _pendiente;
    if (a == null) return;
    _limpiar();
    _ejecutar(a);
  }

  Future<void> _ejecutar(AccionBoton accion) async {
    final detalle = _detalle;
    _detalle = null;
    await _canal.quitarAviso();
    switch (accion) {
      case AccionBoton.sos:
        final r = await DisparadorSos.instancia.activar(detalle: detalle);
        if (r == null) return;
        await _canal.vibrar(
          r == ResultadoEnvio.fallo ? 'cancelado' : 'enviado',
        );
        await _canal.mostrarAviso(
          titulo: r == ResultadoEnvio.enviado
              ? 'SOS enviado'
              : 'SOS: revisa la app',
          texto: DisparadorSos.instancia.estado ?? '',
        );
      case AccionBoton.ruta:
        final control = ControladorTrayecto.instancia;
        final r = await control.iniciar();
        final ok = control.activo;
        await _canal.vibrar(ok ? 'enviado' : 'cancelado');
        await _canal.mostrarAviso(
          titulo: ok ? 'Compartiendo tu ruta' : 'Ruta: revisa la app',
          texto: switch (r) {
            _ when !ok =>
              control.ultimoError ?? 'No se pudo empezar a compartir.',
            ResultadoEnvio.sinDestinatarios =>
              'Ningún contacto tiene activado "ver ruta". Revísalo en '
                  'Contactos.',
            ResultadoEnvio.fallo =>
              'Se sigue tu ruta, pero el primer aviso '
                  'no se pudo enviar.',
            _ => 'Tus contactos reciben tu ubicación mientras te mueves.',
          },
        );
    }
  }

  @override
  void dispose() {
    _suscripcion?.cancel();
    _reloj?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}
