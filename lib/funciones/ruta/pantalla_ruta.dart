import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../servicios/servicios.dart';
import '../../src/rust/api/ubicacion.dart';

/// Compartir la ruta en tiempo real con los contactos.
///
/// Pendiente: mapa (`google_maps_flutter` o `flutter_map`), envío de la
/// posición a los contactos y aviso automático si hay desvío.
class PantallaRuta extends StatefulWidget {
  const PantallaRuta({super.key});

  @override
  State<PantallaRuta> createState() => _PantallaRutaState();
}

class _PantallaRutaState extends State<PantallaRuta> {
  StreamSubscription<PuntoGeo>? _suscripcion;
  PuntoGeo? _ultimo;

  void _alternar() {
    if (_suscripcion != null) {
      _suscripcion!.cancel();
      setState(() => _suscripcion = null);
      return;
    }
    setState(() {
      _suscripcion = Servicios.ubicacion.seguirUbicacion().listen(
        (p) => setState(() => _ultimo = p),
      );
    });
  }

  @override
  void dispose() {
    _suscripcion?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final compartiendo = _suscripcion != null;
    return Scaffold(
      appBar: AppBar(title: const Text('Compartir ruta')),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Placeholder(fallbackHeight: 200), // Aquí irá el mapa.
            const SizedBox(height: 24),
            if (_ultimo != null) SelectableText(enlaceMapa(punto: _ultimo!)),
            const Spacer(),
            FilledButton.icon(
              onPressed: _alternar,
              icon: Icon(compartiendo ? Icons.stop : Icons.share_location),
              label: Text(
                compartiendo ? 'Dejar de compartir' : 'Compartir mi ruta',
              ),
            ),
          ],
        ),
      ),
    );
  }
}
