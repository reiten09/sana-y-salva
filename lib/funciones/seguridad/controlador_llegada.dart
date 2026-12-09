import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../patrones/canal_botones.dart';
import '../patrones/controlador_patrones.dart';
import '../patrones/detector_patrones.dart';
import 'canal_seguridad.dart';
import 'modo_discreto.dart';

/// "Avísame si no llego": la usuaria dice cuánto se demora; si no confirma
/// que llegó bien antes de la hora, se envía el SOS solo.
///
/// - Antes de la hora llega un recordatorio (notificación con "Llegué bien").
/// - A la hora empieza la cuenta atrás de [cuentaAtras] segundos con la
///   tarjeta y la notificación de siempre, que se pueden cancelar.
/// - Android: alarmas del sistema (`ReceptorLlegada`) despiertan el teléfono
///   y, si hace falta, vuelven a abrir la app en segundo plano.
/// - iOS: notificaciones locales; el SOS sale solo si la app sigue viva.
///
/// El estado se guarda en el teléfono, así que sobrevive a que Android
/// cierre la app o a un reinicio.
class ControladorLlegada extends ChangeNotifier {
  ControladorLlegada({
    CanalSeguridad? canal,
    Stream<EventoBoton>? eventos,
    DateTime Function()? reloj,
    void Function(String detalle)? enviarSos,
  }) : _canal = canal ?? CanalSeguridad.instancia,
       _eventosExternos = eventos,
       _ahora = reloj ?? DateTime.now,
       _enviarSos = enviarSos ?? _sosConCuentaAtras;

  static final instancia = ControladorLlegada();

  /// Segundos para cancelar cuando se cumple la hora.
  static const cuentaAtras = 30;

  /// Opciones rápidas de la pantalla.
  static const opciones = [
    Duration(minutes: 15),
    Duration(minutes: 30),
    Duration(minutes: 45),
    Duration(hours: 1),
    Duration(hours: 2),
  ];

  static const _clFin = 'llegada.fin';
  static const _clRecordatorio = 'llegada.recordatorio';
  static const _clDestino = 'llegada.destino';

  final CanalSeguridad _canal;
  final Stream<EventoBoton>? _eventosExternos;
  final DateTime Function() _ahora;
  final void Function(String detalle) _enviarSos;

  StreamSubscription<EventoBoton>? _suscripcion;
  Timer? _reloj;
  bool _iniciado = false;

  DateTime? _fin;
  DateTime? _recordatorio;
  String _destino = '';
  bool _recordado = false;
  bool _alarmasExactas = true;

  bool get activo => _fin != null;
  DateTime? get fin => _fin;
  String get destino => _destino;

  /// Android: `false` si el sistema puede atrasar la alarma unos minutos.
  bool get alarmasExactas => _alarmasExactas;

  Duration get restante {
    final f = _fin;
    if (f == null) return Duration.zero;
    final r = f.difference(_ahora());
    return r.isNegative ? Duration.zero : r;
  }

  /// Recordatorio: 5 minutos antes, o a la mitad si el plazo es corto.
  static Duration anticipacion(Duration plazo) {
    const maximo = Duration(minutes: 5);
    final mitad = plazo ~/ 2;
    return mitad < maximo ? mitad : maximo;
  }

  static void _sosConCuentaAtras(String detalle) {
    ControladorPatrones.instancia.solicitar(
      AccionBoton.sos,
      segundos: cuentaAtras,
      motivo: 'No confirmaste tu llegada',
      detalle: detalle,
    );
  }

  Future<void> iniciar() async {
    if (_iniciado) return;
    _iniciado = true;
    _suscripcion = (_eventosExternos ?? CanalBotones.instancia.eventos).listen((
      e,
    ) {
      if (e is EventoLlegada) _alEvento(e.tipo);
    });
    final p = await SharedPreferences.getInstance();
    final fin = p.getInt(_clFin);
    if (fin == null) return;
    _fin = DateTime.fromMillisecondsSinceEpoch(fin);
    final rec = p.getInt(_clRecordatorio);
    _recordatorio = rec == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(rec);
    _destino = p.getString(_clDestino) ?? '';
    _recordado = _recordatorio != null && !_ahora().isBefore(_recordatorio!);
    if (_revisar()) return;
    // Tras un reinicio Android borra las alarmas: se vuelven a poner.
    _alarmasExactas = await _canal.programarLlegada(
      fin: _fin!,
      recordatorio: _recordado ? null : _recordatorio,
    );
    _empezarReloj();
    notifyListeners();
  }

  void _alEvento(String tipo) {
    switch (tipo) {
      case 'confirmar':
        llegueBien();
      case 'recordatorio':
        if (activo) _recordar();
      case 'vencido':
        if (activo) _revisar(forzar: true);
    }
  }

  /// Empieza el temporizador.
  Future<void> empezar(Duration plazo, {String destino = ''}) async {
    final ahora = _ahora();
    _fin = ahora.add(plazo);
    _recordatorio = _fin!.subtract(anticipacion(plazo));
    _destino = destino.trim();
    _recordado = false;
    await _guardar();
    _alarmasExactas = await _canal.programarLlegada(
      fin: _fin!,
      recordatorio: _recordatorio,
    );
    _empezarReloj();
    notifyListeners();
  }

  /// Suma tiempo (botón "+15 min" o desde el recordatorio).
  Future<void> extender(Duration extra) async {
    final f = _fin;
    if (f == null) return;
    final base = f.isBefore(_ahora()) ? _ahora() : f;
    _fin = base.add(extra);
    final total = _fin!.difference(_ahora());
    _recordatorio = _fin!.subtract(anticipacion(total));
    _recordado = false;
    await _canal.cancelarLlegada();
    await _guardar();
    _alarmasExactas = await _canal.programarLlegada(
      fin: _fin!,
      recordatorio: _recordatorio,
    );
    notifyListeners();
  }

  /// Llegó bien: se apaga todo sin enviar nada.
  Future<void> llegueBien() async {
    if (!activo) return;
    await _detener();
  }

  Future<void> _detener() async {
    _fin = null;
    _recordatorio = null;
    _destino = '';
    _recordado = false;
    _reloj?.cancel();
    _reloj = null;
    notifyListeners();
    await _canal.cancelarLlegada();
    final p = await SharedPreferences.getInstance();
    await Future.wait([
      p.remove(_clFin),
      p.remove(_clRecordatorio),
      p.remove(_clDestino),
    ]);
  }

  Future<void> _guardar() async {
    final p = await SharedPreferences.getInstance();
    await Future.wait([
      p.setInt(_clFin, _fin!.millisecondsSinceEpoch),
      if (_recordatorio != null)
        p.setInt(_clRecordatorio, _recordatorio!.millisecondsSinceEpoch)
      else
        p.remove(_clRecordatorio),
      p.setString(_clDestino, _destino),
    ]);
  }

  void _empezarReloj() {
    _reloj?.cancel();
    _reloj = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_revisar()) return;
      notifyListeners();
    });
  }

  /// Revisa la hora. Devuelve `true` si ya venció (y se envió el SOS).
  bool _revisar({bool forzar = false}) {
    final f = _fin;
    if (f == null) return true;
    final ahora = _ahora();
    final rec = _recordatorio;
    if (!_recordado && rec != null && !ahora.isBefore(rec)) _recordar();
    // La alarma de Android puede llegar unos ms antes que el reloj de Dart.
    final vencido = forzar || !ahora.isBefore(f);
    if (!vencido) return false;
    final detalle = _destino.isEmpty
        ? 'No confirmó que llegó bien a la hora acordada.'
        : 'No confirmó que llegó bien a "$_destino" a la hora acordada.';
    _detener();
    _enviarSos(detalle);
    return true;
  }

  void _recordar() {
    _recordado = true;
    final minutos = restante.inMinutes;
    final cuanto = minutos >= 1 ? '$minutos min' : 'menos de 1 min';
    final discreto = ModoDiscreto.instancia.activo;
    _canal.avisoLlegada(
      titulo: discreto ? 'Recordatorio' : '¿Llegaste bien?',
      texto: discreto
          ? 'Toca "Llegué bien" para confirmar.'
          : 'Si no confirmas en $cuanto, se avisará a tus contactos de '
                'confianza con tu ubicación.',
    );
    notifyListeners();
  }

  @override
  void dispose() {
    _suscripcion?.cancel();
    _reloj?.cancel();
    super.dispose();
  }
}
