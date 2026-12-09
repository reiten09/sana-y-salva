import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/tema.dart';
import '../permisos/pantalla_permisos.dart';
import '../contactos/repositorio_contactos.dart';
import '../cuenta/boton_cuenta.dart';
import '../perfil/repositorio_perfil.dart';
import 'boton_sos.dart';
import 'disparador_sos.dart';
import '../patrones/ajustes_patrones.dart';
import '../patrones/pantalla_patrones.dart';
import '../seguridad/modo_discreto.dart';
import '../seguridad/pantallas_seguridad.dart';

/// Botón de pánico: mantener presionado para enviar la alerta con la
/// ubicación actual a los contactos de confianza.
class PantallaPanico extends StatefulWidget {
  const PantallaPanico({super.key});

  @override
  State<PantallaPanico> createState() => _PantallaPanicoState();
}

class _PantallaPanicoState extends State<PantallaPanico> {
  final _sos = DisparadorSos.instancia;

  @override
  void initState() {
    super.initState();
    // La pestaña parte de cero (sin el mensaje de la alerta anterior).
    _sos.limpiar();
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
          ListenableBuilder(
            listenable: ModoDiscreto.instancia,
            builder: (context, _) => ModoDiscreto.instancia.activo
                ? IconButton(
                    tooltip: 'Salida rápida',
                    icon: const Icon(Icons.visibility_off_outlined),
                    onPressed: ModoDiscreto.instancia.salirRapido,
                  )
                : const SizedBox.shrink(),
          ),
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
                ListenableBuilder(
                  listenable: _sos,
                  builder: (context, _) => Column(
                    children: [
                      Center(
                        child: BotonSos(
                          enviando: _sos.enviando,
                          alActivar: _sos.activar,
                        ),
                      ),
                      const SizedBox(height: 24),
                      _avisoInferior(),
                      const SizedBox(height: 8),
                      const _AtajoBotones(),
                      const SizedBox(height: 16),
                      const FilaEmergencias(),
                      const SizedBox(height: 16),
                      const HerramientasSeguridad(),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _avisoInferior() {
    final estado = _sos.estado;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 250),
      child: estado == null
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
              key: ValueKey(estado),
              icono: _sos.enviando ? Icons.my_location : Icons.info_outline,
              texto: estado,
              destacado: true,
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

/// Enlace a los atajos con botones, con el patrón del SOS a la vista.
class _AtajoBotones extends StatelessWidget {
  const _AtajoBotones();

  @override
  Widget build(BuildContext context) {
    final ajustes = AjustesPatrones.instancia;
    return ListenableBuilder(
      listenable: ajustes,
      builder: (context, _) {
        final sos = ajustes.patronSos;
        final texto =
            defaultTargetPlatform == TargetPlatform.android &&
                ajustes.activos &&
                sos != null
            ? 'Atajo: ${sos.nombre.toLowerCase()} = SOS'
            : 'Atajos con botones';
        return TextButton.icon(
          icon: const Icon(Icons.volume_up_outlined),
          label: Text(texto),
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const PantallaPatrones()),
          ),
        );
      },
    );
  }
}
