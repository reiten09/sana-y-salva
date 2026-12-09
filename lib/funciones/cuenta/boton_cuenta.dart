import 'package:material_ui/material_ui.dart';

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

  @override
  Widget build(BuildContext context) {
    final cuenta = RepositorioCuenta.instancia;
    return PopupMenuButton<void>(
      tooltip: 'Tu cuenta',
      icon: const Icon(Icons.account_circle_outlined),
      itemBuilder: (context) => [
        PopupMenuItem<void>(
          enabled: false,
          child: Text('Usuario: ${cuenta.usuario}'),
        ),
        PopupMenuItem<void>(
          onTap: () => _cerrarSesion(context),
          child: const ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.logout),
            title: Text('Cerrar sesión'),
          ),
        ),
      ],
    );
  }
}
