import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../app/componentes.dart';
import '../patrones/canal_botones.dart';
import 'canal_seguridad.dart';

enum EstadoLlamada { inactiva, programada, sonando, enCurso }

/// Llamada falsa: simula una llamada entrante para tener una excusa y
/// salir de una situación incómoda.
///
/// Con la app abierta se ve la pantalla de llamada sobre todo lo demás.
/// En Android, si la app está en segundo plano, suena el timbre del teléfono
/// y aparece una notificación de llamada que abre esa pantalla. En iOS hay
/// que dejar la app abierta: el sistema detiene los temporizadores de las
/// apps en segundo plano.
class LlamadaFalsa extends ChangeNotifier {
  LlamadaFalsa({CanalSeguridad? canal, Stream<EventoBoton>? eventos})
    : _canal = canal ?? CanalSeguridad.instancia,
      _eventosExternos = eventos;

  static final instancia = LlamadaFalsa();

  static const _clNombre = 'llamada.nombre';
  static const nombrePorDefecto = 'Mamá';

  /// Tras este tiempo sin contestar, deja de sonar (como una llamada real).
  static const tiempoMaximoTimbre = Duration(seconds: 45);

  static const retrasos = [
    Duration.zero,
    Duration(seconds: 10),
    Duration(seconds: 30),
    Duration(minutes: 1),
    Duration(minutes: 5),
    Duration(minutes: 15),
  ];

  final CanalSeguridad _canal;
  final Stream<EventoBoton>? _eventosExternos;
  StreamSubscription<EventoBoton>? _suscripcion;

  EstadoLlamada _estado = EstadoLlamada.inactiva;
  String _nombre = nombrePorDefecto;
  DateTime? _suena;
  DateTime? _contestada;
  Timer? _espera;
  Timer? _vibrar;
  Timer? _limite;

  EstadoLlamada get estado => _estado;
  String get nombre => _nombre;

  /// Hora a la que va a sonar (si está programada).
  DateTime? get suena => _suena;

  /// Hora en que se contestó (para el cronómetro).
  DateTime? get contestada => _contestada;

  Future<void> cargar() async {
    final p = await SharedPreferences.getInstance();
    _nombre = p.getString(_clNombre) ?? nombrePorDefecto;
    _suscripcion ??= (_eventosExternos ?? CanalBotones.instancia.eventos)
        .listen((e) {
          // Se tocó la notificación: la pantalla ya está encima.
          if (e is EnlaceAccion && e.ruta.contains('llamada')) {
            notifyListeners();
          }
        });
    notifyListeners();
  }

  Future<void> programar(Duration retraso, {required String nombre}) async {
    cancelar();
    final limpio = nombre.trim().isEmpty ? nombrePorDefecto : nombre.trim();
    _nombre = limpio;
    (await SharedPreferences.getInstance()).setString(_clNombre, limpio);
    if (retraso == Duration.zero) {
      sonar();
      return;
    }
    _estado = EstadoLlamada.programada;
    _suena = DateTime.now().add(retraso);
    _espera = Timer(retraso, sonar);
    notifyListeners();
  }

  void sonar() {
    _espera?.cancel();
    _estado = EstadoLlamada.sonando;
    _suena = null;
    _canal.sonarLlamada(_nombre);
    // Vibración de respaldo (iOS, o si el sistema no deja el timbre).
    _vibrar?.cancel();
    _vibrar = Timer.periodic(
      const Duration(milliseconds: 1500),
      (_) => HapticFeedback.heavyImpact(),
    );
    _limite = Timer(tiempoMaximoTimbre, colgar);
    notifyListeners();
  }

  void contestar() {
    if (_estado != EstadoLlamada.sonando) return;
    _pararTimbre();
    _estado = EstadoLlamada.enCurso;
    _contestada = DateTime.now();
    notifyListeners();
  }

  /// Rechazar, colgar o cancelar la llamada programada.
  void colgar() => cancelar();

  void cancelar() {
    _espera?.cancel();
    _pararTimbre();
    _estado = EstadoLlamada.inactiva;
    _suena = null;
    _contestada = null;
    notifyListeners();
  }

  void _pararTimbre() {
    _vibrar?.cancel();
    _limite?.cancel();
    _canal.pararLlamada();
  }

  @override
  void dispose() {
    _suscripcion?.cancel();
    _espera?.cancel();
    _pararTimbre();
    super.dispose();
  }
}

/// Muestra la pantalla de llamada sobre toda la app (también sobre la
/// calculadora del modo discreto y la pantalla de desbloqueo).
class CapaLlamadaFalsa extends StatelessWidget {
  const CapaLlamadaFalsa({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final llamada = LlamadaFalsa.instancia;
    return ListenableBuilder(
      listenable: llamada,
      child: child,
      builder: (context, child) {
        final visible =
            llamada.estado == EstadoLlamada.sonando ||
            llamada.estado == EstadoLlamada.enCurso;
        return Stack(
          children: [
            child!,
            if (visible)
              Positioned.fill(child: PantallaLlamada(llamada: llamada)),
          ],
        );
      },
    );
  }
}

/// Pantalla de llamada entrante y de llamada en curso.
class PantallaLlamada extends StatefulWidget {
  const PantallaLlamada({super.key, required this.llamada});

  final LlamadaFalsa llamada;

  @override
  State<PantallaLlamada> createState() => _PantallaLlamadaState();
}

class _PantallaLlamadaState extends State<PantallaLlamada> {
  Timer? _cronometro;

  @override
  void initState() {
    super.initState();
    widget.llamada.addListener(_cambio);
    _cronometro = Timer.periodic(const Duration(seconds: 1), (_) {
      if (widget.llamada.estado == EstadoLlamada.enCurso) setState(() {});
    });
  }

  void _cambio() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.llamada.removeListener(_cambio);
    _cronometro?.cancel();
    super.dispose();
  }

  String _duracion() {
    final inicio = widget.llamada.contestada;
    if (inicio == null) return '00:00';
    final d = DateTime.now().difference(inicio);
    final m = d.inMinutes.toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final llamada = widget.llamada;
    final sonando = llamada.estado == EstadoLlamada.sonando;
    const blanco = Colors.white;
    final suave = Colors.white.withValues(alpha: 0.7);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Material(
        child: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF1C2833), Color(0xFF0B1015)],
            ),
          ),
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 48, 24, 40),
              child: Column(
                children: [
                  Text(
                    sonando ? 'Llamada entrante' : _duracion(),
                    style: TextStyle(fontSize: 16, color: suave),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    llamada.nombre,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 38,
                      fontWeight: FontWeight.w400,
                      color: blanco,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text('Celular', style: TextStyle(fontSize: 16, color: suave)),
                  const SizedBox(height: 40),
                  AvatarIniciales(nombre: llamada.nombre, radio: 56),
                  const Spacer(),
                  if (sonando)
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        _BotonRedondo(
                          color: const Color(0xFFE53935),
                          icono: Icons.call_end,
                          texto: 'Rechazar',
                          alTocar: llamada.colgar,
                        ),
                        _BotonRedondo(
                          color: const Color(0xFF43A047),
                          icono: Icons.call,
                          texto: 'Contestar',
                          alTocar: llamada.contestar,
                        ),
                      ],
                    )
                  else ...[
                    // Botones de adorno, como en cualquier llamada.
                    Wrap(
                      spacing: 28,
                      runSpacing: 20,
                      alignment: WrapAlignment.center,
                      children: const [
                        _BotonAdorno(icono: Icons.mic_off, texto: 'Silenciar'),
                        _BotonAdorno(icono: Icons.dialpad, texto: 'Teclado'),
                        _BotonAdorno(icono: Icons.volume_up, texto: 'Altavoz'),
                      ],
                    ),
                    const SizedBox(height: 40),
                    _BotonRedondo(
                      color: const Color(0xFFE53935),
                      icono: Icons.call_end,
                      texto: 'Colgar',
                      alTocar: llamada.colgar,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BotonRedondo extends StatelessWidget {
  const _BotonRedondo({
    required this.color,
    required this.icono,
    required this.texto,
    required this.alTocar,
  });

  final Color color;
  final IconData icono;
  final String texto;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Material(
          color: color,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: alTocar,
            child: SizedBox(
              width: 72,
              height: 72,
              child: Icon(icono, color: Colors.white, size: 32),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(texto, style: const TextStyle(color: Colors.white)),
      ],
    );
  }
}

class _BotonAdorno extends StatelessWidget {
  const _BotonAdorno({required this.icono, required this.texto});

  final IconData icono;
  final String texto;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        CircleAvatar(
          radius: 30,
          backgroundColor: Colors.white.withValues(alpha: 0.12),
          child: Icon(icono, color: Colors.white),
        ),
        const SizedBox(height: 8),
        Text(
          texto,
          style: TextStyle(color: Colors.white.withValues(alpha: 0.8)),
        ),
      ],
    );
  }
}
