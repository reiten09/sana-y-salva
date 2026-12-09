import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../servicios/servicio_alertas.dart';
import '../../servicios/servicio_permisos.dart';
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

  /// Ubicación (y en Android, notificaciones para seguir con la pantalla
  /// apagada), explicando para qué sirve cada una.
  Future<bool> _permisosTrayecto() async {
    final permisos = Servicios.permisos;
    if (!await permisos.asegurar(context, PermisoApp.ubicacion)) return false;
    if (!mounted) return false;
    // Sin notificaciones el trayecto funciona igual con la app abierta.
    await permisos.asegurar(context, PermisoApp.notificaciones);
    return mounted;
  }

  Future<ResultadoEnvio> _iniciar() async {
    if (!await _permisosTrayecto()) return ResultadoEnvio.fallo;
    return ControladorTrayecto.instancia.iniciar();
  }

  Future<void> _compartirPorWhatsApp() async {
    final control = ControladorTrayecto.instancia;
    if (!control.activo && !await _permisosTrayecto()) return;
    setState(() => _ocupado = true);
    final error = await control.compartirPorWhatsApp();
    if (!mounted) return;
    setState(() => _ocupado = false);
    if (error != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error)));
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
    final texto = Theme.of(context).textTheme;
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
                      // Mapas de CARTO (gratis con atribución): los
                      // servidores de OpenStreetMap no admiten apps.
                      urlTemplate: 'https://{s}.basemaps.cartocdn.com/rastertiles/voyager/{z}/{x}/{y}{r}.png',
                      subdomains: const ['a', 'b', 'c', 'd'],
                      retinaMode: RetinaMode.isHighDensity(context),
                      userAgentPackageName: 'cl.sanaysalva.app',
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
                      builder: (_) => const Text('© OpenStreetMap · © CARTO'),
                    ),
                  ],
                ),
              ),
              Container(
                decoration: BoxDecoration(
                  color: colores.surface,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(28),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.08),
                      blurRadius: 16,
                      offset: const Offset(0, -4),
                    ),
                  ],
                ),
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (control.activo) ...[
                      Row(
                        children: [
                          Expanded(
                            child: _Dato(
                              valor: (control.distanciaM / 1000)
                                  .toStringAsFixed(2),
                              unidad: 'km recorridos',
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: _Dato(
                              valor: '${control.avisosEnviados}',
                              unidad: 'avisos enviados',
                            ),
                          ),
                        ],
                      ),
                      if (control.enVivo != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          'Enlace en vivo activo: se apaga al tocar "Llegué bien".',
                          textAlign: TextAlign.center,
                          style: texto.bodySmall,
                        ),
                      ],
                      if (!Servicios.alertas.enviaAutomaticamente) ...[
                        const SizedBox(height: 8),
                        Text(
                          'En iPhone, envía tu ubicación con el botón cuando quieras.',
                          textAlign: TextAlign.center,
                          style: texto.bodySmall,
                        ),
                      ],
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: colores.tertiary,
                          foregroundColor: colores.onTertiary,
                        ),
                        onPressed: _ocupado
                            ? null
                            : () => _ejecutar(control.terminar),
                        icon: const Icon(Icons.check_circle_outline),
                        label: const Text('Llegué bien'),
                      ),
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed: _ocupado
                            ? null
                            : () => _ejecutar(control.enviarAhora),
                        icon: const Icon(Icons.send_outlined),
                        label: const Text('Enviar mi ubicación ahora'),
                      ),
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed: _ocupado ? null : _compartirPorWhatsApp,
                        icon: const Icon(Icons.chat_outlined),
                        label: const Text('Compartir por WhatsApp'),
                      ),
                    ] else ...[
                      Text('¿Vas en camino?', style: texto.headlineSmall),
                      const SizedBox(height: 4),
                      Text(
                        'Tus contactos verán tu recorrido hasta que avises '
                        'que llegaste bien.',
                        style: texto.bodyMedium!.copyWith(
                          color: colores.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: _ocupado ? null : () => _ejecutar(_iniciar),
                        icon: const Icon(Icons.share_location),
                        label: const Text('Compartir mi trayecto'),
                      ),
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed: _ocupado ? null : _compartirPorWhatsApp,
                        icon: const Icon(Icons.chat_outlined),
                        label: const Text('Compartir por WhatsApp'),
                      ),
                    ],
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

/// Un número grande con su unidad, para el resumen del trayecto.
class _Dato extends StatelessWidget {
  const _Dato({required this.valor, required this.unidad});

  final String valor;
  final String unidad;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: tema.colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(valor, style: tema.textTheme.headlineMedium),
          Text(unidad, style: tema.textTheme.bodySmall),
        ],
      ),
    );
  }
}
