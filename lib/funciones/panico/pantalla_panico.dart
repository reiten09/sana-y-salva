import 'package:material_ui/material_ui.dart';

import '../../app/tema.dart';
import '../permisos/pantalla_permisos.dart';
import '../../servicios/servicio_alertas.dart';
import '../../servicios/servicios.dart';
import '../../src/rust/api/sos.dart';
import '../../src/rust/api/ubicacion.dart';
import '../contactos/repositorio_contactos.dart';
import '../cuenta/boton_cuenta.dart';
import '../mensajes/repositorio_mensajes.dart';
import '../perfil/repositorio_perfil.dart';
import 'boton_sos.dart';

/// Botón de pánico: mantener presionado para enviar la alerta con la
/// ubicación actual a los contactos de confianza.
class PantallaPanico extends StatefulWidget {
  const PantallaPanico({super.key});

  @override
  State<PantallaPanico> createState() => _PantallaPanicoState();
}

class _PantallaPanicoState extends State<PantallaPanico> {
  bool _enviando = false;
  String? _estado;

  Future<void> _activarSos() async {
    if (_enviando) return;
    setState(() {
      _enviando = true;
      _estado = 'Obteniendo tu ubicación…';
    });

    // El GPS y la carga de datos guardados corren a la vez. Si la carga
    // falló, se envía igual con lo que haya en memoria.
    final perfil = RepositorioPerfil.instancia;
    final (ubicacion, _) = await (
      Servicios.ubicacion.ubicacionParaSos(),
      Future.wait([RepositorioContactos.instancia.listo, perfil.listo])
          .catchError((_) => const <void>[]),
    ).wait;
    final alerta = crearAlertaSos(
      nombreUsuaria: perfil.nombre.isEmpty ? 'Tu contacto' : perfil.nombre,
      ubicacion: ubicacion,
      contactos: RepositorioContactos.instancia.contactos,
    );
    // Por la app va en paralelo y nunca frena ni retrasa los SMS. Si no
    // hay conexión, queda en cola y se reintenta sola.
    final porApp = RepositorioMensajes.instancia.enviarAlertaSos(
      texto: alerta.mensaje,
      enlace: ubicacion == null ? null : enlaceMapa(punto: ubicacion),
    );
    final resultado = await Servicios.alertas.enviar(alerta);
    if (!mounted) return;

    final n = alerta.destinatarios.length;
    final sinGps = ubicacion == null ? ' No se pudo obtener tu ubicación.' : '';
    porApp.then((r) {
      if (!mounted || _estado == null) return;
      final extra = switch (r) {
        ResultadoSosApp(enviadas: 0, pendientes: 0) => '',
        ResultadoSosApp(pendientes: 0, :final enviadas) =>
          ' También se avisó en la app a $enviadas contacto(s).',
        ResultadoSosApp(enviadas: 0) =>
          ' El aviso por la app se enviará cuando haya conexión.',
        ResultadoSosApp(:final enviadas) =>
          ' En la app llegó a $enviadas contacto(s); al resto se enviará '
              'cuando haya conexión.',
      };
      if (extra.isNotEmpty) setState(() => _estado = '$_estado$extra');
    });
    setState(() {
      _enviando = false;
      _estado = switch (resultado) {
        ResultadoEnvio.enviado =>
          'Alerta enviada por SMS a $n contacto(s).$sinGps',
        ResultadoEnvio.abiertoEnMensajes =>
          'Toca "Enviar" en Mensajes para avisar a $n contacto(s).$sinGps',
        ResultadoEnvio.sinDestinatarios =>
          RepositorioMensajes.instancia.contactosSos > 0
              ? 'No tienes contactos de confianza con teléfono, así que no '
                    'se enviaron SMS.'
              : 'No tienes contactos de confianza. Agrégalos en la pestaña Contactos.',
        ResultadoEnvio.fallo => 'No se pudo enviar la alerta. Llama al 133.',
      };
    });
  }

  Future<void> _editarNombre() async {
    final perfil = RepositorioPerfil.instancia;
    final controlador = TextEditingController(text: perfil.nombre);
    final nombre = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Tu nombre'),
        content: TextField(
          controller: controlador,
          autofocus: true,
          decoration: const InputDecoration(
            helperText: 'Aparece en el mensaje de alerta',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controlador.text),
            child: const Text('Guardar'),
          ),
        ],
      ),
    );
    if (nombre != null) await perfil.cambiarNombre(nombre);
  }

  @override
  Widget build(BuildContext context) {
    final perfil = RepositorioPerfil.instancia;
    final tema = Theme.of(context);
    final texto = tema.textTheme;
    final c = tema.colorScheme;
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 64,
        title: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.asset(
                'assets/branding/play_store_512.png',
                width: 36,
                height: 36,
                semanticLabel: 'Sana y Salva',
              ),
            ),
            const SizedBox(width: 12),
            Text(
              'Sana y Salva',
              style: texto.titleMedium!.copyWith(letterSpacing: 0.2),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Permisos',
            icon: const Icon(Icons.verified_user_outlined),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const PantallaPermisos()),
            ),
          ),
          const BotonTema(),
          const BotonCuenta(),
          IconButton(
            tooltip: 'Tu nombre',
            icon: const Icon(Icons.person_outline),
            onPressed: _editarNombre,
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, limites) => SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: limites.maxHeight - 32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ListenableBuilder(
                      listenable: perfil,
                      builder: (context, _) => Text(
                        perfil.nombre.isEmpty
                            ? 'Estamos contigo.'
                            : 'Hola, ${perfil.nombre}.',
                        style: texto.displaySmall,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Si estás en peligro, mantén presionado el botón. '
                      'Avisaremos a tus contactos de confianza con tu ubicación.',
                      style: texto.bodyLarge!.copyWith(
                        color: c.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                Center(
                  child: BotonSos(enviando: _enviando, alActivar: _activarSos),
                ),
                const SizedBox(height: 24),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 250),
                  child: _estado == null
                      ? ListenableBuilder(
                          key: const ValueKey('contactos'),
                          listenable: RepositorioContactos.instancia,
                          builder: (context, _) => _Aviso(
                            icono: Icons.shield_outlined,
                            texto: _resumenContactos(
                              RepositorioContactos.instancia.contactos.length,
                            ),
                          ),
                        )
                      : _Aviso(
                          key: ValueKey(_estado),
                          icono: _enviando
                              ? Icons.my_location
                              : Icons.info_outline,
                          texto: _estado!,
                          destacado: true,
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static String _resumenContactos(int n) => switch (n) {
    0 => 'Aún no tienes contactos de confianza. Agrégalos en Contactos.',
    1 => 'La alerta llegará a 1 contacto de confianza.',
    _ => 'La alerta llegará a $n contactos de confianza.',
  };
}

/// Tarjeta con un ícono y un texto, bajo el botón SOS.
class _Aviso extends StatelessWidget {
  const _Aviso({
    super.key,
    required this.icono,
    required this.texto,
    this.destacado = false,
  });

  final IconData icono;
  final String texto;
  final bool destacado;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final fondo = destacado ? c.primaryContainer : c.surfaceContainerLow;
    final frente = destacado ? c.onPrimaryContainer : c.onSurfaceVariant;
    return Semantics(
      liveRegion: destacado,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
        decoration: BoxDecoration(
          color: fondo,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          children: [
            Icon(icono, color: frente),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                texto,
                style: Theme.of(context).textTheme.bodyMedium!
                    .copyWith(color: frente),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
