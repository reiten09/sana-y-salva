import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';

import '../../app/tema.dart';
import 'canal_seguridad.dart';
import 'controlador_llegada.dart';
import 'llamada_falsa.dart';
import 'modo_discreto.dart';
import 'numeros_ayuda.dart';

bool get _esAndroid => !kIsWeb && Platform.isAndroid;

String textoDuracion(Duration d) {
  if (d.inMinutes < 60) return '${d.inMinutes} min';
  final h = d.inHours;
  final m = d.inMinutes % 60;
  return m == 0 ? '$h h' : '$h h $m min';
}

String _reloj(Duration d) {
  final h = d.inHours;
  final m = (d.inMinutes % 60).toString().padLeft(2, '0');
  final s = (d.inSeconds % 60).toString().padLeft(2, '0');
  return h > 0 ? '$h:$m:$s' : '$m:$s';
}

String _hora(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:'
    '${t.minute.toString().padLeft(2, '0')}';

/// Cuadrícula de herramientas bajo el botón SOS.
class HerramientasSeguridad extends StatelessWidget {
  const HerramientasSeguridad({super.key});

  void _abrir(BuildContext context, Widget pantalla) =>
      Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => pantalla));

  @override
  Widget build(BuildContext context) {
    final llegada = ControladorLlegada.instancia;
    return ListenableBuilder(
      listenable: Listenable.merge([llegada, LlamadaFalsa.instancia]),
      builder: (context, _) {
        final programada =
            LlamadaFalsa.instancia.estado == EstadoLlamada.programada;
        return GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          childAspectRatio: 1.6,
          children: [
            _Herramienta(
              icono: Icons.timer_outlined,
              titulo: 'Avísame si no llego',
              detalle: llegada.activo
                  ? 'Quedan ${_reloj(llegada.restante)}'
                  : 'SOS si no confirmas',
              destacada: llegada.activo,
              alTocar: () => _abrir(context, const PantallaLlegada()),
            ),
            _Herramienta(
              icono: Icons.phone_callback_outlined,
              titulo: 'Llamada falsa',
              detalle: programada ? 'Programada' : 'Una excusa para irte',
              destacada: programada,
              alTocar: () => _abrir(context, const PantallaLlamadaFalsa()),
            ),
            _Herramienta(
              icono: Icons.call_outlined,
              titulo: 'Números de ayuda',
              detalle: '133 · 1455 · 149',
              alTocar: () => _abrir(context, const PantallaNumerosAyuda()),
            ),
            _Herramienta(
              icono: Icons.calculate_outlined,
              titulo: 'Modo discreto',
              detalle: ModoDiscreto.instancia.activo
                  ? 'Activo'
                  : 'Disfrázala de calculadora',
              alTocar: () => _abrir(context, const PantallaModoDiscreto()),
            ),
          ],
        );
      },
    );
  }
}

class _Herramienta extends StatelessWidget {
  const _Herramienta({
    required this.icono,
    required this.titulo,
    required this.detalle,
    required this.alTocar,
    this.destacada = false,
  });

  final IconData icono;
  final String titulo;
  final String detalle;
  final VoidCallback alTocar;
  final bool destacada;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final c = tema.colorScheme;
    final fondo = destacada ? c.primaryContainer : c.surfaceContainerLow;
    final frente = destacada ? c.onPrimaryContainer : c.onSurface;
    return Material(
      color: fondo,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: alTocar,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Icon(icono, color: destacada ? frente : c.primary),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    titulo,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: tema.textTheme.titleSmall!.copyWith(color: frente),
                  ),
                  Text(
                    detalle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: tema.textTheme.bodySmall!.copyWith(
                      color: destacada ? frente : c.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------ Avísame si no llego

class PantallaLlegada extends StatefulWidget {
  const PantallaLlegada({super.key});

  @override
  State<PantallaLlegada> createState() => _PantallaLlegadaState();
}

class _PantallaLlegadaState extends State<PantallaLlegada> {
  final _destino = TextEditingController();
  Duration _plazo = const Duration(minutes: 30);

  @override
  void dispose() {
    _destino.dispose();
    super.dispose();
  }

  Future<void> _elegirOtro() async {
    final elegido = await showTimePicker(
      context: context,
      helpText: '¿A qué hora deberías llegar?',
      initialTime: TimeOfDay.fromDateTime(
        DateTime.now().add(const Duration(hours: 1)),
      ),
    );
    if (elegido == null) return;
    final ahora = DateTime.now();
    var fin = DateTime(
      ahora.year,
      ahora.month,
      ahora.day,
      elegido.hour,
      elegido.minute,
    );
    if (!fin.isAfter(ahora)) fin = fin.add(const Duration(days: 1));
    setState(() => _plazo = fin.difference(ahora));
  }

  Future<void> _empezar() async {
    final control = ControladorLlegada.instancia;
    await control.empezar(_plazo, destino: _destino.text);
    if (!mounted || control.alarmasExactas || !_esAndroid) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.alarm),
        title: const Text('Permite las alarmas'),
        content: const Text(
          'Para que el aviso salga justo a la hora aunque el teléfono esté '
          'bloqueado, activa "Alarmas y recordatorios" para Sana y Salva. '
          'Sin eso Android puede atrasarlo unos minutos.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Ahora no'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(context);
              CanalSeguridad.instancia.pedirAlarmasExactas();
            },
            child: const Text('Abrir ajustes'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final control = ControladorLlegada.instancia;
    return Scaffold(
      appBar: AppBar(title: const Text('Avísame si no llego')),
      body: ListenableBuilder(
        listenable: control,
        builder: (context, _) =>
            control.activo ? _enCurso(control) : _configurar(),
      ),
    );
  }

  Widget _configurar() {
    final tema = Theme.of(context);
    final c = tema.colorScheme;
    final opciones = ControladorLlegada.opciones;
    final esOtro = !opciones.contains(_plazo);
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      children: [
        Text(
          'Dinos cuánto te vas a demorar. Si no confirmas que llegaste '
          'bien, avisaremos a tus contactos de confianza con tu ubicación.',
          style: tema.textTheme.bodyLarge!.copyWith(color: c.onSurfaceVariant),
        ),
        const SizedBox(height: 24),
        Text('¿Cuánto te demoras?', style: tema.textTheme.titleMedium),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final o in opciones)
              ChoiceChip(
                label: Text(textoDuracion(o)),
                selected: _plazo == o,
                onSelected: (_) => setState(() => _plazo = o),
              ),
            ChoiceChip(
              label: Text(
                esOtro
                    ? 'A las ${_hora(DateTime.now().add(_plazo))}'
                    : 'Otra hora',
              ),
              selected: esOtro,
              onSelected: (_) => _elegirOtro(),
            ),
          ],
        ),
        const SizedBox(height: 24),
        TextField(
          controller: _destino,
          textCapitalization: TextCapitalization.sentences,
          maxLength: 60,
          decoration: const InputDecoration(
            labelText: '¿A dónde vas? (opcional)',
            helperText: 'Se incluye en el aviso a tus contactos',
          ),
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: _empezar,
          icon: const Icon(Icons.timer_outlined),
          label: Text('Empezar (${textoDuracion(_plazo)})'),
        ),
        const SizedBox(height: 24),
        _Explicacion(
          puntos: [
            'Te recordaremos ${textoDuracion(ControladorLlegada.anticipacion(_plazo))} '
                'antes de la hora.',
            'A la hora tendrás ${ControladorLlegada.cuentaAtras} segundos '
                'para cancelar antes de que se envíe el SOS.',
            if (_esAndroid)
              'Funciona con el teléfono bloqueado y aunque cierres la app.'
            else
              'En iPhone deja la app abierta en segundo plano: si el '
                  'sistema la cierra, te llegará una notificación para '
                  'abrirla y enviar el aviso.',
          ],
        ),
      ],
    );
  }

  Widget _enCurso(ControladorLlegada control) {
    final tema = Theme.of(context);
    final c = tema.colorScheme;
    final fin = control.fin!;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
      children: [
        Center(
          child: Text(
            _reloj(control.restante),
            style: tema.textTheme.displayLarge,
            semanticsLabel:
                'Quedan ${control.restante.inMinutes} minutos para confirmar',
          ),
        ),
        const SizedBox(height: 8),
        Center(
          child: Text(
            control.destino.isEmpty
                ? 'Confirma antes de las ${_hora(fin)}'
                : 'Llegada a ${control.destino} antes de las ${_hora(fin)}',
            textAlign: TextAlign.center,
            style: tema.textTheme.bodyLarge!.copyWith(
              color: c.onSurfaceVariant,
            ),
          ),
        ),
        const SizedBox(height: 32),
        FilledButton.icon(
          onPressed: () async {
            await control.llegueBien();
            if (!mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Qué bueno que llegaste bien.')),
            );
          },
          style: FilledButton.styleFrom(
            backgroundColor: c.tertiary,
            foregroundColor: c.onTertiary,
            minimumSize: const Size.fromHeight(56),
          ),
          icon: const Icon(Icons.check_circle_outline),
          label: const Text('Llegué bien'),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: () => control.extender(const Duration(minutes: 15)),
          icon: const Icon(Icons.more_time),
          label: const Text('Necesito 15 minutos más'),
        ),
        if (!control.alarmasExactas && _esAndroid) ...[
          const SizedBox(height: 24),
          Card(
            child: ListTile(
              leading: const Icon(Icons.alarm_off),
              title: const Text('El aviso puede atrasarse unos minutos'),
              subtitle: const Text(
                'Activa "Alarmas y recordatorios" para que salga a la hora.',
              ),
              onTap: CanalSeguridad.instancia.pedirAlarmasExactas,
            ),
          ),
        ],
      ],
    );
  }
}

// ------------------------------------------------------------ Llamada falsa

class PantallaLlamadaFalsa extends StatefulWidget {
  const PantallaLlamadaFalsa({super.key});

  @override
  State<PantallaLlamadaFalsa> createState() => _PantallaLlamadaFalsaState();
}

class _PantallaLlamadaFalsaState extends State<PantallaLlamadaFalsa> {
  late final _nombre = TextEditingController(
    text: LlamadaFalsa.instancia.nombre,
  );
  Duration _retraso = Duration.zero;

  @override
  void dispose() {
    _nombre.dispose();
    super.dispose();
  }

  static String _textoRetraso(Duration d) => d == Duration.zero
      ? 'Ahora'
      : d.inMinutes == 0
      ? 'En ${d.inSeconds} s'
      : 'En ${d.inMinutes} min';

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final c = tema.colorScheme;
    final llamada = LlamadaFalsa.instancia;
    return Scaffold(
      appBar: AppBar(title: const Text('Llamada falsa')),
      body: ListenableBuilder(
        listenable: llamada,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            Text(
              'Recibe una llamada simulada para tener una excusa y salir de '
              'una situación incómoda.',
              style: tema.textTheme.bodyLarge!.copyWith(
                color: c.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 24),
            if (llamada.estado == EstadoLlamada.programada) ...[
              Card(
                color: c.primaryContainer,
                child: ListTile(
                  leading: const Icon(Icons.phone_callback),
                  title: Text('${llamada.nombre} te llamará'),
                  subtitle: Text('A las ${_hora(llamada.suena!)}'),
                  trailing: TextButton(
                    onPressed: llamada.cancelar,
                    child: const Text('Cancelar'),
                  ),
                ),
              ),
              const SizedBox(height: 24),
            ],
            TextField(
              controller: _nombre,
              textCapitalization: TextCapitalization.words,
              maxLength: 30,
              decoration: const InputDecoration(
                labelText: '¿Quién llama?',
                helperText: 'Por ejemplo: Mamá, Trabajo, Sofía',
              ),
            ),
            const SizedBox(height: 16),
            Text('¿Cuándo?', style: tema.textTheme.titleMedium),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final r in LlamadaFalsa.retrasos)
                  ChoiceChip(
                    label: Text(_textoRetraso(r)),
                    selected: _retraso == r,
                    onSelected: (_) => setState(() => _retraso = r),
                  ),
              ],
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: () async {
                await llamada.programar(_retraso, nombre: _nombre.text);
                if (!context.mounted || _retraso == Duration.zero) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      'Listo: te llamarán ${_textoRetraso(_retraso).toLowerCase()}.',
                    ),
                  ),
                );
              },
              icon: const Icon(Icons.phone_in_talk_outlined),
              label: Text(
                _retraso == Duration.zero
                    ? 'Recibir la llamada ahora'
                    : 'Programar la llamada',
              ),
            ),
            const SizedBox(height: 24),
            _Explicacion(
              puntos: [
                'Suena con tu tono de llamada y vibra.',
                if (_esAndroid)
                  'Si bloqueas el teléfono, te llega como una notificación de '
                      'llamada entrante.'
                else
                  'En iPhone deja la app abierta hasta que suene.',
                'Deja de sonar sola a los '
                    '${LlamadaFalsa.tiempoMaximoTimbre.inSeconds} segundos.',
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------ Modo discreto

class PantallaModoDiscreto extends StatelessWidget {
  const PantallaModoDiscreto({super.key});

  Future<void> _activar(BuildContext context) async {
    final codigo = await showDialog<String>(
      context: context,
      builder: (_) => const _DialogoCodigo(),
    );
    if (codigo == null) return;
    final error = await ModoDiscreto.instancia.activar(codigo);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          error ??
              (_esAndroid
                  ? 'Listo. En unos segundos el ícono será "Calculadora". Si '
                        'tenías un acceso directo, vuelve a agregarlo.'
                  : 'Listo. El ícono ahora es una calculadora.'),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final c = tema.colorScheme;
    final modo = ModoDiscreto.instancia;
    return Scaffold(
      appBar: AppBar(title: const Text('Modo discreto')),
      body: ListenableBuilder(
        listenable: modo,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            Text(
              'Si alguien revisa tu teléfono, la app se ve como una '
              'calculadora común.',
              style: tema.textTheme.bodyLarge!.copyWith(
                color: c.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Disfrazar de calculadora'),
              subtitle: Text(modo.activo ? 'Activo' : 'Desactivado'),
              value: modo.activo,
              onChanged: (v) => v ? _activar(context) : modo.desactivar(),
            ),
            const SizedBox(height: 8),
            _Explicacion(
              puntos: [
                _esAndroid
                    ? 'El ícono y el nombre cambian a "Calculadora".'
                    : 'El ícono cambia a una calculadora (iOS no deja '
                          'cambiar el nombre y muestra un aviso al hacerlo).',
                'Al abrirla verás una calculadora que funciona. Para '
                    'entrar, escribe tu código y toca "=".',
                'Para pedir ayuda sin entrar, mantén "=" presionado 2 '
                    'segundos: empieza la cuenta atrás del SOS.',
                'Salida rápida: toca la pantalla con tres dedos a la vez y '
                    'la app se esconde detrás de la calculadora.',
                if (_esAndroid)
                  'Los atajos con los botones de volumen siguen funcionando.',
              ],
            ),
            if (modo.activo) ...[
              const SizedBox(height: 24),
              OutlinedButton.icon(
                onPressed: modo.salirRapido,
                icon: const Icon(Icons.visibility_off_outlined),
                label: const Text('Probar la salida rápida'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _DialogoCodigo extends StatefulWidget {
  const _DialogoCodigo();

  @override
  State<_DialogoCodigo> createState() => _DialogoCodigoState();
}

class _DialogoCodigoState extends State<_DialogoCodigo> {
  final _codigo = TextEditingController();
  final _repetir = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _codigo.dispose();
    _repetir.dispose();
    super.dispose();
  }

  void _listo() {
    final error =
        ModoDiscreto.validarCodigo(_codigo.text) ??
        (_codigo.text != _repetir.text ? 'Los códigos no coinciden.' : null);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.pop(context, _codigo.text);
  }

  @override
  Widget build(BuildContext context) {
    InputDecoration deco(String texto) =>
        InputDecoration(labelText: texto, counterText: '');
    return AlertDialog(
      title: const Text('Elige tu código secreto'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Lo escribirás en la calculadora seguido de "=" para entrar. '
            'Usa entre 4 y 8 números que no sean obvios.',
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _codigo,
            autofocus: true,
            obscureText: true,
            keyboardType: TextInputType.number,
            maxLength: ModoDiscreto.largoMaximo,
            decoration: deco('Código'),
          ),
          TextField(
            controller: _repetir,
            obscureText: true,
            keyboardType: TextInputType.number,
            maxLength: ModoDiscreto.largoMaximo,
            decoration: deco('Repite el código'),
            onSubmitted: (_) => _listo(),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(onPressed: _listo, child: const Text('Activar')),
      ],
    );
  }
}

/// Lista de puntos con viñetas.
class _Explicacion extends StatelessWidget {
  const _Explicacion({required this.puntos});

  final List<String> puntos;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final c = tema.colorScheme;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: c.surfaceContainerLow,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final p in puntos)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 8, right: 10),
                    child: Icon(Icons.circle, size: 6, color: c.primary),
                  ),
                  Expanded(
                    child: Text(
                      p,
                      style: tema.textTheme.bodyMedium!.copyWith(
                        color: c.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Fila de números de emergencia directos (para la pantalla de pánico).
class FilaEmergencias extends StatelessWidget {
  const FilaEmergencias({super.key});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (final n in const ['133', '1455', '149']) ...[
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () => llamarA(n),
              style: OutlinedButton.styleFrom(
                foregroundColor: n == '133' ? colorEmergencia : null,
                padding: const EdgeInsets.symmetric(vertical: 12),
              ),
              icon: const Icon(Icons.call, size: 18),
              label: Text(n),
            ),
          ),
          if (n != '149') const SizedBox(width: 8),
        ],
      ],
    );
  }
}
