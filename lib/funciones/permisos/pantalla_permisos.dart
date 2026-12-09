import 'package:material_ui/material_ui.dart';

import '../../servicios/servicio_permisos.dart';
import '../../servicios/servicios.dart';

/// Lista de permisos con su explicación y un botón para activarlos.
///
/// Se muestra una vez al empezar (para que el SOS no tenga que pedir nada en
/// plena emergencia) y se puede volver a abrir cuando se quiera.
class PantallaPermisos extends StatefulWidget {
  const PantallaPermisos({super.key, this.primeraVez = false});

  final bool primeraVez;

  /// La abre una sola vez, la primera vez que se entra a la app.
  static Future<void> mostrarSiHaceFalta(BuildContext context) async {
    final permisos = Servicios.permisos;
    if (await permisos.yaRevisados()) return;
    var faltan = false;
    for (final p in PermisoApp.values) {
      if (await permisos.estado(p) != EstadoPermiso.concedido) faltan = true;
    }
    await permisos.marcarRevisados();
    if (!faltan || !context.mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => const PantallaPermisos(primeraVez: true),
      ),
    );
  }

  @override
  State<PantallaPermisos> createState() => _PantallaPermisosState();
}

class _PantallaPermisosState extends State<PantallaPermisos>
    with WidgetsBindingObserver {
  final Map<PermisoApp, EstadoPermiso> _estados = {};

  List<PermisoApp> get _permisos =>
      PermisoApp.values.where((p) => p.aplica).toList();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refrescar();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Al volver de los ajustes del teléfono, actualiza la lista.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refrescar();
  }

  Future<void> _refrescar() async {
    for (final p in _permisos) {
      _estados[p] = await Servicios.permisos.estado(p);
    }
    if (mounted) setState(() {});
  }

  Future<void> _activar(PermisoApp p) async {
    final permisos = Servicios.permisos;
    if (_estados[p] == EstadoPermiso.bloqueado) {
      await permisos.abrirAjustes();
      return;
    }
    _estados[p] = await permisos.pedir(p);
    if (mounted) setState(() {});
  }

  Future<void> _activarTodos() async {
    for (final p in _permisos) {
      if (_estados[p] == EstadoPermiso.pendiente) await _activar(p);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pendientes = _permisos.any(
      (p) => _estados[p] == EstadoPermiso.pendiente,
    );
    return Scaffold(
      appBar: AppBar(title: const Text('Permisos')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            widget.primeraVez
                ? 'Para que Sana y Salva te ayude en una emergencia, actívalos '
                      'ahora. Así el botón SOS no tendrá que pedir nada cuando '
                      'más lo necesites.'
                : 'Puedes cambiarlos cuando quieras.',
          ),
          const SizedBox(height: 8),
          for (final p in _permisos)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(p.icono),
              title: Text(p.titulo),
              subtitle: Text(p.explicacion),
              isThreeLine: true,
              trailing: switch (_estados[p]) {
                EstadoPermiso.concedido => const Icon(Icons.check_circle),
                EstadoPermiso.bloqueado => TextButton(
                  onPressed: () => _activar(p),
                  child: const Text('Ajustes'),
                ),
                EstadoPermiso.pendiente => TextButton(
                  onPressed: () => _activar(p),
                  child: const Text('Activar'),
                ),
                null => const SizedBox.shrink(),
              },
            ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: pendientes
              ? FilledButton(
                  onPressed: _activarTodos,
                  child: const Text('Activar todos'),
                )
              : FilledButton(
                  onPressed: () => Navigator.maybePop(context),
                  child: const Text('Listo'),
                ),
        ),
      ),
    );
  }
}
