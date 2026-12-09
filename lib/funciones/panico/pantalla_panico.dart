import 'package:material_ui/material_ui.dart';

import '../../app/tema.dart';
import '../../servicios/servicios.dart';
import '../../src/rust/api/sos.dart';
import '../contactos/repositorio_contactos.dart';

/// Botón de pánico: mantener presionado para enviar la alerta.
class PantallaPanico extends StatefulWidget {
  const PantallaPanico({super.key});

  @override
  State<PantallaPanico> createState() => _PantallaPanicoState();
}

class _PantallaPanicoState extends State<PantallaPanico> {
  String? _estado;

  Future<void> _activarSos() async {
    final ubicacion = await Servicios.ubicacion.ubicacionActual();
    final alerta = crearAlertaSos(
      nombreUsuaria: 'Usuaria', // Pendiente: tomar del perfil.
      ubicacion: ubicacion,
      contactos: RepositorioContactos.instancia.contactos,
    );
    await Servicios.alertas.enviar(alerta);
    setState(() {
      _estado = alerta.destinatarios.isEmpty
          ? 'Alerta creada, pero no tienes contactos de confianza.'
          : 'Alerta enviada a ${alerta.destinatarios.length} contacto(s).';
    });
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Mantén presionado para pedir ayuda',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 32),
          GestureDetector(
            onLongPress: _activarSos,
            child: Container(
              width: 200,
              height: 200,
              decoration: const BoxDecoration(
                color: colorEmergencia,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: const Text(
                'SOS',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 48,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
          if (_estado != null) ...[
            const SizedBox(height: 24),
            Text(_estado!, textAlign: TextAlign.center),
          ],
        ],
      ),
    );
  }
}
