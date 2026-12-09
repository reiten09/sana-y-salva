import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../servicios/servicio_alertas.dart';
import '../../servicios/servicios.dart';
import '../../src/rust/api/ubicacion.dart';
import 'controlador_trayecto.dart';

/// Compartir el trayecto con los contactos de confianza.
class PantallaRuta extends StatefulWidget {
  const PantallaRuta({super.key});

  @override
  State<PantallaRuta> createState() => _PantallaRutaState();
}

class _PantallaRutaState extends State<PantallaRuta> {
  final _mapa = MapController();
  bool _ocupado = false;

  static const _santiago = LatLng(-33.4489, -70.6693);

  LatLng _aLatLng(PuntoGeo p) => LatLng(p.latitud, p.longitud);

  @override
  void initState() {
    super.initState();
    ControladorTrayecto.instancia.addListener(_seguirEnMapa);
  }

  @override
  void dispose() {
    ControladorTrayecto.instancia.removeListener(_seguirEnMapa);
    super.dispose();
  }

  void _seguirEnMapa() {
    final ultimo = ControladorTrayecto.instancia.ultimo;
    if (ultimo == null) return;
    try {
      _mapa.move(_aLatLng(ultimo), _mapa.camera.zoom);
    } catch (_) {
      // El mapa aún no se ha dibujado.
    }
  }

  Future<void> _ejecutar(Future<ResultadoEnvio> Function() accion) async {
    setState(() => _ocupado = true);
    final r = await accion();
    if (!mounted) return;
    setState(() => _ocupado = false);
    final texto = switch (r) {
      ResultadoEnvio.enviado => 'Aviso enviado a tus contactos.',
      ResultadoEnvio.abiertoEnMensajes => 'Toca "Enviar" en Mensajes.',
      ResultadoEnvio.sinDestinatarios =>
        'Ningún contacto tiene activado ver tu ruta.',
      ResultadoEnvio.fallo =>
        ControladorTrayecto.instancia.ultimoError ??
            'No se pudo enviar el aviso.',
    };
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(texto)));
  }

  @override
  Widget build(BuildContext context) {
    final control = ControladorTrayecto.instancia;
    final colores = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Compartir trayecto')),
      body: ListenableBuilder(
        listenable: control,
        builder: (context, _) {
          final puntos = control.recorrido.map(_aLatLng).toList();
          final ultimo = control.ultimo;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: FlutterMap(
                  mapController: _mapa,
                  options: MapOptions(
                    initialCenter: ultimo == null
                        ? _santiago
                        : _aLatLng(ultimo),
                    initialZoom: 16,
                  ),
                  children: [
                    TileLayer(
                      urlTemplate:
                          'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                      userAgentPackageName: 'cl.reiten.app_segura',
                    ),
                    if (puntos.length > 1)
                      PolylineLayer(
                        polylines: [
                          Polyline(
                            points: puntos,
                            strokeWidth: 5,
                            color: colores.primary,
                          ),
                        ],
                      ),
                    if (ultimo != null)
                      MarkerLayer(
                        markers: [
                          Marker(
                            point: _aLatLng(ultimo),
                            child: Icon(
                              Icons.my_location,
                              color: colores.primary,
                              size: 32,
                            ),
                          ),
                        ],
                      ),
                    SimpleAttributionLayer(
                      builder: (_) => const Text('© OpenStreetMap'),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (control.activo) ...[
                      Text(
                        'Recorrido: ${(control.distanciaM / 1000).toStringAsFixed(2)} km'
                        ' · Avisos: ${control.avisosEnviados}',
                        textAlign: TextAlign.center,
                      ),
                      if (!Servicios.alertas.enviaAutomaticamente)
                        const Text(
                          'En iPhone, envía tu ubicación con el botón cuando quieras.',
                          textAlign: TextAlign.center,
                        ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: _ocupado
                            ? null
                            : () => _ejecutar(control.enviarAhora),
                        icon: const Icon(Icons.send),
                        label: const Text('Enviar mi ubicación ahora'),
                      ),
                      const SizedBox(height: 8),
                      FilledButton.icon(
                        onPressed: _ocupado
                            ? null
                            : () => _ejecutar(control.terminar),
                        icon: const Icon(Icons.check_circle),
                        label: const Text('Llegué bien'),
                      ),
                    ] else
                      FilledButton.icon(
                        onPressed: _ocupado
                            ? null
                            : () => _ejecutar(control.iniciar),
                        icon: const Icon(Icons.share_location),
                        label: const Text('Compartir mi trayecto'),
                      ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
