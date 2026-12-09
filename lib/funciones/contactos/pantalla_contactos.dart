import 'package:material_ui/material_ui.dart';

import '../../app/componentes.dart';
import '../../servicios/servicio_permisos.dart';
import '../../servicios/servicios.dart';
import 'pantalla_importar_contactos.dart';
import 'repositorio_contactos.dart';

/// Lista y alta de contactos de confianza.
class PantallaContactos extends StatelessWidget {
  const PantallaContactos({super.key});

  /// Pide el permiso de contactos (explicando para qué) y abre la agenda.
  Future<void> _importar(BuildContext context) async {
    final ok = await Servicios.permisos.asegurar(context, PermisoApp.contactos);
    if (!ok || !context.mounted) return;
    final agregados = await Navigator.of(context).push<int>(
      MaterialPageRoute(builder: (_) => const PantallaImportarContactos()),
    );
    if (agregados == null || !context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          agregados == 0
              ? 'No se agregaron contactos nuevos.'
              : 'Se agregaron $agregados contacto${agregados == 1 ? '' : 's'} de confianza.',
        ),
      ),
    );
  }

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
              textCapitalization: TextCapitalization.words,
            ),
            const SizedBox(height: 12),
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
    final texto = Theme.of(context).textTheme;
    final c = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Contactos de confianza'),
        actions: [
          IconButton(
            tooltip: 'Importar de la agenda',
            icon: const Icon(Icons.contact_phone_outlined),
            onPressed: () => _importar(context),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _agregar(context),
        icon: const Icon(Icons.person_add_alt_1),
        label: const Text('Agregar'),
      ),
      body: ListenableBuilder(
        listenable: repo,
        builder: (context, _) {
          if (repo.contactos.isEmpty) {
            return Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Flexible(
                  child: EstadoVacio(
                    icono: Icons.diversity_1_outlined,
                    titulo: 'Tu red de confianza',
                    texto:
                        'Agrega a las personas que recibirán tus alertas y '
                        'podrán seguir tu trayecto.',
                  ),
                ),
                FilledButton.tonalIcon(
                  onPressed: () => _importar(context),
                  icon: const Icon(Icons.contact_phone_outlined),
                  label: const Text('Elegir de mi agenda'),
                ),
                const SizedBox(height: 96),
              ],
            );
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 112),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 16),
                child: Text(
                  'Recibirán un SMS con tu ubicación cuando actives el SOS.',
                  style: texto.bodyMedium!.copyWith(color: c.onSurfaceVariant),
                ),
              ),
              for (final contacto in repo.contactos)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Card(
                    child: ListTile(
                      contentPadding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
                      leading: AvatarIniciales(nombre: contacto.nombre),
                      title: Text(contacto.nombre),
                      subtitle: Text(contacto.telefono),
                      trailing: IconButton(
                        tooltip: 'Eliminar a ${contacto.nombre}',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () => repo.eliminar(contacto.id),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
