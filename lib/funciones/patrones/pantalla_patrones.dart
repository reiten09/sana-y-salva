import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'ajustes_patrones.dart';
import 'canal_botones.dart';
import 'controlador_patrones.dart';
import 'detector_patrones.dart';

/// Ajustes de los atajos con los botones del teléfono.
///
/// Mientras esta pantalla está abierta los patrones no envían nada: sirve
/// para practicarlos.
class PantallaPatrones extends StatefulWidget {
  const PantallaPatrones({super.key});

  @override
  State<PantallaPatrones> createState() => _PantallaPatronesState();
}

class _PantallaPatronesState extends State<PantallaPatrones> {
  final _ajustes = AjustesPatrones.instancia;
  final _control = ControladorPatrones.instancia;
  String? _detectado;
  int _vecesDetectado = 0;
  bool _cambiandoFondo = false;

  bool get _android => defaultTargetPlatform == TargetPlatform.android;

  @override
  void initState() {
    super.initState();
    _control.modoPrueba = (accion) => setState(() {
      _detectado = accion.titulo;
      _vecesDetectado++;
    });
  }

  @override
  void dispose() {
    _control.modoPrueba = null;
    super.dispose();
  }

  Future<void> _cambiarPatron(AccionBoton accion, Patron? p) async {
    final error = await _ajustes.cambiarPatron(accion, p);
    if (error != null && mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(error)));
    }
  }

  Future<void> _cambiarFondo(bool v) async {
    setState(() => _cambiandoFondo = true);
    final canal = CanalBotones.instancia;
    var ok = true;
    if (v) {
      ok = await canal.iniciarServicio();
    } else {
      await canal.detenerServicio();
    }
    if (ok) await _ajustes.cambiarSegundoPlano(v);
    if (!mounted) return;
    setState(() => _cambiandoFondo = false);
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'No se pudo activar. Revisa que la app tenga permiso de '
            'notificaciones.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final texto = tema.textTheme;
    final c = tema.colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Atajos con botones')),
      body: ListenableBuilder(
        listenable: _ajustes,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(
                _android
                    ? 'Aprieta los botones de volumen rápido, sin mirar la '
                          'pantalla, para pedir ayuda o compartir tu ruta.'
                    : 'En iPhone, Apple no deja que las apps lean los botones '
                          'de volumen. Más abajo te explicamos cómo usar '
                          'Atajos o "Tocar atrás" en su lugar.',
                style: texto.bodyLarge!.copyWith(color: c.onSurfaceVariant),
              ),
            ),
            const SizedBox(height: 16),
            if (_android) ...[
              SwitchListTile(
                title: const Text('Usar atajos con botones'),
                value: _ajustes.activos,
                onChanged: _ajustes.cambiarActivos,
              ),
              _ElegirPatron(
                accion: AccionBoton.sos,
                icono: Icons.sos,
                actual: _ajustes.patronSos,
                habilitado: _ajustes.activos,
                alCambiar: (p) => _cambiarPatron(AccionBoton.sos, p),
              ),
              _ElegirPatron(
                accion: AccionBoton.ruta,
                icono: Icons.route,
                actual: _ajustes.patronRuta,
                habilitado: _ajustes.activos,
                alCambiar: (p) => _cambiarPatron(AccionBoton.ruta, p),
              ),
              const SizedBox(height: 8),
              _Seccion(
                'Pulsaciones rápidas: menos de un segundo entre una y '
                'otra. Mantener el botón apretado para cambiar el volumen '
                'no cuenta.',
              ),
              const Divider(height: 32),
            ],
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text('Tiempo para cancelar', style: texto.titleMedium),
            ),
            const SizedBox(height: 4),
            _Seccion(
              'Antes de enviar, el teléfono vibra y te da unos segundos para '
              'cancelar si fue sin querer. Con 0 s se envía al instante.',
            ),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: SegmentedButton<int>(
                segments: [
                  for (final s in AjustesPatrones.opcionesCuenta)
                    ButtonSegment(value: s, label: Text('$s s')),
                ],
                selected: {_ajustes.cuentaAtras},
                onSelectionChanged: (v) => _ajustes.cambiarCuentaAtras(v.first),
              ),
            ),
            if (_android) ...[
              const Divider(height: 32),
              SwitchListTile(
                title: const Text('Funcionar con la pantalla apagada'),
                subtitle: const Text(
                  'Deja una notificación fija de Sana y Salva. Si escuchas '
                  'música, puede que esa app reciba los botones en vez de '
                  'esta. Algunos teléfonos (Xiaomi, Huawei) pueden cerrar la '
                  'app para ahorrar batería: en ese caso quítale el ahorro de '
                  'batería.',
                ),
                isThreeLine: true,
                value: _ajustes.segundoPlano,
                onChanged: _cambiandoFondo || !_ajustes.activos
                    ? null
                    : _cambiarFondo,
              ),
              const Divider(height: 32),
              _Prueba(detectado: _detectado, veces: _vecesDetectado),
              const SizedBox(height: 16),
              _Seccion(
                'Además, Android trae "Emergencia SOS" (apretar 5 veces el '
                'botón de encendido). Puedes activarlo en Ajustes > Seguridad '
                'y emergencia; funciona aparte de esta app.',
              ),
            ] else ...[
              const Divider(height: 32),
              const _AyudaIos(),
            ],
          ],
        ),
      ),
    );
  }
}

class _Seccion extends StatelessWidget {
  const _Seccion(this.texto);
  final String texto;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Text(
        texto,
        style: t.textTheme.bodyMedium!.copyWith(
          color: t.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _ElegirPatron extends StatelessWidget {
  const _ElegirPatron({
    required this.accion,
    required this.icono,
    required this.actual,
    required this.habilitado,
    required this.alCambiar,
  });

  final AccionBoton accion;
  final IconData icono;
  final Patron? actual;
  final bool habilitado;
  final ValueChanged<Patron?> alCambiar;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      enabled: habilitado,
      leading: Icon(icono),
      title: Text(accion.titulo),
      subtitle: Text(actual?.nombre ?? 'Desactivado'),
      trailing: const Icon(Icons.expand_more),
      onTap: () async {
        final elegido = await showModalBottomSheet<String>(
          context: context,
          showDragHandle: true,
          builder: (context) => SafeArea(
            child: RadioGroup<String>(
              groupValue: actual?.id ?? '',
              onChanged: (v) => Navigator.pop(context, v),
              child: ListView(
                shrinkWrap: true,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                    child: Text(
                      accion.titulo,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  for (final p in patronesDisponibles)
                    RadioListTile<String>(value: p.id, title: Text(p.nombre)),
                  const RadioListTile<String>(
                    value: '',
                    title: Text('Desactivado'),
                  ),
                ],
              ),
            ),
          ),
        );
        if (elegido != null) alCambiar(patronPorId(elegido));
      },
    );
  }
}

class _Prueba extends StatelessWidget {
  const _Prueba({required this.detectado, required this.veces});

  final String? detectado;
  final int veces;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final c = t.colorScheme;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 8),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: detectado == null ? c.surfaceContainerLow : c.primaryContainer,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        children: [
          Icon(
            Icons.touch_app_outlined,
            color: detectado == null
                ? c.onSurfaceVariant
                : c.onPrimaryContainer,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Semantics(
              liveRegion: true,
              child: Text(
                detectado == null
                    ? 'Practica aquí: mientras estés en esta pantalla, los '
                          'patrones no envían nada.'
                    : 'Reconocido: $detectado ($veces). En esta pantalla no '
                          'se envía nada.',
                style: t.textTheme.bodyMedium!.copyWith(
                  color: detectado == null
                      ? c.onSurfaceVariant
                      : c.onPrimaryContainer,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AyudaIos extends StatelessWidget {
  const _AyudaIos();

  @override
  Widget build(BuildContext context) {
    final texto = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('En iPhone: Atajos y "Tocar atrás"', style: texto.titleMedium),
          const SizedBox(height: 8),
          const Text(
            '1. Abre la app Atajos y crea un atajo nuevo con la acción '
            '"Abrir URL".\n'
            '2. Escribe sanaysalva://app/sos (o sanaysalva://app/ruta para '
            'compartir la ruta).\n'
            '3. Ve a Ajustes > Accesibilidad > Tocar > Tocar atrás, elige '
            '"Tocar dos veces" o "Tocar tres veces" y selecciona tu atajo.\n\n'
            'Así, golpear la parte de atrás del iPhone abre Sana y Salva y '
            'empieza la cuenta atrás. También puedes pedírselo a Siri con el '
            'nombre del atajo.',
          ),
        ],
      ),
    );
  }
}
