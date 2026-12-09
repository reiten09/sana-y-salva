import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../seguridad/numeros_ayuda.dart';

/// Enlaces públicos del proyecto.
const urlRepositorio = 'https://github.com/reiten09/sana-y-salva';
const urlPrivacidad = 'https://reiten09.github.io/sana-y-salva-web/privacidad/';
const correoContacto = 'reiitenn@gmail.com';

/// "Acerca de": qué es la app, que es de código abierto, cómo se cuida la
/// privacidad, versión, contacto y licencias.
///
/// Se puede abrir sin iniciar sesión (desde crear cuenta / iniciar sesión)
/// y desde el menú de la cuenta.
class PantallaAcercaDe extends StatelessWidget {
  const PantallaAcercaDe({super.key});

  static Future<void> abrir(BuildContext context) => Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => const PantallaAcercaDe()),
  );

  Future<void> _abrirEnlace(BuildContext context, Uri uri) async {
    final mensajero = ScaffoldMessenger.of(context);
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication)
        .catchError((_) => false);
    if (!ok) {
      mensajero.showSnackBar(
        SnackBar(content: Text('No se pudo abrir ${uri.toString()}')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final texto = Theme.of(context).textTheme;
    final c = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Acerca de')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
          children: [
            Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: Image.asset(
                    'assets/branding/play_store_512.png',
                    width: 64,
                    height: 64,
                    excludeFromSemantics: true,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Sana y Salva', style: texto.headlineSmall),
                      const _Version(),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Text(
              'Una app de seguridad personal para mujeres en Chile. Te ayuda a '
              'pedir ayuda rápido (botón SOS y atajos con los botones de '
              'volumen), a compartir tu ruta con personas de confianza, a '
              'hablar con ellas por mensajes cifrados y a guardar evidencia '
              'de audio.',
              style: texto.bodyLarge,
            ),
            const _Seccion(
              icono: Icons.code,
              titulo: 'Código abierto',
              cuerpo:
                  'Sana y Salva es un proyecto de código abierto: todo el '
                  'código de la app y del servidor está publicado en GitHub. '
                  'Cualquier persona puede revisar cómo funciona, comprobar '
                  'que hace lo que dice, avisar de errores o proponer mejoras.\n\n'
                  'Se publica con la licencia GPL-3.0: puedes usarla, '
                  'estudiarla, modificarla y compartirla, siempre que las '
                  'versiones modificadas también sean libres y de código '
                  'abierto.',
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                icon: const Icon(Icons.open_in_new),
                label: const Text('Ver el código en GitHub'),
                onPressed: () => _abrirEnlace(context, Uri.parse(urlRepositorio)),
              ),
            ),
            const _Seccion(
              icono: Icons.lock_outline,
              titulo: 'Tu privacidad',
              cuerpo:
                  'Tus mensajes van cifrados de extremo a extremo: las claves '
                  'solo existen en los teléfonos, así que ni el servidor ni el '
                  'equipo de Sana y Salva pueden leerlos.\n\n'
                  'Las administradoras no pueden leer mensajes, escuchar tu '
                  'evidencia ni ver tus contactos, trayectos o ubicaciones. '
                  'Cada acción del equipo queda registrada y nadie puede '
                  'borrarla.\n\n'
                  'Tu cuenta no pide correo ni teléfono: solo un usuario, una '
                  'contraseña y 6 palabras para recuperarla. Tu ubicación solo '
                  'sale de tu teléfono cuando la app avisa a tus contactos '
                  '(SOS, ruta compartida o "Avísame si no llego"), y las '
                  'posiciones de una ruta se borran al terminar.',
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                icon: const Icon(Icons.policy_outlined),
                label: const Text('Política de privacidad'),
                onPressed: () => _abrirEnlace(context, Uri.parse(urlPrivacidad)),
              ),
            ),
            _Seccion(
              icono: Icons.health_and_safety_outlined,
              titulo: 'No reemplaza a los servicios de emergencia',
              cuerpo:
                  'La app avisa a tus contactos, pero no llama sola a '
                  'Carabineros. Si estás en peligro, llama al 133. Si vives '
                  'violencia, el 1455 te orienta gratis todos los días.',
              colorIcono: c.error,
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                icon: const Icon(Icons.phone_outlined),
                label: const Text('Números de ayuda'),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const PantallaNumerosAyuda(),
                  ),
                ),
              ),
            ),
            const _Seccion(
              icono: Icons.mail_outline,
              titulo: 'Contacto',
              cuerpo:
                  'Dudas, problemas de seguridad o ganas de colaborar: '
                  'escríbenos. También puedes dejar ideas en Sugerencias, '
                  'dentro del menú de tu cuenta.',
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                icon: const Icon(Icons.alternate_email),
                label: const Text(correoContacto),
                onPressed: () => _abrirEnlace(
                  context,
                  Uri(
                    scheme: 'mailto',
                    path: correoContacto,
                    query: 'subject=Sana%20y%20Salva',
                  ),
                ),
              ),
            ),
            const SizedBox(height: 28),
            const Divider(),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.description_outlined),
              title: const Text('Licencias de código abierto'),
              subtitle: const Text(
                'Las bibliotecas y tipografías que usa la app',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => showLicensePage(
                context: context,
                applicationName: 'Sana y Salva',
                applicationIcon: Padding(
                  padding: const EdgeInsets.all(12),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.asset(
                      'assets/branding/play_store_512.png',
                      width: 48,
                      height: 48,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Hecho en Chile con cariño, para que todas lleguemos sanas y '
              'salvas.',
              style: texto.bodySmall!.copyWith(color: c.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

class _Version extends StatelessWidget {
  const _Version();

  @override
  Widget build(BuildContext context) {
    final estilo = Theme.of(context).textTheme.bodyMedium!.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    return FutureBuilder<PackageInfo>(
      future: PackageInfo.fromPlatform(),
      builder: (context, info) {
        final p = info.data;
        return Text(
          p == null ? 'Versión' : 'Versión ${p.version} (${p.buildNumber})',
          style: estilo,
        );
      },
    );
  }
}

class _Seccion extends StatelessWidget {
  const _Seccion({
    required this.icono,
    required this.titulo,
    required this.cuerpo,
    this.colorIcono,
  });

  final IconData icono;
  final String titulo;
  final String cuerpo;
  final Color? colorIcono;

  @override
  Widget build(BuildContext context) {
    final texto = Theme.of(context).textTheme;
    final c = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 28, bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icono, color: colorIcono ?? c.primary),
              const SizedBox(width: 10),
              Expanded(child: Text(titulo, style: texto.titleLarge)),
            ],
          ),
          const SizedBox(height: 8),
          Text(cuerpo, style: texto.bodyMedium),
        ],
      ),
    );
  }
}
