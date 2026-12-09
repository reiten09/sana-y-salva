import 'package:material_ui/material_ui.dart';

import '../../app/componentes.dart';
import '../../servicios/servicio_permisos.dart';
import '../../servicios/servicios.dart';
import '../../src/rust/api/evidencia.dart';
import 'envio_evidencia.dart';
import 'repositorio_evidencia.dart';

/// Grabación de evidencia con huella de integridad calculada en Rust, y envío
/// del audio por WhatsApp o a los contactos de confianza.
class PantallaEvidencia extends StatefulWidget {
  const PantallaEvidencia({super.key});

  @override
  State<PantallaEvidencia> createState() => _PantallaEvidenciaState();
}

class _PantallaEvidenciaState extends State<PantallaEvidencia> {
  bool _grabando = false;
  final _repo = RepositorioEvidencia.instancia;

  @override
  void initState() {
    super.initState();
    _repo.cargar();
  }

  Future<void> _alternar() async {
    if (!_grabando) {
      if (!await Servicios.permisos.asegurar(context, PermisoApp.microfono)) {
        return;
      }
      await Servicios.grabacion.iniciar();
      setState(() => _grabando = true);
      return;
    }
    final ruta = await Servicios.grabacion.detener();
    setState(() => _grabando = false);
    // Rust lee el archivo por partes; el contenido no pasa por Dart.
    final registro = await registrarEvidenciaArchivo(
      tipo: TipoEvidencia.audio,
      ruta: ruta,
      creadoMs: DateTime.now().millisecondsSinceEpoch,
    );
    final evidencia = EvidenciaGuardada(
      ruta: ruta,
      huellaSha256: registro.huellaSha256,
      tamanoBytes: registro.tamanoBytes.toInt(),
      creadoMs: registro.creadoMs.toInt(),
    );
    await _repo.agregar(evidencia);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('Audio guardado con su huella digital.'),
        action: SnackBarAction(
          label: 'Enviar',
          onPressed: () => mostrarOpcionesEnvio(context, evidencia),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final texto = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Evidencia')),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _alternar,
        backgroundColor: _grabando ? c.error : null,
        foregroundColor: _grabando ? c.onError : null,
        icon: Icon(_grabando ? Icons.stop_rounded : Icons.mic_none_rounded),
        label: Text(_grabando ? 'Detener grabación' : 'Grabar audio'),
      ),
      body: ListenableBuilder(
        listenable: _repo,
        builder: (context, _) {
          final registros = _repo.evidencias;
          if (registros.isEmpty) {
            return EstadoVacio(
              icono: _grabando ? Icons.graphic_eq : Icons.mic_none_rounded,
              titulo: _grabando ? 'Grabando…' : 'Guarda lo que pasa',
              texto: _grabando
                  ? 'Toca "Detener grabación" cuando termines.'
                  : 'Graba audio como evidencia. Cada archivo queda con una '
                        'huella digital que prueba que nadie lo modificó, y '
                        'puedes enviarlo por WhatsApp o a tus contactos.',
            );
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 112),
            children: [
              if (_grabando)
                const Padding(
                  padding: EdgeInsets.only(bottom: 10),
                  child: LinearProgressIndicator(),
                ),
              for (final r in registros)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Card(
                    child: ListTile(
                      contentPadding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
                      onTap: () => mostrarOpcionesEnvio(context, r),
                      leading: CircleAvatar(
                        backgroundColor: c.secondaryContainer,
                        foregroundColor: c.onSecondaryContainer,
                        child: const Icon(Icons.graphic_eq),
                      ),
                      title: Text('Audio · ${fechaEvidencia(r.creadoMs)}'),
                      subtitle: Row(
                        children: [
                          Icon(
                            Icons.verified_outlined,
                            size: 14,
                            color: c.tertiary,
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              'SHA-256 ${r.huellaSha256.substring(0, 16)}…',
                              overflow: TextOverflow.ellipsis,
                              style: texto.bodySmall!.copyWith(
                                fontFamily: 'monospace',
                                letterSpacing: 0.4,
                              ),
                            ),
                          ),
                        ],
                      ),
                      trailing: IconButton(
                        tooltip: 'Enviar',
                        icon: const Icon(Icons.send_rounded),
                        onPressed: () => mostrarOpcionesEnvio(context, r),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
