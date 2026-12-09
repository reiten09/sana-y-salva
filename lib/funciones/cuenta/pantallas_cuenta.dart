import 'package:material_ui/material_ui.dart';

import '../../app/tema.dart';
import '../../servicios/pantalla_privada.dart';
import '../../src/rust/api/cuentas.dart';
import '../acerca/pantalla_acerca.dart';
import '../panico/pantalla_panico.dart';
import 'repositorio_cuenta.dart';

/// Muestra crear cuenta, iniciar sesión o la app, según el estado.
///
/// En todas las pantallas de cuenta hay un botón SOS: la alerta nunca
/// espera a que la usuaria recuerde su contraseña.
class PuertaCuenta extends StatefulWidget {
  const PuertaCuenta({super.key, required this.child});

  final Widget child;

  @override
  State<PuertaCuenta> createState() => _PuertaCuentaState();
}

class _PuertaCuentaState extends State<PuertaCuenta> {
  final _cuenta = RepositorioCuenta.instancia;
  late final AppLifecycleListener _ciclo;
  DateTime? _salio;
  bool _preguntando = false;

  @override
  void initState() {
    super.initState();
    _cuenta.cargar();
    _ciclo = AppLifecycleListener(
      onHide: () => _salio ??= DateTime.now(),
      onShow: () {
        final salio = _salio;
        _salio = null;
        if (salio != null) {
          _cuenta.alVolverDeSegundoPlano(DateTime.now().difference(salio));
        }
      },
    );
  }

  @override
  void dispose() {
    _ciclo.dispose();
    super.dispose();
  }

  /// La primera vez que inicia sesión: ¿huella o patrón al abrir la app?
  Future<void> _preguntarBloqueo() async {
    if (_preguntando) return;
    _preguntando = true;
    final usar = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.fingerprint, size: 40),
        title: const Text('¿Abrir la app con tu huella?'),
        content: const Text(
          'Al abrir Sana y Salva te pediremos tu huella o el patrón / PIN '
          'de tu celular, así nadie más puede entrar aunque tenga tu teléfono. '
          'El botón SOS y los atajos con los botones de volumen siempre '
          'funcionan, sin desbloquear. Puedes cambiarlo en el menú de tu cuenta.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Ahora no'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Sí, usar huella o patrón'),
          ),
        ],
      ),
    );
    await _cuenta.cambiarBloqueo(usar ?? false);
    _preguntando = false;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _cuenta,
      builder: (context, _) {
        if (!_cuenta.cargada) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        if (_cuenta.debePreguntarBloqueo) {
          WidgetsBinding.instance.addPostFrameCallback(
            (_) => _preguntarBloqueo(),
          );
        }
        if (_cuenta.sesionIniciada) return widget.child;
        if (_cuenta.bloqueada) return const PantallaDesbloqueo();
        if (_cuenta.tieneCuenta) return const PantallaIniciarSesion();
        return const PantallaCrearCuenta();
      },
    );
  }
}

/// Botón para abrir el botón de pánico sin iniciar sesión.
class _BotonSos extends StatelessWidget {
  const _BotonSos();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: FilledButton.icon(
        style: FilledButton.styleFrom(
          backgroundColor: colorEmergencia,
          foregroundColor: Colors.white,
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 18),
          textStyle: const TextStyle(
            fontFamily: fuenteTexto,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.2,
          ),
        ),
        icon: const Icon(Icons.sos),
        label: const Text('SOS'),
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) =>
                const Scaffold(body: SafeArea(child: PantallaPanico())),
          ),
        ),
      ),
    );
  }
}

class _Formulario extends StatelessWidget {
  const _Formulario({required this.titulo, required this.hijos, this.bajada});

  final String titulo;
  final String? bajada;
  final List<Widget> hijos;

  @override
  Widget build(BuildContext context) {
    final texto = Theme.of(context).textTheme;
    final c = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        // Claro / oscuro desde la primera pantalla, antes de tener cuenta.
        actions: [
          const BotonTema(),
          IconButton(
            tooltip: 'Acerca de',
            icon: const Icon(Icons.info_outline),
            onPressed: () => PantallaAcercaDe.abrir(context),
          ),
          const _BotonSos(),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: Image.asset(
                  'assets/branding/play_store_512.png',
                  width: 64,
                  height: 64,
                  semanticLabel: 'Sana y Salva',
                ),
              ),
            ),
            const SizedBox(height: 20),
            Text(titulo, style: texto.displaySmall),
            if (bajada != null) ...[
              const SizedBox(height: 8),
              Text(
                bajada!,
                style: texto.bodyLarge!.copyWith(color: c.onSurfaceVariant),
              ),
            ],
            const SizedBox(height: 28),
            ...hijos,
          ],
        ),
      ),
    );
  }
}

class _CampoContrasena extends StatelessWidget {
  const _CampoContrasena({
    required this.controlador,
    required this.etiqueta,
    this.alEnviar,
  });

  final TextEditingController controlador;
  final String etiqueta;
  final VoidCallback? alEnviar;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controlador,
      obscureText: true,
      autocorrect: false,
      enableSuggestions: false,
      decoration: InputDecoration(labelText: etiqueta),
      onSubmitted: alEnviar == null ? null : (_) => alEnviar!(),
    );
  }
}

// ------------------------------------------------------------ crear cuenta

class PantallaCrearCuenta extends StatefulWidget {
  const PantallaCrearCuenta({super.key});

  @override
  State<PantallaCrearCuenta> createState() => _PantallaCrearCuentaState();
}

class _PantallaCrearCuentaState extends State<PantallaCrearCuenta> {
  final _usuario = TextEditingController();
  final _contrasena = TextEditingController();
  final _repetir = TextEditingController();
  bool _trabajando = false;
  String? _error;

  Future<void> _crear() async {
    if (_contrasena.text != _repetir.text) {
      setState(() => _error = 'Las contraseñas no coinciden.');
      return;
    }
    setState(() {
      _trabajando = true;
      _error = null;
    });
    try {
      final palabras = await RepositorioCuenta.instancia.crear(
        usuario: _usuario.text,
        contrasena: _contrasena.text,
      );
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          fullscreenDialog: true,
          builder: (_) => PantallaPalabras(palabras: palabras),
        ),
      );
    } catch (e) {
      if (mounted) setState(() => _error = mensajeError(e));
    } finally {
      if (mounted) setState(() => _trabajando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return _Formulario(
      titulo: 'Crea tu cuenta',
      bajada:
          'No pedimos correo ni teléfono. Solo un usuario y una contraseña. '
          'Tus datos quedan cifrados en este teléfono.',
      hijos: [
        TextField(
          controller: _usuario,
          autocorrect: false,
          enableSuggestions: false,
          decoration: const InputDecoration(
            labelText: 'Usuario',
            helperText: 'No uses tu nombre real. Letras, números, . _ -',
          ),
        ),
        const SizedBox(height: 14),
        _CampoContrasena(
          controlador: _contrasena,
          etiqueta: 'Contraseña (mínimo 8 caracteres)',
        ),
        const SizedBox(height: 14),
        _CampoContrasena(
          controlador: _repetir,
          etiqueta: 'Repite la contraseña',
          alEnviar: _crear,
        ),
        if (_error != null) ...[
          const SizedBox(height: 16),
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ],
        const SizedBox(height: 24),
        FilledButton(
          onPressed: _trabajando ? null : _crear,
          child: _trabajando
              ? const SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Crear cuenta'),
        ),
        if (RepositorioCuenta.instancia.conServidor) ...[
          const SizedBox(height: 8),
          TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const PantallaIniciarSesion(),
              ),
            ),
            child: const Text('Ya tengo una cuenta'),
          ),
        ],
      ],
    );
  }
}

/// Muestra las 6 palabras una sola vez.
class PantallaPalabras extends StatefulWidget {
  const PantallaPalabras({super.key, required this.palabras});

  final List<String> palabras;

  @override
  State<PantallaPalabras> createState() => _PantallaPalabrasState();
}

class _PantallaPalabrasState extends State<PantallaPalabras> {
  bool _anotadas = false;

  @override
  void initState() {
    super.initState();
    PantallaPrivada.activar();
  }

  @override
  void dispose() {
    PantallaPrivada.desactivar();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final estilo = Theme.of(context).textTheme.titleLarge;
    return PopScope(
      canPop: false,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Tus palabras de recuperación'),
          automaticallyImplyLeading: false,
        ),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              const Text(
                'Si olvidas tu contraseña, estas 6 palabras son la única forma de '
                'recuperar tu cuenta. Anótalas en papel, en orden, y guárdalas donde '
                'nadie más las vea. No se volverán a mostrar.',
              ),
              const SizedBox(height: 24),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      for (var i = 0; i < widget.palabras.length; i++)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 32,
                                child: Text('${i + 1}.', style: estilo),
                              ),
                              Text(widget.palabras[i], style: estilo),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              CheckboxListTile(
                value: _anotadas,
                onChanged: (v) => setState(() => _anotadas = v ?? false),
                title: const Text('Las anoté en un lugar seguro'),
                controlAffinity: ListTileControlAffinity.leading,
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _anotadas
                    ? () {
                        Navigator.of(context).pop();
                        RepositorioCuenta.instancia.palabrasAnotadas();
                      }
                    : null,
                child: const Text('Continuar'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------ iniciar sesión

class PantallaIniciarSesion extends StatefulWidget {
  const PantallaIniciarSesion({super.key});

  @override
  State<PantallaIniciarSesion> createState() => _PantallaIniciarSesionState();
}

class _PantallaIniciarSesionState extends State<PantallaIniciarSesion> {
  final _usuario = TextEditingController();
  final _contrasena = TextEditingController();
  bool _trabajando = false;
  String? _error;

  Future<void> _entrar() async {
    setState(() {
      _trabajando = true;
      _error = null;
    });
    try {
      final cuenta = RepositorioCuenta.instancia;
      await cuenta.iniciarSesion(_contrasena.text, usuario: _usuario.text);
      // Si se abrió encima de otra pantalla ("Crear cuenta" o el
      // desbloqueo), se cierra para ver la app.
      if (mounted && Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) setState(() => _error = mensajeError(e));
    } finally {
      if (mounted) setState(() => _trabajando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cuenta = RepositorioCuenta.instancia;
    return _Formulario(
      titulo: cuenta.tieneCuenta
          ? 'Hola de nuevo, ${cuenta.usuario}'
          : 'Bienvenida de vuelta',
      bajada: 'Escribe tu contraseña para abrir la app.',
      hijos: [
        if (!cuenta.tieneCuenta)
          TextField(
            controller: _usuario,
            autocorrect: false,
            enableSuggestions: false,
            decoration: const InputDecoration(labelText: 'Usuario'),
          ),
        const SizedBox(height: 16),
        _CampoContrasena(
          controlador: _contrasena,
          etiqueta: 'Contraseña',
          alEnviar: _entrar,
        ),
        if (_error != null) ...[
          const SizedBox(height: 16),
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ],
        const SizedBox(height: 24),
        FilledButton(
          onPressed: _trabajando ? null : _entrar,
          child: _trabajando
              ? const SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Entrar'),
        ),
        const SizedBox(height: 8),
        TextButton(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const PantallaRecuperar()),
          ),
          child: const Text('Olvidé mi contraseña'),
        ),
      ],
    );
  }
}

// ------------------------------------------------------------ recuperar

class PantallaRecuperar extends StatefulWidget {
  const PantallaRecuperar({super.key});

  @override
  State<PantallaRecuperar> createState() => _PantallaRecuperarState();
}

class _PantallaRecuperarState extends State<PantallaRecuperar> {
  final _usuario = TextEditingController();
  final _palabras = List.generate(6, (_) => TextEditingController());
  final _contrasena = TextEditingController();
  final _repetir = TextEditingController();
  bool _trabajando = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    PantallaPrivada.activar();
  }

  @override
  void dispose() {
    PantallaPrivada.desactivar();
    for (final c in [_usuario, ..._palabras, _contrasena, _repetir]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _recuperar() async {
    if (_contrasena.text != _repetir.text) {
      setState(() => _error = 'Las contraseñas no coinciden.');
      return;
    }
    setState(() {
      _trabajando = true;
      _error = null;
    });
    try {
      await RepositorioCuenta.instancia.recuperar(
        palabras: [for (final c in _palabras) c.text],
        nuevaContrasena: _contrasena.text,
        usuario: _usuario.text,
      );
      // Vuelve hasta la raíz: la puerta ya muestra la app.
      if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
    } catch (e) {
      if (mounted) setState(() => _error = mensajeError(e));
    } finally {
      if (mounted) setState(() => _trabajando = false);
    }
  }

  Widget _campoPalabra(int i) {
    return ValueListenableBuilder(
      valueListenable: _palabras[i],
      builder: (context, valor, _) {
        final texto = valor.text.trim();
        final valida = texto.isEmpty || esPalabraValida(palabra: texto);
        final sugerencias = valida
            ? const <String>[]
            : sugerirPalabras(prefijo: texto);
        return TextField(
          controller: _palabras[i],
          autocorrect: false,
          enableSuggestions: false,
          textInputAction: TextInputAction.next,
          decoration: InputDecoration(
            labelText: 'Palabra ${i + 1}',
            errorText: valida
                ? null
                : sugerencias.isEmpty
                ? 'No está en la lista'
                : '¿${sugerencias.join(', ')}?',
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return _Formulario(
      titulo: 'Recupera tu cuenta',
      hijos: [
        if (!RepositorioCuenta.instancia.tieneCuenta) ...[
          TextField(
            controller: _usuario,
            autocorrect: false,
            enableSuggestions: false,
            decoration: const InputDecoration(labelText: 'Usuario'),
          ),
          const SizedBox(height: 16),
        ],
        const Text('Escribe tus 6 palabras en orden. Las tildes no importan.'),
        const SizedBox(height: 12),
        for (var i = 0; i < 6; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _campoPalabra(i),
          ),
        const SizedBox(height: 16),
        _CampoContrasena(
          controlador: _contrasena,
          etiqueta: 'Contraseña nueva',
        ),
        const SizedBox(height: 14),
        _CampoContrasena(
          controlador: _repetir,
          etiqueta: 'Repite la contraseña nueva',
          alEnviar: _recuperar,
        ),
        if (_error != null) ...[
          const SizedBox(height: 16),
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ],
        const SizedBox(height: 24),
        FilledButton(
          onPressed: _trabajando ? null : _recuperar,
          child: _trabajando
              ? const SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Recuperar'),
        ),
      ],
    );
  }
}

// ------------------------------------------------------------ desbloqueo

/// Pide la huella o el patrón del teléfono para abrir la app. El botón SOS
/// está arriba, sin desbloquear.
class PantallaDesbloqueo extends StatefulWidget {
  const PantallaDesbloqueo({super.key});

  @override
  State<PantallaDesbloqueo> createState() => _PantallaDesbloqueoState();
}

class _PantallaDesbloqueoState extends State<PantallaDesbloqueo> {
  bool _fallo = false;

  @override
  void initState() {
    super.initState();
    // Muestra el diálogo del sistema apenas se abre la pantalla.
    WidgetsBinding.instance.addPostFrameCallback((_) => _desbloquear());
  }

  Future<void> _desbloquear() async {
    final ok = await RepositorioCuenta.instancia.desbloquear();
    if (!ok && mounted) setState(() => _fallo = true);
  }

  @override
  Widget build(BuildContext context) {
    final cuenta = RepositorioCuenta.instancia;
    return _Formulario(
      titulo: 'Hola, ${cuenta.usuario}',
      bajada: 'Usa tu huella o el patrón de tu celular para entrar.',
      hijos: [
        if (_fallo) ...[
          Text(
            'No se pudo verificar. Inténtalo otra vez.',
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
          const SizedBox(height: 16),
        ],
        FilledButton.icon(
          onPressed: _desbloquear,
          icon: const Icon(Icons.fingerprint),
          label: const Text('Desbloquear'),
        ),
        const SizedBox(height: 8),
        TextButton(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => const PantallaIniciarSesion(),
            ),
          ),
          child: const Text('Entrar con mi contraseña'),
        ),
      ],
    );
  }
}
