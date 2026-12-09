import 'package:material_ui/material_ui.dart';

import '../../app/componentes.dart';
import '../../servicios/servicio_permisos.dart';
import '../../servicios/servicios.dart';
import '../../src/rust/api/evidencia.dart';

/// Grabación de evidencia con huella de integridad calculada en Rust.
class PantallaEvidencia extends StatefulWidget {
  const PantallaEvidencia({super.key});

  @override
  State<PantallaEvidencia> createState() => _PantallaEvidenciaState();
}

class _PantallaEvidenciaState extends State<PantallaEvidencia> {
  bool _grabando = false;
  final List<RegistroEvidencia> _registros = [];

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
    // Rust lee el archivo por partes; el contenido no pasa por Dart.
    final registro = await registrarEvidenciaArchivo(
      tipo: TipoEvidencia.audio,
      ruta: ruta,
      creadoMs: DateTime.now().millisecondsSinceEpoch,
    );
    setState(() {
      _grabando = false;
      _registros.insert(0, registro);
    });
  }

  static String _fecha(int ms) {
    final t = DateTime.fromMillisecondsSinceEpoch(ms);
    String dos(int n) => n.toString().padLeft(2, '0');
    return '${dos(t.day)}/${dos(t.month)}/${t.year} · ${dos(t.hour)}:${dos(t.minute)}';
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
      body: _registros.isEmpty
          ? EstadoVacio(
              icono: _grabando ? Icons.graphic_eq : Icons.mic_none_rounded,
              titulo: _grabando ? 'Grabando…' : 'Guarda lo que pasa',
              texto: _grabando
                  ? 'Toca "Detener grabación" cuando termines.'
                  : 'Graba audio como evidencia. Cada archivo queda con una '
                        'huella digital que prueba que nadie lo modificó.',
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 112),
              children: [
                for (final r in _registros)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Card(
                      child: ListTile(
                        contentPadding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                        leading: CircleAvatar(
                          backgroundColor: c.secondaryContainer,
                          foregroundColor: c.onSecondaryContainer,
                          child: const Icon(Icons.graphic_eq),
                        ),
                        title: Text('Audio · ${_fecha(r.creadoMs)}'),
                        subtitle: Text(
                          'SHA-256 ${r.huellaSha256.substring(0, 16)}…',
                          style: texto.bodySmall!.copyWith(
                            fontFamily: 'monospace',
                            letterSpacing: 0.4,
                          ),
                        ),
                        trailing: Icon(
                          Icons.verified_outlined,
                          color: c.tertiary,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}
