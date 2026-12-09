import 'dart:io' show exit;

import 'package:material_ui/material_ui.dart';

import '../patrones/canal_botones.dart';
import 'repositorio_cuenta.dart';

/// Eliminar la cuenta y todos los datos (lo exige Google Play para las apps
/// que permiten crear cuentas). Pide la contraseña para confirmar.
class PantallaEliminarCuenta extends StatefulWidget {
  const PantallaEliminarCuenta({super.key});

  @override
  State<PantallaEliminarCuenta> createState() => _PantallaEliminarCuentaState();
}

class _PantallaEliminarCuentaState extends State<PantallaEliminarCuenta> {
  final _contrasena = TextEditingController();
  bool _entendido = false;
  bool _eliminando = false;
  String? _error;

  @override
  void dispose() {
    _contrasena.dispose();
    super.dispose();
  }

  Future<void> _eliminar() async {
    setState(() {
      _eliminando = true;
      _error = null;
    });
    try {
      await RepositorioCuenta.instancia.eliminarCuenta(_contrasena.text);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _eliminando = false;
        _error = mensajeError(e);
      });
      return;
    }
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.check_circle_outline),
        title: const Text('Cuenta eliminada'),
        content: const Text(
          'Se borraron tu cuenta y tus datos. La app se cerrará; si la '
          'vuelves a abrir, empezará desde cero.',
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cerrar la app'),
          ),
        ],
      ),
    );
    // Los datos en memoria (contactos, perfil, mensajes) viven en el motor
    // de Flutter que guarda el proceso, así que se cierra el proceso entero.
    // Antes se detiene el servicio de botones para que Android no lo
    // reinicie solo.
    try {
      await CanalBotones.instancia.detenerServicio();
    } catch (_) {}
    exit(0);
  }

  @override
  Widget build(BuildContext context) {
    final listo = _entendido && _contrasena.text.isNotEmpty && !_eliminando;
    return Scaffold(
      appBar: AppBar(title: const Text('Eliminar cuenta')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text(
            'Se borrará para siempre:',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          const Text(
            '• Tu cuenta y tu usuario.\n'
            '• Tus mensajes, chats y contactos de la app.\n'
            '• Los audios de evidencia que subiste.\n'
            '• En este teléfono: tus contactos de confianza, tu perfil, tus '
            'grabaciones y tus ajustes.',
          ),
          const SizedBox(height: 12),
          const Text(
            'No se puede deshacer. Las sugerencias que enviaste quedan sin '
            'tu nombre. Los mensajes que ya llegaron a otras personas siguen '
            'en sus teléfonos.',
          ),
          const SizedBox(height: 20),
          TextField(
            controller: _contrasena,
            obscureText: true,
            enabled: !_eliminando,
            autofillHints: const [AutofillHints.password],
            decoration: const InputDecoration(
              labelText: 'Tu contraseña',
              border: OutlineInputBorder(),
            ),
            onChanged: (_) => setState(() {}),
          ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: _entendido,
            onChanged: _eliminando
                ? null
                : (v) => setState(() => _entendido = v ?? false),
            title: const Text('Entiendo que no se puede recuperar'),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
          const SizedBox(height: 16),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            onPressed: listo ? _eliminar : null,
            icon: _eliminando
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.delete_forever),
            label: const Text('Eliminar mi cuenta'),
          ),
        ],
      ),
    );
  }
}
