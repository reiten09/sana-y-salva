import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/tema.dart';

/// Un número de ayuda de Chile.
class NumeroAyuda {
  const NumeroAyuda({
    required this.numero,
    required this.nombre,
    required this.para,
    required this.icono,
    this.urgente = false,
  });

  final String numero;
  final String nombre;
  final String para;
  final IconData icono;

  /// Emergencias: se muestran en rojo.
  final bool urgente;
}

/// Números de ayuda de Chile, gratuitos desde cualquier teléfono.
///
/// Revisados el 9 de diciembre de 2026 en ChileAtiende:
/// - 1455: ficha 11937 (SernamEG, actualizada el 3 de febrero de 2026),
///   lunes a domingo de 8:00 a 00:00, festivos incluidos.
/// - 149: ficha 28630 (Carabineros, actualizada el 20 de mayo de 2026),
///   24 horas, todos los días.
/// - 133: ficha 139663 (Carabineros).
/// - 131 y 132: numeración de emergencia de Subtel (SAMU y Bomberos).
/// Antes de cada versión conviene volver a revisarlos.
const numerosAyuda = [
  NumeroAyuda(
    numero: '133',
    nombre: 'Carabineros',
    para: 'Emergencias y peligro inmediato. Las 24 horas.',
    icono: Icons.local_police_outlined,
    urgente: true,
  ),
  NumeroAyuda(
    numero: '1455',
    nombre: 'Fono violencia contra la mujer (SernamEG)',
    para:
        'Orientación psicológica y legal si vives o viviste violencia de '
        'género. Todos los días de 8:00 a 00:00, festivos incluidos.',
    icono: Icons.support_agent_outlined,
  ),
  NumeroAyuda(
    numero: '149',
    nombre: 'Fono Familia (Carabineros)',
    para:
        'Violencia intrafamiliar: orientación y, si hace falta, envío de '
        'Carabineros. Confidencial, las 24 horas.',
    icono: Icons.family_restroom_outlined,
  ),
  NumeroAyuda(
    numero: '131',
    nombre: 'SAMU (ambulancia)',
    para: 'Urgencias médicas. Las 24 horas.',
    icono: Icons.local_hospital_outlined,
    urgente: true,
  ),
  NumeroAyuda(
    numero: '132',
    nombre: 'Bomberos',
    para: 'Incendios y rescates. Las 24 horas.',
    icono: Icons.local_fire_department_outlined,
    urgente: true,
  ),
];

/// Abre el marcador del teléfono con el número (la usuaria toca llamar).
Future<bool> llamarA(String numero) =>
    launchUrl(Uri(scheme: 'tel', path: numero));

class PantallaNumerosAyuda extends StatelessWidget {
  const PantallaNumerosAyuda({super.key});

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final c = tema.colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Números de ayuda')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          Text(
            'Llamadas gratuitas desde cualquier teléfono en Chile, aunque no '
            'tengas saldo. Toca un número para marcarlo.',
            style: tema.textTheme.bodyLarge!.copyWith(
              color: c.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 20),
          for (final n in numerosAyuda) ...[
            _TarjetaNumero(numero: n),
            const SizedBox(height: 12),
          ],
          const SizedBox(height: 8),
          Text(
            'Si no puedes hablar, el SOS de la app avisa a tus contactos de '
            'confianza con tu ubicación.',
            style: tema.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

class _TarjetaNumero extends StatelessWidget {
  const _TarjetaNumero({required this.numero});

  final NumeroAyuda numero;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final c = tema.colorScheme;
    final acento = numero.urgente ? colorEmergencia : c.primary;
    return Semantics(
      button: true,
      label: 'Llamar al ${numero.numero.split('').join(' ')}, ${numero.nombre}',
      excludeSemantics: true,
      child: Material(
        color: c.surfaceContainerLow,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => llamarA(numero.numero),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Container(
                  width: 76,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  decoration: BoxDecoration(
                    color: acento,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Text(
                    numero.numero,
                    textAlign: TextAlign.center,
                    style: tema.textTheme.titleLarge!.copyWith(
                      color: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(numero.nombre, style: tema.textTheme.titleMedium),
                      const SizedBox(height: 4),
                      Text(
                        numero.para,
                        style: tema.textTheme.bodyMedium!.copyWith(
                          color: c.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(Icons.call, color: acento),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
