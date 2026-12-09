import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../servicios/servicio_alertas.dart';
import '../../servicios/servicios.dart';
import '../contactos/repositorio_contactos.dart';
import '../perfil/repositorio_perfil.dart';
import 'repositorio_evidencia.dart';

String fechaEvidencia(int ms) {
  final t = DateTime.fromMillisecondsSinceEpoch(ms);
  String dos(int n) => n.toString().padLeft(2, '0');
  return '${dos(t.day)}/${dos(t.month)}/${t.year} · ${dos(t.hour)}:${dos(t.minute)}';
}

String _quien() {
  final n = RepositorioPerfil.instancia.nombre.trim();
  return n.isEmpty ? '' : ' de $n';
}

/// Texto que acompaña al audio: fecha y huella para poder verificarlo.
String textoEvidencia(EvidenciaGuardada e, {String? enlace}) {
  final b = StringBuffer()
    ..writeln(
      'Sana y Salva: audio de evidencia${_quien()}, '
      'grabado el ${fechaEvidencia(e.creadoMs)}.',
    );
  if (enlace != null) {
    b.writeln('Escúchalo aquí (el enlace vence en 7 días): $enlace');
  }
  b.write(
    'Huella SHA-256 (prueba que el audio no fue modificado): '
    '${e.huellaSha256}',
  );
  return b.toString();
}

/// Abre el menú de compartir del teléfono con el archivo de audio: ahí
/// aparece WhatsApp (y Telegram, correo, etc.) y la usuaria elige el chat.
Future<void> compartirAudio(BuildContext context, EvidenciaGuardada e) async {
  final caja = context.findRenderObject() as RenderBox?;
  await SharePlus.instance.share(
    ShareParams(
      files: [XFile(e.ruta, mimeType: 'audio/mp4')],
      text: textoEvidencia(e),
      subject: 'Audio de evidencia · ${fechaEvidencia(e.creadoMs)}',
      // iPad necesita saber desde dónde se abre el menú.
      sharePositionOrigin: caja == null
          ? null
          : caja.localToGlobal(Offset.zero) & caja.size,
    ),
  );
}

/// Sube el audio, crea un enlace que vence en 7 días y lo manda por SMS a
/// todos los contactos de confianza (en Android sale solo). Si no se puede
/// subir, ofrece mandar el archivo por WhatsApp.
Future<void> enviarAContactos(BuildContext context, EvidenciaGuardada e) async {
  await RepositorioContactos.instancia.listo;
  final numeros = [
    for (final c in RepositorioContactos.instancia.contactos) c.telefono,
  ];
  if (!context.mounted) return;
  final avisos = ScaffoldMessenger.of(context);
  if (numeros.isEmpty) {
    avisos.showSnackBar(
      const SnackBar(
        content: Text(
          'No tienes contactos de confianza. Agrégalos en la pestaña Contactos.',
        ),
      ),
    );
    return;
  }

  final navegador = Navigator.of(context, rootNavigator: true);
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const AlertDialog(
      content: Row(
        children: [
          CircularProgressIndicator(),
          SizedBox(width: 20),
          Expanded(child: Text('Subiendo el audio…')),
        ],
      ),
    ),
  );

  String? mensaje;
  String? error;
  try {
    final enlace = await Servicios.evidencia.subir(e.ruta, e.huellaSha256);
    mensaje = textoEvidencia(e, enlace: enlace.url);
  } catch (err) {
    error = err.toString();
  }
  navegador.pop();
  if (!context.mounted) return;

  if (mensaje == null) {
    final usarWhatsApp = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('No se pudo crear el enlace'),
        content: Text(
          '$error\n\nPuedes mandar el archivo de audio directamente por '
          'WhatsApp y elegir a tus contactos ahí.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Enviar por WhatsApp'),
          ),
        ],
      ),
    );
    if (usarWhatsApp == true && context.mounted) {
      await compartirAudio(context, e);
    }
    return;
  }

  final resultado = await Servicios.alertas.enviarMensaje(mensaje, numeros);
  if (!context.mounted) return;
  final n = numeros.length;
  avisos.showSnackBar(
    SnackBar(
      duration: const Duration(seconds: 8),
      content: Text(switch (resultado) {
        ResultadoEnvio.enviado =>
          'Enlace al audio enviado por SMS a $n '
              '${n == 1 ? 'contacto' : 'contactos'}.',
        ResultadoEnvio.abiertoEnMensajes => 'Toca "Enviar" en Mensajes.',
        ResultadoEnvio.sinDestinatarios => 'No tienes contactos de confianza.',
        ResultadoEnvio.fallo => 'No se pudo enviar el SMS.',
      }),
      action: SnackBarAction(
        label: 'WhatsApp',
        onPressed: () => abrirWhatsApp(mensaje!),
      ),
    ),
  );
}

/// Opciones de envío de un audio.
Future<void> mostrarOpcionesEnvio(BuildContext context, EvidenciaGuardada e) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (ctx) {
      final tema = Theme.of(ctx);
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                child: Text(
                  'Enviar audio del ${fechaEvidencia(e.creadoMs)}',
                  style: tema.textTheme.titleMedium,
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: SelectableText(
                  'SHA-256 ${e.huellaSha256}',
                  style: tema.textTheme.bodySmall!.copyWith(
                    fontFamily: 'monospace',
                    color: tema.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.share_outlined),
                title: const Text('Enviar por WhatsApp u otra app'),
                subtitle: const Text(
                  'Manda el archivo de audio; tú eliges el chat.',
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  compartirAudio(context, e);
                },
              ),
              ListTile(
                leading: const Icon(Icons.people_outline),
                title: const Text('Enviar a mis contactos de confianza'),
                subtitle: const Text(
                  'Les llega un SMS con un enlace al audio (vence en 7 días).',
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  enviarAContactos(context, e);
                },
              ),
            ],
          ),
        ),
      );
    },
  );
}
