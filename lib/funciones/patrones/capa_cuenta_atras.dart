import 'package:material_ui/material_ui.dart';

import '../../app/tema.dart';
import 'controlador_patrones.dart';
import 'detector_patrones.dart';

/// Tarjeta sobre toda la app mientras corre la cuenta atrás de un atajo:
/// deja cancelar (si fue sin querer) o enviar al tiro.
class CapaCuentaAtras extends StatelessWidget {
  const CapaCuentaAtras({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final control = ControladorPatrones.instancia;
    return ListenableBuilder(
      listenable: control,
      child: child,
      builder: (context, child) {
        final accion = control.pendiente;
        return Stack(
          children: [
            child!,
            if (accion != null)
              Positioned.fill(
                child: _Tarjeta(accion: accion, restante: control.restante),
              ),
          ],
        );
      },
    );
  }
}

class _Tarjeta extends StatelessWidget {
  const _Tarjeta({required this.accion, required this.restante});

  final AccionBoton accion;
  final int restante;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final texto = tema.textTheme;
    final c = tema.colorScheme;
    final control = ControladorPatrones.instancia;
    final esSos = accion == AccionBoton.sos;
    return Material(
      color: Colors.black54,
      child: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 28, 24, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      esSos ? Icons.sos : Icons.route,
                      size: 48,
                      color: esSos ? colorEmergencia : c.primary,
                    ),
                    const SizedBox(height: 12),
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        esSos
                            ? 'Enviando SOS en $restante s'
                            : 'Compartiendo tu ruta en $restante s',
                        style: texto.headlineSmall,
                        textAlign: TextAlign.center,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      control.motivo == null
                          ? 'Lo activaste con los botones del teléfono.'
                          : '${control.motivo}.',
                      style: texto.bodyMedium!.copyWith(
                        color: c.onSurfaceVariant,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 24),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: control.ejecutarAhora,
                        style: esSos
                            ? FilledButton.styleFrom(
                                backgroundColor: colorEmergencia,
                                foregroundColor: Colors.white,
                              )
                            : null,
                        child: Text(esSos ? 'Enviar ahora' : 'Compartir ahora'),
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton(
                        onPressed: control.cancelar,
                        child: Text(
                          control.motivo == null
                              ? 'Cancelar, fue sin querer'
                              : 'Cancelar, estoy bien',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
