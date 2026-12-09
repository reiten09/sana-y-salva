import 'package:material_ui/material_ui.dart';

import '../acerca/pantalla_acerca.dart';
import '../admin/pantalla_admin.dart';
import '../admin/repositorio_admin.dart';
import '../sugerencias/pantalla_sugerencias.dart';
import 'pantalla_eliminar_cuenta.dart';
import 'repositorio_cuenta.dart';

/// Menú de la cuenta en la barra superior: muestra el usuario y permite
/// cerrar sesión (la próxima vez se pedirá la contraseña).
class BotonCuenta extends StatelessWidget {
  const BotonCuenta({super.key});

  Future<void> _cerrarSesion(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('¿Cerrar sesión?'),
        content: const Text(
          'La próxima vez que abras la app tendrás que escribir tu contraseña. '
          'El botón SOS seguirá funcionando sin iniciar sesión.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Cerrar sesión'),
          ),
        ],
      ),
    );
    if (ok == true) await RepositorioCuenta.instancia.salir();
  }

  Future<void> _cambiarBloqueo(BuildContext context) async {
    final cuenta = RepositorioCuenta.instancia;
    final mensajero = ScaffoldMessenger.of(context);
    final activar = !cuenta.usaBloqueo;
    if (activar && !await cuenta.bloqueoDisponible()) {
      mensajero.showSnackBar(
        const SnackBar(
          content: Text(
            'Configura una huella o un bloqueo de pantalla en tu celular primero.',
          ),
        ),
      );
      return;
    }
    final ok = await cuenta.cambiarBloqueo(activar);
    mensajero.showSnackBar(
      SnackBar(
        content: Text(
          !ok
              ? 'No se pudo verificar. No se cambió nada.'
              : activar
              ? 'Listo: se pedirá tu huella o patrón al abrir la app.'
              : 'Listo: ya no se pedirá la huella al abrir la app.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cuenta = RepositorioCuenta.instancia;
    final admin = RepositorioAdmin.instancia;
    return PopupMenuButton<void>(
      tooltip: 'Tu cuenta',
      // Vuelve a preguntar al servidor: si le quitaron el rol, la próxima vez
      // el menú ya no muestra la sección.
      onOpened: () => admin.comprobar().ignore(),
      icon: const Icon(Icons.account_circle_outlined),
      itemBuilder: (context) => [
        PopupMenuItem<void>(
          enabled: false,
          child: Text('Usuario: ${cuenta.usuario}'),
        ),
        CheckedPopupMenuItem<void>(
          checked: cuenta.usaBloqueo,
          onTap: () => _cambiarBloqueo(context),
          child: const Text('Pedir huella o patrón al abrir'),
        ),
        PopupMenuItem<void>(
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => const PantallaSugerencias(),
            ),
          ),
          child: const ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.rate_review_outlined),
            title: Text('Sugerencias'),
          ),
        ),
        // Solo se ve con el rol de administradora en el servidor (que
        // además lo revisa en cada acción).
        if (admin.esAdmin)
          PopupMenuItem<void>(
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const PantallaAdmin()),
            ),
            child: const ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.admin_panel_settings_outlined),
              title: Text('Administración'),
            ),
          ),
        PopupMenuItem<void>(
          onTap: () => PantallaAcercaDe.abrir(context),
          child: const ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.info_outline),
            title: Text('Acerca de'),
          ),
        ),
        PopupMenuItem<void>(
          onTap: () => _cerrarSesion(context),
          child: const ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.logout),
            title: Text('Cerrar sesión'),
          ),
        ),
        PopupMenuItem<void>(
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => const PantallaEliminarCuenta(),
            ),
          ),
          child: const ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.delete_forever_outlined),
            title: Text('Eliminar cuenta'),
          ),
        ),
      ],
    );
  }
}
