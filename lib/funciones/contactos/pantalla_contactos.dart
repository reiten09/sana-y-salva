import 'package:material_ui/material_ui.dart';

import 'repositorio_contactos.dart';

/// Lista y alta de contactos de confianza.
class PantallaContactos extends StatelessWidget {
  const PantallaContactos({super.key});

  Future<void> _agregar(BuildContext context) async {
    final nombre = TextEditingController();
    final telefono = TextEditingController();
    final guardar = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Nuevo contacto'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nombre,
              decoration: const InputDecoration(labelText: 'Nombre'),
            ),
            TextField(
              controller: telefono,
              decoration: const InputDecoration(labelText: 'Teléfono'),
              keyboardType: TextInputType.phone,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Guardar'),
          ),
        ],
      ),
    );
    if (guardar != true || !context.mounted) return;
    try {
      await RepositorioContactos.instancia.agregar(
        nombre: nombre.text,
        telefono: telefono.text,
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Contacto no válido: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final repo = RepositorioContactos.instancia;
    return Scaffold(
      appBar: AppBar(title: const Text('Contactos de confianza')),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _agregar(context),
        child: const Icon(Icons.person_add),
      ),
      body: ListenableBuilder(
        listenable: repo,
        builder: (context, _) {
          if (repo.contactos.isEmpty) {
            return const Center(
              child: Text('Agrega a las personas que recibirán tus alertas.'),
            );
          }
          return ListView(
            children: [
              for (final c in repo.contactos)
                ListTile(
                  leading: const Icon(Icons.person),
                  title: Text(c.nombre),
                  subtitle: Text(c.telefono),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => repo.eliminar(c.id),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
