import 'package:material_ui/material_ui.dart';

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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Evidencia')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _alternar,
        icon: Icon(_grabando ? Icons.stop : Icons.mic),
        label: Text(_grabando ? 'Detener' : 'Grabar audio'),
      ),
      body: ListView(
        children: [
          for (final r in _registros)
            ListTile(
              leading: const Icon(Icons.audio_file),
              title: Text(
                DateTime.fromMillisecondsSinceEpoch(r.creadoMs).toString(),
              ),
              subtitle: Text('SHA-256: ${r.huellaSha256.substring(0, 16)}…'),
            ),
        ],
      ),
    );
  }
}
