import 'package:material_ui/material_ui.dart';

import '../../app/tema.dart';

/// Botón SOS grande y circular.
///
/// Rojo carmesí con texto blanco (contraste 6,9:1), 232 px de diámetro y
/// dos halos que laten despacio para que se reconozca de inmediato. El
/// latido se apaga si el teléfono tiene activado "quitar animaciones".
/// Al mantenerlo presionado llama a [alActivar]; TalkBack lo anuncia como
/// botón y permite activarlo con su gesto de pulsación larga.
class BotonSos extends StatefulWidget {
  const BotonSos({super.key, required this.enviando, required this.alActivar});

  final bool enviando;
  final VoidCallback alActivar;

  static const double diametro = 232;

  @override
  State<BotonSos> createState() => _BotonSosState();
}

class _BotonSosState extends State<BotonSos>
    with SingleTickerProviderStateMixin {
  late final AnimationController _latido = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );
  bool _presionado = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final sinAnimaciones = MediaQuery.disableAnimationsOf(context);
    if (sinAnimaciones) {
      _latido.stop();
      _latido.value = 0;
    } else if (!_latido.isAnimating) {
      _latido.repeat();
    }
  }

  @override
  void dispose() {
    _latido.dispose();
    super.dispose();
  }

  void _presionar(bool v) {
    if (_presionado != v) setState(() => _presionado = v);
  }

  @override
  Widget build(BuildContext context) {
    const d = BotonSos.diametro;
    final enviando = widget.enviando;
    return Semantics(
      button: true,
      label: 'SOS. Mantén presionado para enviar una alerta a tus contactos',
      onLongPressHint: 'enviar alerta',
      excludeSemantics: true,
      child: GestureDetector(
        onLongPress: enviando ? null : widget.alActivar,
        onTapDown: (_) => _presionar(true),
        onTapUp: (_) => _presionar(false),
        onTapCancel: () => _presionar(false),
        onLongPressEnd: (_) => _presionar(false),
        child: SizedBox.square(
          dimension: d + 72,
          child: Stack(
            alignment: Alignment.center,
            children: [
              // Halos que laten.
              AnimatedBuilder(
                animation: _latido,
                builder: (context, _) => Stack(
                  alignment: Alignment.center,
                  children: [
                    for (final desfase in const [0.0, 0.5])
                      _Halo(t: (_latido.value + desfase) % 1, diametro: d),
                  ],
                ),
              ),
              AnimatedScale(
                scale: _presionado ? 0.95 : 1,
                duration: const Duration(milliseconds: 160),
                curve: Curves.easeOut,
                child: Container(
                  width: d,
                  height: d,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const RadialGradient(
                      center: Alignment(-0.3, -0.4),
                      radius: 0.95,
                      colors: [Color(0xFFE5293F), colorEmergencia],
                    ),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.9),
                      width: 6,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: colorEmergenciaProfundo.withValues(alpha: 0.45),
                        blurRadius: 28,
                        offset: const Offset(0, 12),
                      ),
                    ],
                  ),
                  alignment: Alignment.center,
                  child: enviando
                      ? const SizedBox.square(
                          dimension: 56,
                          child: CircularProgressIndicator(
                            color: Colors.white,
                            strokeWidth: 5,
                          ),
                        )
                      : Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text(
                              'SOS',
                              style: TextStyle(
                                fontFamily: fuenteTexto,
                                color: Colors.white,
                                fontSize: 64,
                                height: 1,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 4,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'MANTÉN PRESIONADO',
                              style: TextStyle(
                                fontFamily: fuenteTexto,
                                color: Colors.white.withValues(alpha: 0.92),
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1.6,
                              ),
                            ),
                          ],
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Halo extends StatelessWidget {
  const _Halo({required this.t, required this.diametro});

  final double t;
  final double diametro;

  @override
  Widget build(BuildContext context) {
    final tam = diametro * (1 + 0.3 * t);
    return IgnorePointer(
      child: Container(
        width: tam,
        height: tam,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: colorEmergencia.withValues(alpha: 0.16 * (1 - t)),
        ),
      ),
    );
  }
}
