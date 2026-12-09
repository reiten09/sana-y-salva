import 'package:material_ui/material_ui.dart';

import '../../servicios/servicios.dart';
import '../../servicios/servidor_cuentas.dart';
import '../../servicios/servidor_sugerencias.dart';

/// Formulario para mandar ideas o problemas y mejorar la app.
///
/// Muestra siempre qué se va a enviar. Por defecto es anónima: se manda sin
/// sesión y el servidor no sabe quién la escribió.
class PantallaSugerencias extends StatefulWidget {
  const PantallaSugerencias({super.key, this.haySesion = true});

  /// Si no hay sesión iniciada, la sugerencia solo puede ser anónima.
  final bool haySesion;

  @override
  State<PantallaSugerencias> createState() => _PantallaSugerenciasState();
}

class _PantallaSugerenciasState extends State<PantallaSugerencias> {
  final _texto = TextEditingController();
  final _formulario = GlobalKey<FormState>();

  CategoriaSugerencia _categoria = CategoriaSugerencia.idea;
  int? _valoracion;
  bool _anonima = true;
  bool _incluirInfo = false;
  String? _versionApp;
  String? _dispositivo;
  bool _enviando = false;
  bool _enviada = false;

  static const _iconos = {
    CategoriaSugerencia.idea: Icons.lightbulb_outline,
    CategoriaSugerencia.problema: Icons.bug_report_outlined,
    CategoriaSugerencia.diseno: Icons.palette_outlined,
    CategoriaSugerencia.seguridad: Icons.shield_outlined,
    CategoriaSugerencia.otro: Icons.more_horiz,
  };

  static const _pistas = {
    CategoriaSugerencia.idea: '¿Qué te gustaría que hiciera la app?',
    CategoriaSugerencia.problema:
        '¿Qué pasó? ¿Qué esperabas que pasara? ¿En qué pantalla?',
    CategoriaSugerencia.diseno: '¿Qué cambiarías de cómo se ve o se usa?',
    CategoriaSugerencia.seguridad:
        '¿Qué te preocupa? Si encontraste una falla, cuéntanos cómo pasó.',
    CategoriaSugerencia.otro: 'Escribe lo que quieras contarnos.',
  };

  @override
  void initState() {
    super.initState();
    _texto.addListener(() => setState(() {}));
    _cargarInfo();
  }

  Future<void> _cargarInfo() async {
    final info = Servicios.infoDispositivo;
    final v = await info.versionApp();
    final d = await info.dispositivo();
    if (!mounted) return;
    setState(() {
      _versionApp = v;
      _dispositivo = d;
    });
  }

  @override
  void dispose() {
    _texto.dispose();
    super.dispose();
  }

  bool get _anonimaEfectiva => _anonima || !widget.haySesion;

  Future<void> _enviar() async {
    if (_enviando || !_formulario.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() => _enviando = true);
    try {
      await Servicios.sugerencias.enviar(
        Sugerencia(
          categoria: _categoria,
          texto: _texto.text,
          valoracion: _valoracion,
          versionApp: _incluirInfo ? _versionApp : null,
          dispositivo: _incluirInfo ? _dispositivo : null,
          anonima: _anonimaEfectiva,
        ),
      );
      if (!mounted) return;
      setState(() {
        _enviando = false;
        _enviada = true;
      });
    } on ErrorServidor catch (e) {
      if (!mounted) return;
      setState(() => _enviando = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.mensaje)));
    }
  }

  void _otraMas() => setState(() {
    _texto.clear();
    _valoracion = null;
    _enviada = false;
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Sugerencias')),
      body: SafeArea(
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 250),
          child: _enviada ? _gracias(context) : _formularioVista(context),
        ),
      ),
    );
  }

  Widget _gracias(BuildContext context) {
    final tema = Theme.of(context);
    final c = tema.colorScheme;
    return Center(
      key: const ValueKey('gracias'),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(32, 24, 32, 48),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 96,
              height: 96,
              decoration: BoxDecoration(
                color: c.tertiaryContainer,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.favorite_outline,
                size: 44,
                color: c.onTertiaryContainer,
              ),
            ),
            const SizedBox(height: 24),
            Text(
              '¡Gracias por ayudarnos!',
              style: tema.textTheme.headlineSmall,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              'Leemos cada sugerencia para mejorar Sana y Salva. '
              'No podemos responder una por una, pero tu idea ya está con nosotras.',
              style: tema.textTheme.bodyLarge!.copyWith(
                color: c.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 32),
            FilledButton(
              onPressed: () => Navigator.of(context).maybePop(),
              child: const Text('Volver'),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: _otraMas,
              child: const Text('Enviar otra sugerencia'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _formularioVista(BuildContext context) {
    final tema = Theme.of(context);
    final texto = tema.textTheme;
    final c = tema.colorScheme;
    return KeyedSubtree(
      key: const ValueKey('formulario'),
      child: Form(
        key: _formulario,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
          children: [
            Text('Ayúdanos a mejorar', style: texto.headlineMedium),
            const SizedBox(height: 6),
            Text(
              'Cuéntanos qué te gustaría cambiar, qué falla o qué idea tienes. '
              'Lo leemos todo.',
              style: texto.bodyLarge!.copyWith(color: c.onSurfaceVariant),
            ),
            const SizedBox(height: 24),
            _Titulo('¿De qué se trata?'),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final cat in CategoriaSugerencia.values)
                  ChoiceChip(
                    avatar: Icon(_iconos[cat], size: 18),
                    label: Text(cat.nombre),
                    selected: _categoria == cat,
                    showCheckmark: false,
                    selectedColor: c.primaryContainer,
                    onSelected: (_) => setState(() => _categoria = cat),
                  ),
              ],
            ),
            const SizedBox(height: 24),
            _Titulo('Tu sugerencia'),
            const SizedBox(height: 10),
            TextFormField(
              controller: _texto,
              minLines: 5,
              maxLines: 10,
              maxLength: Sugerencia.maximo,
              textCapitalization: TextCapitalization.sentences,
              keyboardType: TextInputType.multiline,
              decoration: InputDecoration(
                hintText: _pistas[_categoria],
                alignLabelWithHint: true,
                helperText:
                    'No escribas datos personales tuyos ni de otras personas.',
                helperMaxLines: 2,
              ),
              validator: (v) => Sugerencia.validarTexto(v ?? ''),
            ),
            const SizedBox(height: 16),
            _Titulo('¿Qué te parece la app? (opcional)'),
            const SizedBox(height: 4),
            _Estrellas(
              valor: _valoracion,
              alCambiar: (v) => setState(() => _valoracion = v),
            ),
            const SizedBox(height: 16),
            Card(
              child: Column(
                children: [
                  SwitchListTile(
                    value: _anonimaEfectiva,
                    onChanged: widget.haySesion
                        ? (v) => setState(() => _anonima = v)
                        : null,
                    secondary: const Icon(Icons.visibility_off_outlined),
                    title: const Text('Enviar de forma anónima'),
                    subtitle: Text(
                      _anonimaEfectiva
                          ? 'No sabremos quién la escribió.'
                          : 'Se enviará con tu nombre de usuario.',
                    ),
                  ),
                  Divider(height: 1, indent: 20, endIndent: 20),
                  SwitchListTile(
                    value: _incluirInfo,
                    onChanged: (v) => setState(() => _incluirInfo = v),
                    secondary: const Icon(Icons.phone_android_outlined),
                    title: const Text('Incluir versión y teléfono'),
                    subtitle: const Text(
                      'Nos ayuda a arreglar fallas en tu modelo.',
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            _QueSeEnvia(
              categoria: _categoria.nombre,
              valoracion: _valoracion,
              anonima: _anonimaEfectiva,
              versionApp: _incluirInfo ? _versionApp : null,
              dispositivo: _incluirInfo ? _dispositivo : null,
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: _enviando ? null : _enviar,
              icon: _enviando
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2.5),
                    )
                  : const Icon(Icons.send_outlined),
              label: Text(_enviando ? 'Enviando…' : 'Enviar sugerencia'),
            ),
          ],
        ),
      ),
    );
  }
}

class _Titulo extends StatelessWidget {
  const _Titulo(this.texto);
  final String texto;

  @override
  Widget build(BuildContext context) =>
      Text(texto, style: Theme.of(context).textTheme.titleMedium);
}

/// Cinco estrellas. Tocar la estrella elegida otra vez quita la valoración.
class _Estrellas extends StatelessWidget {
  const _Estrellas({required this.valor, required this.alCambiar});

  final int? valor;
  final ValueChanged<int?> alCambiar;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Row(
      children: [
        for (var i = 1; i <= 5; i++)
          IconButton(
            tooltip: '$i de 5',
            isSelected: (valor ?? 0) >= i,
            onPressed: () => alCambiar(valor == i ? null : i),
            icon: Icon(Icons.star_outline, color: c.outline),
            selectedIcon: Icon(Icons.star_rounded, color: c.primary),
            iconSize: 32,
          ),
      ],
    );
  }
}

/// Resumen honesto de lo que sale del teléfono.
class _QueSeEnvia extends StatelessWidget {
  const _QueSeEnvia({
    required this.categoria,
    required this.valoracion,
    required this.anonima,
    required this.versionApp,
    required this.dispositivo,
  });

  final String categoria;
  final int? valoracion;
  final bool anonima;
  final String? versionApp;
  final String? dispositivo;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final c = tema.colorScheme;
    final estilo = tema.textTheme.bodyMedium!.copyWith(
      color: c.onSecondaryContainer,
    );
    final lineas = <String>[
      'Tipo: $categoria',
      'Tu texto',
      if (valoracion != null) 'Valoración: $valoracion de 5',
      if (versionApp != null) 'Versión: $versionApp',
      if (dispositivo != null) 'Teléfono: $dispositivo',
      anonima ? 'Sin tu nombre ni tu cuenta' : 'Tu nombre de usuario',
    ];
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      decoration: BoxDecoration(
        color: c.secondaryContainer,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.info_outline, size: 20, color: c.onSecondaryContainer),
              const SizedBox(width: 8),
              Text(
                'Qué se envía',
                style: tema.textTheme.titleSmall!.copyWith(
                  color: c.onSecondaryContainer,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (final l in lineas)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text('•  $l', style: estilo),
            ),
          const SizedBox(height: 8),
          Text(
            'Nada más: ni tu ubicación, ni tus contactos, ni tus mensajes, '
            'ni tu IP. Solo la dueña de la app puede leer las sugerencias.',
            style: estilo.copyWith(fontSize: 13),
          ),
        ],
      ),
    );
  }
}
