import 'package:material_ui/material_ui.dart';

/// Pantalla vacía con un ícono en un círculo rosa, un título y una
/// explicación breve.
class EstadoVacio extends StatelessWidget {
  const EstadoVacio({
    super.key,
    required this.icono,
    required this.titulo,
    required this.texto,
  });

  final IconData icono;
  final String titulo;
  final String texto;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final c = tema.colorScheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(32, 24, 32, 96),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 96,
              height: 96,
              decoration: BoxDecoration(
                color: c.primaryContainer,
                shape: BoxShape.circle,
              ),
              child: Icon(icono, size: 44, color: c.onPrimaryContainer),
            ),
            const SizedBox(height: 24),
            Text(
              titulo,
              style: tema.textTheme.headlineSmall,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              texto,
              style: tema.textTheme.bodyLarge!.copyWith(
                color: c.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

/// Círculo con las iniciales de un nombre.
class AvatarIniciales extends StatelessWidget {
  const AvatarIniciales({super.key, required this.nombre, this.radio = 24});

  final String nombre;
  final double radio;

  static String iniciales(String nombre) {
    final partes = nombre
        .trim()
        .split(RegExp(r'\s+'))
        .where(
          (p) => p.isNotEmpty && RegExp(r'\p{L}', unicode: true).hasMatch(p[0]),
        )
        .toList();
    if (partes.isEmpty) return '?';
    final primera = partes.first.characters.first;
    final segunda = partes.length > 1 ? partes[1].characters.first : '';
    return (primera + segunda).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return CircleAvatar(
      radius: radio,
      backgroundColor: c.primaryContainer,
      foregroundColor: c.onPrimaryContainer,
      child: Text(
        iniciales(nombre),
        style: TextStyle(
          fontFamily: 'Fraunces',
          fontWeight: FontWeight.w600,
          fontSize: radio * 0.75,
        ),
      ),
    );
  }
}
