import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../servicios/servicios.dart';
import '../patrones/controlador_patrones.dart';
import '../patrones/detector_patrones.dart';
import 'canal_seguridad.dart';

/// Modo discreto: la app se hace pasar por una calculadora.
///
/// - El ícono y el nombre del lanzador cambian a "Calculadora" (Android:
///   activity-alias; iOS: ícono alternativo, el nombre no se puede cambiar).
/// - Al abrir la app, o al volver a ella, se ve una calculadora que funciona.
///   Para entrar se escribe el código secreto y se toca "=".
/// - Mantener "=" presionado 2 segundos pide el SOS (con cuenta atrás).
/// - Salida rápida: tocar la pantalla con tres dedos a la vez tapa la app
///   con la calculadora y, en Android, la cierra y la quita de recientes.
///
/// Los atajos con botones de volumen, el temporizador de llegada y la
/// cuenta atrás del SOS siguen funcionando igual: viven fuera de la
/// interfaz.
class ModoDiscreto extends ChangeNotifier with WidgetsBindingObserver {
  ModoDiscreto({CanalSeguridad? canal})
    : _canal = canal ?? CanalSeguridad.instancia;

  static final instancia = ModoDiscreto();

  static const _clActivo = 'discreto.activo';
  static const _clCodigo = 'discreto.codigo';

  /// Largo permitido del código secreto.
  static const largoMinimo = 4;
  static const largoMaximo = 8;

  final CanalSeguridad _canal;
  bool _activo = false;
  bool _cubierta = false;
  bool _observando = false;

  bool get activo => _activo;

  /// La calculadora está tapando la app.
  bool get cubierta => _activo && _cubierta;

  Future<void> cargar() async {
    final p = await SharedPreferences.getInstance();
    _activo = p.getBool(_clActivo) ?? false;
    _cubierta = _activo;
    if (!_observando) {
      _observando = true;
      WidgetsBinding.instance.addObserver(this);
    }
    notifyListeners();
  }

  /// Al salir de la app (no con el diálogo de la huella, que solo la deja
  /// "inactiva") se vuelve a tapar.
  @override
  void didChangeAppLifecycleState(AppLifecycleState estado) {
    if (estado == AppLifecycleState.paused) cubrir();
  }

  static String? validarCodigo(String codigo) {
    if (!RegExp(r'^\d+$').hasMatch(codigo)) return 'Usa solo números.';
    if (codigo.length < largoMinimo || codigo.length > largoMaximo) {
      return 'Usa entre $largoMinimo y $largoMaximo números.';
    }
    if (RegExp(r'^(\d)\1+$').hasMatch(codigo)) {
      return 'Evita repetir el mismo número.';
    }
    return null;
  }

  /// Activa el disfraz con [codigo] como clave de la calculadora.
  Future<String?> activar(String codigo) async {
    final error = validarCodigo(codigo);
    if (error != null) return error;
    await Servicios.almacen.escribir(_clCodigo, codigo);
    final p = await SharedPreferences.getInstance();
    await p.setBool(_clActivo, true);
    _activo = true;
    _cubierta = false;
    notifyListeners();
    await _canal.cambiarIcono(discreto: true);
    return null;
  }

  Future<void> desactivar() async {
    final p = await SharedPreferences.getInstance();
    await p.setBool(_clActivo, false);
    _activo = false;
    _cubierta = false;
    notifyListeners();
    await _canal.cambiarIcono(discreto: false);
  }

  /// `true` (y destapa la app) si [codigo] es el código secreto.
  Future<bool> probarCodigo(String codigo) async {
    if (!_activo || codigo.isEmpty) return false;
    final guardado = await Servicios.almacen.leer(_clCodigo);
    if (guardado == null || guardado != codigo) return false;
    _cubierta = false;
    notifyListeners();
    return true;
  }

  void cubrir() {
    if (!_activo || _cubierta) return;
    _cubierta = true;
    notifyListeners();
  }

  /// Tapa la app con la calculadora y, en Android, la cierra.
  Future<void> salirRapido() async {
    if (!_activo) return;
    HapticFeedback.heavyImpact();
    cubrir();
    // Un cuadro para que la miniatura de "recientes" ya sea la calculadora.
    await WidgetsBinding.instance.endOfFrame;
    await _canal.salirRapido();
  }
}

/// Va sobre toda la app: muestra la calculadora cuando corresponde y
/// reconoce el gesto de salida rápida (tres dedos).
class CapaDiscreta extends StatefulWidget {
  const CapaDiscreta({super.key, required this.child});

  final Widget child;

  @override
  State<CapaDiscreta> createState() => _CapaDiscretaState();
}

class _CapaDiscretaState extends State<CapaDiscreta> {
  final _dedos = <int>{};

  void _abajo(PointerDownEvent e) {
    _dedos.add(e.pointer);
    final modo = ModoDiscreto.instancia;
    if (_dedos.length >= 3 && modo.activo && !modo.cubierta) {
      modo.salirRapido();
    }
  }

  void _arriba(PointerEvent e) => _dedos.remove(e.pointer);

  @override
  Widget build(BuildContext context) {
    final modo = ModoDiscreto.instancia;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _abajo,
      onPointerUp: _arriba,
      onPointerCancel: _arriba,
      child: ListenableBuilder(
        listenable: modo,
        child: widget.child,
        builder: (context, child) => Stack(
          fit: StackFit.expand,
          children: [
            // Offstage: la app sigue viva debajo (trayecto, temporizador),
            // pero no se ve ni la lee el lector de pantalla.
            Offstage(offstage: modo.cubierta, child: child),
            if (modo.cubierta) const Positioned.fill(child: Calculadora()),
          ],
        ),
      ),
    );
  }
}

/// Calculadora que funciona de verdad. Con el código secreto + "=" abre la
/// app; mantener "=" presionado pide el SOS.
class Calculadora extends StatefulWidget {
  const Calculadora({super.key});

  @override
  State<Calculadora> createState() => _CalculadoraState();
}

class _CalculadoraState extends State<Calculadora> {
  final _calc = MotorCalculadora();

  Future<void> _tocar(String tecla) async {
    HapticFeedback.selectionClick();
    if (tecla == '=') {
      final tecleado = _calc.tecleado;
      if (await ModoDiscreto.instancia.probarCodigo(tecleado)) {
        _calc.limpiar();
        return;
      }
    }
    setState(() => _calc.tecla(tecla));
  }

  void _sos() {
    HapticFeedback.heavyImpact();
    ControladorPatrones.instancia.solicitar(
      AccionBoton.sos,
      desdeEnlace: true, // al menos 5 s para cancelar
      motivo: 'Lo pediste desde la calculadora',
    );
  }

  static const _filas = [
    ['C', '±', '%', '÷'],
    ['7', '8', '9', '×'],
    ['4', '5', '6', '−'],
    ['1', '2', '3', '+'],
    ['0', '.', '⌫', '='],
  ];

  @override
  Widget build(BuildContext context) {
    // Colores neutros, sin la marca: no debe parecer Sana y Salva.
    const fondo = Color(0xFF202124);
    const tecla = Color(0xFF3C4043);
    const operador = Color(0xFFFF9800);
    return Theme(
      data: ThemeData(brightness: Brightness.dark, useMaterial3: true),
      child: Material(
        color: fondo,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                Expanded(
                  child: Align(
                    alignment: Alignment.bottomRight,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        _calc.pantalla,
                        key: const Key('pantalla_calculadora'),
                        style: const TextStyle(
                          fontSize: 64,
                          fontWeight: FontWeight.w300,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                for (final fila in _filas)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Row(
                      children: [
                        for (final t in fila)
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                              ),
                              child: AspectRatio(
                                aspectRatio: 1.15,
                                child: _Tecla(
                                  texto: t,
                                  color: '÷×−+='.contains(t) ? operador : tecla,
                                  alTocar: () => _tocar(t),
                                  alMantener: t == '=' ? _sos : null,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Tecla extends StatefulWidget {
  const _Tecla({
    required this.texto,
    required this.color,
    required this.alTocar,
    this.alMantener,
  });

  final String texto;
  final Color color;
  final VoidCallback alTocar;
  final VoidCallback? alMantener;

  @override
  State<_Tecla> createState() => _TeclaState();
}

class _TeclaState extends State<_Tecla> {
  // Mantener 2 s (el toque largo normal es 0,5 s: muy fácil de hacer sin
  // querer).
  static const _espera = Duration(seconds: 2);
  DateTime? _inicio;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: widget.color,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: widget.alTocar,
        onTapDown: widget.alMantener == null
            ? null
            : (_) {
                final inicio = DateTime.now();
                _inicio = inicio;
                Future<void>.delayed(_espera, () {
                  if (_inicio == inicio && mounted) {
                    _inicio = null;
                    widget.alMantener!();
                  }
                });
              },
        onTapUp: (_) => _inicio = null,
        onTapCancel: () => _inicio = null,
        child: Center(
          child: Text(
            widget.texto,
            style: const TextStyle(fontSize: 28, color: Colors.white),
          ),
        ),
      ),
    );
  }
}

/// Lógica de la calculadora, aparte para probarla.
class MotorCalculadora {
  String _pantalla = '0';
  double? _acumulado;
  String? _operador;
  bool _nuevoNumero = true;

  /// Números escritos desde el último "C" o "=", para el código secreto.
  String _tecleado = '';

  String get pantalla => _pantalla;
  String get tecleado => _tecleado;

  void limpiar() {
    _pantalla = '0';
    _acumulado = null;
    _operador = null;
    _nuevoNumero = true;
    _tecleado = '';
  }

  void tecla(String t) {
    switch (t) {
      case 'C':
        limpiar();
      case '⌫':
        if (_nuevoNumero) return;
        _pantalla = _pantalla.length > 1
            ? _pantalla.substring(0, _pantalla.length - 1)
            : '0';
        if (_tecleado.isNotEmpty) {
          _tecleado = _tecleado.substring(0, _tecleado.length - 1);
        }
      case '±':
        if (_pantalla == '0' || _pantalla == 'Error') return;
        _pantalla = _pantalla.startsWith('-')
            ? _pantalla.substring(1)
            : '-$_pantalla';
      case '%':
        _pantalla = _formatear(_valor / 100);
        _nuevoNumero = true;
      case '.':
        if (_nuevoNumero) {
          _pantalla = '0.';
          _nuevoNumero = false;
        } else if (!_pantalla.contains('.')) {
          _pantalla = '$_pantalla.';
        }
      case '+' || '−' || '×' || '÷':
        _operar();
        _operador = t;
        _tecleado = '';
      case '=':
        _operar();
        _operador = null;
        _acumulado = null;
        _tecleado = '';
      default:
        if (!RegExp(r'^\d$').hasMatch(t)) return;
        if (_tecleado.length < 16) _tecleado += t;
        if (_nuevoNumero || _pantalla == '0') {
          _pantalla = t;
          _nuevoNumero = false;
        } else if (_pantalla.length < 15) {
          _pantalla += t;
        }
    }
  }

  double get _valor => double.tryParse(_pantalla) ?? 0;

  void _operar() {
    final actual = _valor;
    final acumulado = _acumulado;
    final op = _operador;
    if (acumulado != null && op != null && !_nuevoNumero) {
      final r = switch (op) {
        '+' => acumulado + actual,
        '−' => acumulado - actual,
        '×' => acumulado * actual,
        '÷' => actual == 0 ? double.nan : acumulado / actual,
        _ => actual,
      };
      _pantalla = _formatear(r);
      _acumulado = r.isNaN ? null : r;
    } else {
      _acumulado = actual;
    }
    _nuevoNumero = true;
  }

  static String _formatear(double v) {
    if (v.isNaN || v.isInfinite) return 'Error';
    if (v == v.roundToDouble() && v.abs() < 1e15) {
      return v.toInt().toString();
    }
    var s = v.toStringAsPrecision(10);
    if (s.contains('.') && !s.contains('e')) {
      s = s.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
    }
    return s;
  }
}
