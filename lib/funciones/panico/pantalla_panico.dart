import 'package:material_ui/material_ui.dart';

import '../../app/tema.dart';
import '../permisos/pantalla_permisos.dart';
import '../../servicios/servicio_alertas.dart';
import '../../servicios/servicios.dart';
import '../../src/rust/api/sos.dart';
import '../contactos/repositorio_contactos.dart';
import '../perfil/repositorio_perfil.dart';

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
    final resultado = await Servicios.alertas.enviar(alerta);
    if (!mounted) return;

    final n = alerta.destinatarios.length;
    final sinGps = ubicacion == null ? ' No se pudo obtener tu ubicación.' : '';
    setState(() {
      _enviando = false;
      _estado = switch (resultado) {
        ResultadoEnvio.enviado =>
          'Alerta enviada por SMS a $n contacto(s).$sinGps',
        ResultadoEnvio.abiertoEnMensajes =>
          'Toca "Enviar" en Mensajes para avisar a $n contacto(s).$sinGps',
        ResultadoEnvio.sinDestinatarios => 'No tienes contactos de confianza. Agrégalos en la pestaña Contactos.',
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
    return Scaffold(
      appBar: AppBar(
        title: ListenableBuilder(
          listenable: perfil,
          builder: (context, _) => Text(
            perfil.nombre.isEmpty
                ? 'Botón de pánico'
                : 'Hola, ${perfil.nombre}',
          ),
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
          IconButton(
            tooltip: 'Tu nombre',
            icon: const Icon(Icons.person_outline),
            onPressed: _editarNombre,
          ),
        ],
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Mantén presionado para pedir ayuda',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 32),
              GestureDetector(
                onLongPress: _activarSos,
                child: Container(
                  width: 200,
                  height: 200,
                  decoration: BoxDecoration(
                    color: _enviando
                        ? colorEmergencia.withValues(alpha: 0.6)
                        : colorEmergencia,
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: _enviando
                      ? const CircularProgressIndicator(color: Colors.white)
                      : const Text(
                          'SOS',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 48,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                ),
              ),
              if (_estado != null) ...[
                const SizedBox(height: 24),
                Text(_estado!, textAlign: TextAlign.center),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
