import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/componentes.dart';
import '../../app/tema.dart';
import '../cuenta/repositorio_cuenta.dart';
import 'contenido.dart';
import 'modelos.dart';
import 'repositorio_mensajes.dart';

RepositorioMensajes get _repo => RepositorioMensajes.instancia;

void _aviso(BuildContext context, String texto) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(texto)));
}

/// Ejecuta [accion] y muestra el error, si lo hay, de forma legible.
Future<bool> _intentar(
  BuildContext context,
  Future<void> Function() accion,
) async {
  try {
    await accion();
    return true;
  } catch (e) {
    if (context.mounted) _aviso(context, mensajeErrorMensajes(e));
    return false;
  }
}

String _hora(DateTime t) {
  final ahora = DateTime.now();
  String dos(int n) => n.toString().padLeft(2, '0');
  final hora = '${dos(t.hour)}:${dos(t.minute)}';
  if (t.year == ahora.year && t.month == ahora.month && t.day == ahora.day) {
    return hora;
  }
  return '${dos(t.day)}/${dos(t.month)} $hora';
}

// ============================================================== principal

/// Pestaña "Mensajes": chats, contactos y solicitudes.
class PantallaMensajes extends StatefulWidget {
  const PantallaMensajes({super.key});

  @override
  State<PantallaMensajes> createState() => _PantallaMensajesState();
}

class _PantallaMensajesState extends State<PantallaMensajes> {
  @override
  void initState() {
    super.initState();
    _repo.iniciar();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _repo,
      builder: (context, _) {
        if (!_repo.lista) {
          return Scaffold(
            appBar: AppBar(title: const Text('Mensajes')),
            body: Center(
              child: _repo.error == null
                  ? const CircularProgressIndicator()
                  : Padding(
                      padding: const EdgeInsets.all(32),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CircleAvatar(
                            radius: 48,
                            backgroundColor: Theme.of(context)
                                .colorScheme
                                .primaryContainer,
                            foregroundColor: Theme.of(context)
                                .colorScheme
                                .onPrimaryContainer,
                            child: const Icon(Icons.forum_outlined, size: 44),
                          ),
                          const SizedBox(height: 24),
                          Text(
                            'Mensajería no disponible',
                            style: Theme.of(context).textTheme.headlineSmall,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            _repo.error!,
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodyLarge!
                                .copyWith(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant,
                                ),
                          ),
                          const SizedBox(height: 24),
                          FilledButton(
                            onPressed: _repo.iniciar,
                            child: const Text('Reintentar'),
                          ),
                        ],
                      ),
                    ),
            ),
          );
        }
        final recibidas = _repo.solicitudes.where((s) => s.recibida).length;
        return DefaultTabController(
          length: 3,
          child: Scaffold(
            appBar: AppBar(
              title: const Text('Mensajes'),
              bottom: TabBar(
                tabs: [
                  const Tab(text: 'Chats'),
                  const Tab(text: 'Contactos'),
                  Tab(
                    child: Badge(
                      isLabelVisible: recibidas > 0,
                      label: Text('$recibidas'),
                      child: const Text('Solicitudes'),
                    ),
                  ),
                ],
              ),
            ),
            body: RefreshIndicator(
              onRefresh: _repo.recargar,
              child: const TabBarView(
                children: [
                  _ListaChats(),
                  _ListaContactos(),
                  _ListaSolicitudes(),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

// ============================================================== chats

class _ListaChats extends StatelessWidget {
  const _ListaChats();

  @override
  Widget build(BuildContext context) {
    final convs = _repo.conversaciones;
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.group_add_outlined),
        label: const Text('Nuevo grupo'),
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const PantallaNuevoGrupo()),
        ),
      ),
      body: convs.isEmpty
          ? ListView(
              children: const [
                SizedBox(
                  height: 480,
                  child: EstadoVacio(
                    icono: Icons.forum_outlined,
                    titulo: 'Aún no tienes chats',
                    texto:
                        'Agrega a alguien por su usuario en "Contactos" y, '
                        'cuando acepte, toca su nombre para escribirle.',
                  ),
                ),
              ],
            )
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(0, 8, 0, 96),
              itemCount: convs.length,
              separatorBuilder: (_, _) =>
                  const Divider(height: 1, indent: 84, endIndent: 20),
              itemBuilder: (context, i) => _FilaChat(convs[i]),
            ),
    );
  }
}

class _FilaChat extends StatelessWidget {
  const _FilaChat(this.c);

  final Conversacion c;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final esquema = tema.colorScheme;
    final noLeido = _repo.tieneNoLeidos(c);
    final cuando = c.ultimo?.creado ?? c.actualizada.toLocal();
    return InkWell(
      onTap: () => abrirChat(context, c.id),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
        child: Row(
          children: [
            _AvatarChat(c, radio: 26),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          _repo.tituloDe(c),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: tema.textTheme.titleMedium,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        _horaCorta(cuando),
                        style: tema.textTheme.labelSmall!.copyWith(
                          color: noLeido
                              ? esquema.primary
                              : esquema.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      if (c.ultimo case final m? when m.de == _repo.yo) ...[
                        _IconoLectura(_repo.lecturaDe(c, m), tam: 16),
                        const SizedBox(width: 4),
                      ],
                      Expanded(
                        child: Text(
                          _repo.vistaPrevia(c),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: tema.textTheme.bodyMedium!.copyWith(
                            color: noLeido
                                ? esquema.onSurface
                                : esquema.onSurfaceVariant,
                            fontWeight: noLeido ? FontWeight.w700 : null,
                          ),
                        ),
                      ),
                      if (noLeido)
                        Container(
                          margin: const EdgeInsets.only(left: 8),
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(
                            color: esquema.primary,
                            shape: BoxShape.circle,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AvatarChat extends StatelessWidget {
  const _AvatarChat(this.c, {this.radio = 24});

  final Conversacion c;
  final double radio;

  @override
  Widget build(BuildContext context) {
    if (!c.esGrupo) {
      return AvatarIniciales(nombre: _repo.tituloDe(c), radio: radio);
    }
    final esquema = Theme.of(context).colorScheme;
    return CircleAvatar(
      radius: radio,
      backgroundColor: esquema.tertiaryContainer,
      foregroundColor: esquema.onTertiaryContainer,
      child: Icon(Icons.groups_2_outlined, size: radio),
    );
  }
}

/// Hora para la lista: "14:05", "Ayer", "lun" o "03/12".
String _horaCorta(DateTime t) {
  final hoy = DateUtils.dateOnly(DateTime.now());
  final dia = DateUtils.dateOnly(t);
  final dias = hoy.difference(dia).inDays;
  String dos(int n) => n.toString().padLeft(2, '0');
  if (dias == 0) return '${dos(t.hour)}:${dos(t.minute)}';
  if (dias == 1) return 'Ayer';
  if (dias < 7) {
    return const ['lun', 'mar', 'mié', 'jue', 'vie', 'sáb', 'dom'][t.weekday -
        1];
  }
  return '${dos(t.day)}/${dos(t.month)}';
}

/// Separador de día dentro del chat: "Hoy", "Ayer" o "lunes 7 de diciembre".
String _dia(DateTime t) {
  final hoy = DateUtils.dateOnly(DateTime.now());
  final dias = hoy.difference(DateUtils.dateOnly(t)).inDays;
  if (dias == 0) return 'Hoy';
  if (dias == 1) return 'Ayer';
  const semana = [
    'lunes',
    'martes',
    'miércoles',
    'jueves',
    'viernes',
    'sábado',
    'domingo',
  ];
  const meses = [
    'enero',
    'febrero',
    'marzo',
    'abril',
    'mayo',
    'junio',
    'julio',
    'agosto',
    'septiembre',
    'octubre',
    'noviembre',
    'diciembre',
  ];
  final base = '${semana[t.weekday - 1]} ${t.day} de ${meses[t.month - 1]}';
  return t.year == hoy.year ? base : '$base de ${t.year}';
}

/// Reloj (enviando), un visto (enviado), dos vistos (leído) o un aviso.
class _IconoLectura extends StatelessWidget {
  const _IconoLectura(this.lectura, {this.tam = 15, this.color});

  final Lectura lectura;
  final double tam;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final esquema = Theme.of(context).colorScheme;
    final base = color ?? esquema.onSurfaceVariant;
    final (icono, tono, texto) = switch (lectura) {
      Lectura.enviando => (Icons.schedule, base, 'Enviando'),
      Lectura.fallido => (Icons.error_outline, esquema.error, 'No se envió'),
      Lectura.enviado => (Icons.done, base, 'Enviado'),
      Lectura.leidoPorAlguna => (Icons.done_all, base, 'Leído por algunas'),
      Lectura.leido => (Icons.done_all, color ?? esquema.tertiary, 'Leído'),
    };
    return Icon(icono, size: tam, color: tono, semanticLabel: texto);
  }
}

void abrirChat(BuildContext context, String id) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => PantallaChat(conversacion: id)),
  );
}

// ============================================================== contactos

class _ListaContactos extends StatelessWidget {
  const _ListaContactos();

  @override
  Widget build(BuildContext context) {
    final usuario = RepositorioCuenta.instancia.usuario;
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.person_add),
        label: const Text('Agregar'),
        onPressed: () => _agregarContacto(context),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 88),
        children: [
          ListTile(
            leading: const Icon(Icons.badge_outlined),
            title: Text('Tu usuario: $usuario'),
            subtitle: const Text(
              'Compártelo solo con quien quieras que te agregue.',
            ),
            trailing: IconButton(
              tooltip: 'Copiar',
              icon: const Icon(Icons.copy),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: usuario));
                _aviso(context, 'Usuario copiado');
              },
            ),
          ),
          const Divider(),
          if (_repo.contactos.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'Todavía no tienes contactos. Toca "Agregar" y escribe el '
                'usuario exacto de la persona.',
                textAlign: TextAlign.center,
              ),
            ),
          for (final id in _repo.contactos)
            ListTile(
              leading: AvatarIniciales(nombre: _repo.nombreDe(id)),
              title: Text(_repo.nombreDe(id)),
              subtitle: _repo.clavesCambiadas.contains(id)
                  ? const Text('⚠ Su clave cambió: verifica el código')
                  : _repo.estaVerificada(id)
                  ? const Text('Verificada en persona')
                  : null,
              trailing: const Icon(Icons.chat_bubble_outline),
              onTap: () async {
                String? conv;
                final ok = await _intentar(context, () async {
                  conv = await _repo.chatCon(id);
                });
                if (ok && context.mounted) abrirChat(context, conv!);
              },
            ),
          if (_repo.bloqueadas.isNotEmpty) ...[
            const Divider(),
            const ListTile(title: Text('Bloqueadas')),
            for (final id in _repo.bloqueadas)
              ListTile(
                leading: const Icon(Icons.block),
                title: Text(_repo.nombreDe(id)),
                trailing: TextButton(
                  onPressed: () =>
                      _intentar(context, () => _repo.desbloquear(id)),
                  child: const Text('Desbloquear'),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Future<void> _agregarContacto(BuildContext context) async {
    final texto = TextEditingController();
    final usuario = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Agregar por usuario'),
        content: TextField(
          controller: texto,
          autofocus: true,
          autocorrect: false,
          decoration: const InputDecoration(
            labelText: 'Usuario exacto',
            helperText: 'Le llegará una solicitud. No verá nada tuyo hasta que la acepte.',
            helperMaxLines: 3,
          ),
          onSubmitted: (v) => Navigator.pop(context, v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, texto.text),
            child: const Text('Enviar solicitud'),
          ),
        ],
      ),
    );
    if (usuario == null || usuario.trim().isEmpty || !context.mounted) return;
    String? resultado;
    final ok = await _intentar(context, () async {
      resultado = await _repo.enviarSolicitud(usuario);
    });
    if (ok && context.mounted) _aviso(context, resultado!);
  }
}

// ============================================================== solicitudes

class _ListaSolicitudes extends StatelessWidget {
  const _ListaSolicitudes();

  @override
  Widget build(BuildContext context) {
    final recibidas = _repo.solicitudes.where((s) => s.recibida).toList();
    final enviadas = _repo.solicitudes.where((s) => !s.recibida).toList();
    return ListView(
      children: [
        const ListTile(title: Text('Recibidas')),
        if (recibidas.isEmpty)
          const ListTile(subtitle: Text('No tienes solicitudes nuevas.')),
        for (final s in recibidas)
          ListTile(
            leading: AvatarIniciales(nombre: _repo.nombreDe(s.de)),
            title: Text(_repo.nombreDe(s.de)),
            subtitle: Text('Quiere agregarte · ${_hora(s.creada.toLocal())}'),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: 'Rechazar',
                  icon: const Icon(Icons.close),
                  onPressed: () => _intentar(
                    context,
                    () => _repo.responderSolicitud(s.de, aceptar: false),
                  ),
                ),
                IconButton(
                  tooltip: 'Bloquear y reportar',
                  icon: const Icon(Icons.report_outlined),
                  onPressed: () => mostrarReporte(context, s.de),
                ),
                IconButton.filled(
                  tooltip: 'Aceptar',
                  icon: const Icon(Icons.check),
                  onPressed: () => _intentar(
                    context,
                    () => _repo.responderSolicitud(s.de, aceptar: true),
                  ),
                ),
              ],
            ),
          ),
        const Divider(),
        const ListTile(title: Text('Enviadas')),
        if (enviadas.isEmpty)
          const ListTile(subtitle: Text('No tienes solicitudes pendientes.')),
        for (final s in enviadas)
          ListTile(
            leading: const Icon(Icons.hourglass_empty),
            title: Text(_repo.nombreDe(s.para)),
            subtitle: const Text('Esperando respuesta'),
            trailing: TextButton(
              onPressed: () =>
                  _intentar(context, () => _repo.cancelarSolicitud(s.para)),
              child: const Text('Cancelar'),
            ),
          ),
      ],
    );
  }
}

// ============================================================== chat

class PantallaChat extends StatefulWidget {
  const PantallaChat({super.key, required this.conversacion});

  final String conversacion;

  @override
  State<PantallaChat> createState() => _PantallaChatState();
}

class _PantallaChatState extends State<PantallaChat> {
  final _texto = TextEditingController();
  bool _cargando = true;

  @override
  void initState() {
    super.initState();
    _texto.addListener(() => setState(() {}));
    _repo.addListener(_marcarLeido);
    _repo
        .cargarMensajes(widget.conversacion)
        .then((_) => _marcarLeido())
        .catchError((Object e) {
          if (mounted) _aviso(context, mensajeErrorMensajes(e));
        })
        .whenComplete(() {
          if (mounted) setState(() => _cargando = false);
        });
  }

  /// Mientras el chat está abierto, todo lo que llega queda leído.
  void _marcarLeido() {
    if (!mounted || _cargando) return;
    _repo.marcarLeido(widget.conversacion);
  }

  @override
  void dispose() {
    _repo.removeListener(_marcarLeido);
    _texto.dispose();
    super.dispose();
  }

  void _enviar() {
    final texto = _texto.text.trim();
    if (texto.isEmpty) return;
    _texto.clear();
    // El mensaje aparece al instante; si falla, queda marcado para
    // reintentar.
    _repo.enviar(widget.conversacion, texto).catchError((Object e) {
      if (mounted) _aviso(context, mensajeErrorMensajes(e));
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _repo,
      builder: (context, _) {
        final c = _repo.conversacion(widget.conversacion);
        if (c == null) {
          return Scaffold(
            appBar: AppBar(),
            body: const EstadoVacio(
              icono: Icons.forum_outlined,
              titulo: 'Conversación no disponible',
              texto: 'Ya no estás en esta conversación.',
            ),
          );
        }
        final tema = Theme.of(context);
        final mensajes = _repo.mensajesDe(c.id);
        final otra = c.esGrupo
            ? null
            : c.ids.firstWhere((i) => i != _repo.yo, orElse: () => '');
        final bloqueada = otra != null && _repo.bloqueadas.contains(otra);
        void abrirInfo() => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => PantallaInfoChat(conversacion: c.id),
          ),
        );
        return Scaffold(
          appBar: AppBar(
            titleSpacing: 0,
            title: InkWell(
              onTap: abrirInfo,
              borderRadius: BorderRadius.circular(12),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                child: Row(
                  children: [
                    _AvatarChat(c, radio: 19),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            _repo.tituloDe(c),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: tema.textTheme.titleMedium,
                          ),
                          Text(
                            c.esGrupo
                                ? '${c.integrantes.length} personas · cifrado'
                                : 'Cifrado de extremo a extremo',
                            style: tema.textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              IconButton(
                tooltip: 'Información',
                icon: const Icon(Icons.info_outline),
                onPressed: abrirInfo,
              ),
            ],
          ),
          body: Column(
            children: [
              if (otra != null && _repo.clavesCambiadas.contains(otra))
                MaterialBanner(
                  content: Text(
                    'La clave de ${_repo.nombreDe(otra)} cambió. Compara el '
                    'código de seguridad en persona antes de seguir escribiendo.',
                  ),
                  actions: [
                    TextButton(
                      onPressed: abrirInfo,
                      child: const Text('Verificar'),
                    ),
                  ],
                ),
              Expanded(
                child: _cargando && mensajes.isEmpty
                    ? const Center(child: CircularProgressIndicator())
                    : _ListaMensajes(c: c, mensajes: mensajes),
              ),
              if (bloqueada)
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Text(
                      'La bloqueaste. Desbloquéala para escribirle.',
                      style: tema.textTheme.bodyMedium!.copyWith(
                        color: tema.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                )
              else
                _BarraEscribir(controlador: _texto, alEnviar: _enviar),
            ],
          ),
        );
      },
    );
  }
}

/// Mensajes con separadores de día, agrupados por remitente.
class _ListaMensajes extends StatelessWidget {
  const _ListaMensajes({required this.c, required this.mensajes});

  final Conversacion c;
  final List<Mensaje> mensajes;

  @override
  Widget build(BuildContext context) {
    // Se dibuja de abajo hacia arriba (reverse) para abrir en lo último.
    final n = mensajes.length;
    return ListView.builder(
      reverse: true,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      itemCount: n + 1,
      itemBuilder: (context, i) {
        if (i == n) return const _AvisoCifrado();
        final m = mensajes[n - 1 - i];
        final anterior = n - 2 - i >= 0 ? mensajes[n - 2 - i] : null;
        final siguiente = i > 0 ? mensajes[n - i] : null;
        final nuevoDia =
            anterior == null || !DateUtils.isSameDay(anterior.creado, m.creado);
        bool mismoGrupo(Mensaje? o) =>
            o != null &&
            o.de == m.de &&
            DateUtils.isSameDay(o.creado, m.creado) &&
            o.creado.difference(m.creado).inMinutes.abs() < 5;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (nuevoDia) _SeparadorDia(_dia(m.creado)),
            _Burbuja(
              c: c,
              m: m,
              primeraDelGrupo: nuevoDia || !mismoGrupo(anterior),
              ultimaDelGrupo: !mismoGrupo(siguiente),
            ),
          ],
        );
      },
    );
  }
}

class _AvisoCifrado extends StatelessWidget {
  const _AvisoCifrado();

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return Center(
      child: Container(
        margin: const EdgeInsets.fromLTRB(24, 12, 24, 16),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: tema.colorScheme.secondaryContainer,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.lock_outline,
              size: 16,
              color: tema.colorScheme.onSecondaryContainer,
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                'Los mensajes y reacciones están cifrados de extremo a extremo. '
                'Nadie más, ni el servidor, puede leerlos.',
                textAlign: TextAlign.center,
                style: tema.textTheme.bodySmall!.copyWith(
                  color: tema.colorScheme.onSecondaryContainer,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SeparadorDia extends StatelessWidget {
  const _SeparadorDia(this.texto);

  final String texto;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
          decoration: ShapeDecoration(
            color: tema.colorScheme.surfaceContainerHigh,
            shape: const StadiumBorder(),
          ),
          child: Text(texto, style: tema.textTheme.labelMedium),
        ),
      ),
    );
  }
}

class _Burbuja extends StatelessWidget {
  const _Burbuja({
    required this.c,
    required this.m,
    required this.primeraDelGrupo,
    required this.ultimaDelGrupo,
  });

  final Conversacion c;
  final Mensaje m;
  final bool primeraDelGrupo;
  final bool ultimaDelGrupo;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final esquema = tema.colorScheme;
    final mio = m.de == _repo.yo;
    final fondo = mio ? esquema.primary : esquema.surfaceContainerHigh;
    final tinta = mio ? esquema.onPrimary : esquema.onSurface;
    final tintaSuave = mio
        ? esquema.onPrimary.withValues(alpha: 0.7)
        : esquema.onSurfaceVariant;
    final reacciones = m.id > 0
        ? _repo.reaccionesDe(c.id, m.id)
        : const <String, List<String>>{};
    const r = Radius.circular(20);
    const rChica = Radius.circular(6);
    final radio = BorderRadius.only(
      topLeft: !mio && !primeraDelGrupo ? rChica : r,
      topRight: mio && !primeraDelGrupo ? rChica : r,
      bottomLeft: !mio && !ultimaDelGrupo
          ? rChica
          : (mio ? r : (ultimaDelGrupo ? rChica : r)),
      bottomRight: mio && !ultimaDelGrupo
          ? rChica
          : (mio ? (ultimaDelGrupo ? rChica : r) : r),
    );
    final hora =
        '${m.creado.hour.toString().padLeft(2, '0')}:${m.creado.minute.toString().padLeft(2, '0')}';

    final burbuja = m.sos
        ? _BurbujaSos(c: c, m: m, mio: mio, hora: hora)
        : Container(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.sizeOf(context).width * 0.76,
            ),
            padding: const EdgeInsets.fromLTRB(14, 9, 12, 7),
            decoration: BoxDecoration(color: fondo, borderRadius: radio),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (c.esGrupo && !mio && primeraDelGrupo)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Text(
                      _repo.nombreDe(m.de),
                      style: tema.textTheme.labelMedium!.copyWith(
                        color: esquema.primary,
                      ),
                    ),
                  ),
                Wrap(
                  alignment: WrapAlignment.end,
                  crossAxisAlignment: WrapCrossAlignment.end,
                  spacing: 10,
                  children: [
                    Text(
                      m.texto ?? m.error!,
                      style: tema.textTheme.bodyLarge!.copyWith(
                        color: m.texto == null ? tintaSuave : tinta,
                        fontStyle: m.texto == null ? FontStyle.italic : null,
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            hora,
                            style: tema.textTheme.labelSmall!.copyWith(
                              color: tintaSuave,
                            ),
                          ),
                          if (mio) ...[
                            const SizedBox(width: 4),
                            _IconoLectura(
                              _repo.lecturaDe(c, m),
                              tam: 15,
                              color: _repo.lecturaDe(c, m) == Lectura.leido
                                  ? esquema.onPrimary
                                  : tintaSuave,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );

    return Padding(
      padding: EdgeInsets.only(top: primeraDelGrupo ? 8 : 2),
      child: Column(
        crossAxisAlignment: mio
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        children: [
          GestureDetector(
            onLongPress: () => _opcionesMensaje(context, c, m),
            onDoubleTap: m.id > 0 && m.texto != null
                ? () => _repo.reaccionar(m, '❤️').catchError((Object e) {
                    if (context.mounted) {
                      _aviso(context, mensajeErrorMensajes(e));
                    }
                  })
                : null,
            child: burbuja,
          ),
          if (m.estado == EstadoEnvio.fallido)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'No se envió',
                    style: tema.textTheme.labelSmall!.copyWith(
                      color: esquema.error,
                    ),
                  ),
                  TextButton(
                    onPressed: () => _repo.reintentar(m).catchError((Object e) {
                      if (context.mounted) {
                        _aviso(context, mensajeErrorMensajes(e));
                      }
                    }),
                    child: const Text('Reintentar'),
                  ),
                ],
              ),
            ),
          if (reacciones.isNotEmpty)
            Transform.translate(
              offset: const Offset(0, -6),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    for (final MapEntry(key: emoji, value: quienes)
                        in reacciones.entries)
                      _ChipReaccion(
                        emoji: emoji,
                        cuantas: quienes.length,
                        mia: quienes.contains(_repo.yo),
                        quienes: quienes,
                        alTocar: () =>
                            _repo.reaccionar(m, emoji).catchError((Object e) {
                              if (context.mounted) {
                                _aviso(context, mensajeErrorMensajes(e));
                              }
                            }),
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Alerta SOS dentro del chat: roja, con ícono y botón a la ubicación.
class _BurbujaSos extends StatelessWidget {
  const _BurbujaSos({
    required this.c,
    required this.m,
    required this.mio,
    required this.hora,
  });

  final Conversacion c;
  final Mensaje m;
  final bool mio;
  final String hora;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    const blanco = Colors.white;
    final suave = blanco.withValues(alpha: 0.82);
    final enlace = m.enlace;
    return Semantics(
      container: true,
      label: mio ? 'Tu alerta SOS' : 'Alerta SOS de ${_repo.nombreDe(m.de)}',
      child: Container(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.82,
        ),
        decoration: BoxDecoration(
          color: colorEmergencia,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: colorEmergenciaProfundo, width: 2),
          boxShadow: [
            BoxShadow(
              color: colorEmergencia.withValues(alpha: 0.35),
              blurRadius: 14,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        padding: const EdgeInsets.fromLTRB(16, 12, 14, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.warning_amber_rounded,
                  color: blanco,
                  size: 26,
                ),
                const SizedBox(width: 8),
                Text(
                  mio ? 'Enviaste una alerta SOS' : 'Alerta SOS',
                  style: tema.textTheme.titleMedium!.copyWith(
                    color: blanco,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              // El enlace ya está en el botón: no hace falta mostrarlo.
              enlace == null
                  ? (m.texto ?? '')
                  : (m.texto ?? '')
                        .replaceAll(enlace, '')
                        .replaceAll('Última ubicación:', '')
                        .trim(),
              style: tema.textTheme.bodyLarge!.copyWith(color: blanco),
            ),
            if (enlace != null) ...[
              const SizedBox(height: 10),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: blanco,
                  foregroundColor: colorEmergenciaProfundo,
                ),
                icon: const Icon(Icons.location_on_outlined),
                label: const Text('Ver ubicación'),
                onPressed: () => launchUrl(
                  Uri.parse(enlace),
                  mode: LaunchMode.externalApplication,
                ),
              ),
            ],
            const SizedBox(height: 6),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  hora,
                  style: tema.textTheme.labelSmall!.copyWith(color: suave),
                ),
                if (mio) ...[
                  const SizedBox(width: 4),
                  _IconoLectura(
                    _repo.lecturaDe(c, m),
                    tam: 15,
                    color: _repo.lecturaDe(c, m) == Lectura.leido
                        ? blanco
                        : suave,
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ChipReaccion extends StatelessWidget {
  const _ChipReaccion({
    required this.emoji,
    required this.cuantas,
    required this.mia,
    required this.quienes,
    required this.alTocar,
  });

  final String emoji;
  final int cuantas;
  final bool mia;
  final List<String> quienes;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final esquema = tema.colorScheme;
    final nombres = quienes
        .map((q) => q == _repo.yo ? 'Tú' : _repo.nombreDe(q))
        .join(', ');
    return Tooltip(
      message: nombres,
      child: Material(
        color: mia ? esquema.primaryContainer : esquema.surfaceContainerLowest,
        shape: StadiumBorder(
          side: BorderSide(
            color: mia ? esquema.primary : esquema.outlineVariant,
            width: mia ? 1.4 : 1,
          ),
        ),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: alTocar,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(emoji, style: const TextStyle(fontSize: 15)),
                if (cuantas > 1) ...[
                  const SizedBox(width: 4),
                  Text('$cuantas', style: tema.textTheme.labelMedium),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Mantener presionado un mensaje: reaccionar, copiar, borrar o reintentar.
Future<void> _opcionesMensaje(
  BuildContext context,
  Conversacion c,
  Mensaje m,
) async {
  final mio = m.de == _repo.yo;
  final tema = Theme.of(context);
  HapticFeedback.selectionClick();
  final opcion = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (context) {
      final actual = m.id > 0 ? _repo.miReaccion(c.id, m.id) : null;
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (m.id > 0 && m.texto != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    for (final e in emojisReaccion)
                      _BotonEmoji(
                        emoji: e,
                        elegido: e == actual,
                        alTocar: () => Navigator.pop(context, 'r:$e'),
                      ),
                  ],
                ),
              ),
            if (m.texto != null)
              ListTile(
                leading: const Icon(Icons.copy_outlined),
                title: const Text('Copiar'),
                onTap: () => Navigator.pop(context, 'copiar'),
              ),
            if (m.estado == EstadoEnvio.fallido) ...[
              ListTile(
                leading: const Icon(Icons.refresh),
                title: const Text('Reintentar'),
                onTap: () => Navigator.pop(context, 'reintentar'),
              ),
              ListTile(
                leading: const Icon(Icons.close),
                title: const Text('Descartar'),
                onTap: () => Navigator.pop(context, 'descartar'),
              ),
            ],
            if (mio && m.id > 0)
              ListTile(
                leading: Icon(
                  Icons.delete_outline,
                  color: tema.colorScheme.error,
                ),
                title: Text(
                  'Borrar para todas',
                  style: TextStyle(color: tema.colorScheme.error),
                ),
                onTap: () => Navigator.pop(context, 'borrar'),
              ),
            const SizedBox(height: 8),
          ],
        ),
      );
    },
  );
  if (opcion == null || !context.mounted) return;
  if (opcion.startsWith('r:')) {
    await _intentar(context, () => _repo.reaccionar(m, opcion.substring(2)));
  } else if (opcion == 'copiar') {
    await Clipboard.setData(ClipboardData(text: m.texto!));
    if (context.mounted) _aviso(context, 'Mensaje copiado');
  } else if (opcion == 'reintentar') {
    await _intentar(context, () => _repo.reintentar(m));
  } else if (opcion == 'descartar') {
    _repo.descartar(m);
  } else if (opcion == 'borrar') {
    final si = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('¿Borrar el mensaje?'),
        content: const Text('Se borra para todas las personas del chat.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Borrar'),
          ),
        ],
      ),
    );
    if (si == true && context.mounted) {
      await _intentar(context, () => _repo.borrarMensaje(m));
    }
  }
}

class _BotonEmoji extends StatelessWidget {
  const _BotonEmoji({
    required this.emoji,
    required this.elegido,
    required this.alTocar,
  });

  final String emoji;
  final bool elegido;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final esquema = Theme.of(context).colorScheme;
    return Material(
      color: elegido ? esquema.primaryContainer : esquema.surfaceContainerHigh,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: alTocar,
        child: SizedBox(
          width: 50,
          height: 50,
          child: Center(
            child: Text(emoji, style: const TextStyle(fontSize: 26)),
          ),
        ),
      ),
    );
  }
}

/// Barra inferior: campo en forma de píldora y botón redondo de enviar.
class _BarraEscribir extends StatelessWidget {
  const _BarraEscribir({required this.controlador, required this.alEnviar});

  final TextEditingController controlador;
  final VoidCallback alEnviar;

  @override
  Widget build(BuildContext context) {
    final esquema = Theme.of(context).colorScheme;
    final hayTexto = controlador.text.trim().isNotEmpty;
    return Material(
      color: esquema.surface,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: TextField(
                  controller: controlador,
                  minLines: 1,
                  maxLines: 6,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(
                    hintText: 'Escribe un mensaje',
                    filled: true,
                    fillColor: esquema.surfaceContainerHigh,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 14,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(28),
                      borderSide: BorderSide.none,
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(28),
                      borderSide: BorderSide.none,
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(28),
                      borderSide: BorderSide(
                        color: esquema.primary,
                        width: 1.5,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              AnimatedScale(
                scale: hayTexto ? 1 : 0.88,
                duration: const Duration(milliseconds: 150),
                child: IconButton.filled(
                  tooltip: 'Enviar',
                  iconSize: 22,
                  style: IconButton.styleFrom(fixedSize: const Size(52, 52)),
                  onPressed: hayTexto ? alEnviar : null,
                  icon: const Icon(Icons.send_rounded),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================================== información

class PantallaInfoChat extends StatelessWidget {
  const PantallaInfoChat({super.key, required this.conversacion});

  final String conversacion;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _repo,
      builder: (context, _) {
        final c = _repo.conversacion(conversacion);
        if (c == null) {
          return Scaffold(
            appBar: AppBar(),
            body: const Center(
              child: Text('Ya no estás en esta conversación.'),
            ),
          );
        }
        return Scaffold(
          appBar: AppBar(title: Text(_repo.tituloDe(c))),
          body: c.esGrupo ? _InfoGrupo(c) : _InfoDirecta(c),
        );
      },
    );
  }
}

class _InfoDirecta extends StatelessWidget {
  const _InfoDirecta(this.c);

  final Conversacion c;

  @override
  Widget build(BuildContext context) {
    final otra = c.ids.firstWhere((i) => i != _repo.yo);
    final codigo = _repo.codigoCon(otra);
    final bloqueada = _repo.bloqueadas.contains(otra);
    final verificada = _repo.estaVerificada(otra);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          'Código de seguridad',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        const Text(
          'Compáralo en persona con el de su teléfono. Si coincide, nadie '
          '(ni siquiera el servidor) puede leer este chat.',
        ),
        const SizedBox(height: 12),
        SelectableText(
          codigo ?? 'Aún no disponible',
          style: const TextStyle(
            fontFamily: 'monospace',
            fontSize: 18,
            height: 1.6,
          ),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Lo verifiqué en persona'),
          value: verificada,
          onChanged: (v) => _repo.marcarVerificada(otra, v),
        ),
        const Divider(),
        if (_repo.contactos.contains(otra) && !bloqueada)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            secondary: const Icon(Icons.sos_outlined),
            title: const Text('Avisarle cuando active el SOS'),
            subtitle: const Text(
              'Le llega una alerta cifrada con tu ubicación en este chat, '
              'además de los SMS.',
            ),
            value: _repo.recibeSos(otra),
            onChanged: (v) => _repo.cambiarRecibeSos(otra, v),
          ),
        ListTile(
          leading: Icon(bloqueada ? Icons.lock_open : Icons.block),
          title: Text(bloqueada ? 'Desbloquear' : 'Bloquear'),
          subtitle: bloqueada
              ? null
              : const Text(
                  'No podrá escribirte ni enviarte solicitudes. No se le avisa.',
                ),
          onTap: () => _intentar(
            context,
            () => bloqueada ? _repo.desbloquear(otra) : _repo.bloquear(otra),
          ),
        ),
        ListTile(
          leading: Icon(
            Icons.report_outlined,
            color: Theme.of(context).colorScheme.error,
          ),
          title: const Text('Reportar'),
          onTap: () => mostrarReporte(context, otra, conversacion: c.id),
        ),
        if (_repo.contactos.contains(otra))
          ListTile(
            leading: const Icon(Icons.person_remove_outlined),
            title: const Text('Eliminar contacto'),
            onTap: () => _intentar(context, () => _repo.eliminarContacto(otra)),
          ),
      ],
    );
  }
}

class _InfoGrupo extends StatelessWidget {
  const _InfoGrupo(this.c);

  final Conversacion c;

  @override
  Widget build(BuildContext context) {
    final soyAdmin = c.esAdmin(_repo.yo);
    final sinAgregar = _repo.contactos
        .where((x) => !c.ids.contains(x))
        .toList();
    return ListView(
      children: [
        ListTile(
          leading: const Icon(Icons.group),
          title: Text(c.nombre ?? 'Grupo'),
          subtitle: const Text('El nombre también va cifrado'),
          trailing: soyAdmin
              ? IconButton(
                  tooltip: 'Cambiar nombre',
                  icon: const Icon(Icons.edit),
                  onPressed: () => _renombrar(context),
                )
              : null,
        ),
        const ListTile(
          dense: true,
          leading: Icon(Icons.lock_outline),
          title: Text(
            'Quien entra no ve los mensajes anteriores, y quien sale no ve '
            'los siguientes: la clave cambia cada vez.',
          ),
        ),
        const Divider(),
        ListTile(title: Text('${c.integrantes.length} personas')),
        for (final i in c.integrantes)
          ListTile(
            leading: const CircleAvatar(child: Icon(Icons.person)),
            title: Text(
              i.usuaria == _repo.yo ? 'Tú' : _repo.nombreDe(i.usuaria),
            ),
            subtitle: i.admin ? const Text('Administradora') : null,
            trailing: i.usuaria == _repo.yo
                ? null
                : PopupMenuButton<String>(
                    onSelected: (op) => switch (op) {
                      'quitar' => _intentar(
                        context,
                        () => _repo.quitarDelGrupo(c.id, i.usuaria),
                      ),
                      'admin' => _intentar(
                        context,
                        () => _repo.hacerAdmin(c.id, i.usuaria),
                      ),
                      'bloquear' => _intentar(
                        context,
                        () => _repo.bloquear(i.usuaria),
                      ),
                      _ => mostrarReporte(
                        context,
                        i.usuaria,
                        conversacion: c.id,
                      ),
                    },
                    itemBuilder: (_) => [
                      if (soyAdmin)
                        const PopupMenuItem(
                          value: 'quitar',
                          child: Text('Quitar del grupo'),
                        ),
                      if (soyAdmin && !i.admin)
                        const PopupMenuItem(
                          value: 'admin',
                          child: Text('Hacer administradora'),
                        ),
                      if (!_repo.bloqueadas.contains(i.usuaria))
                        const PopupMenuItem(
                          value: 'bloquear',
                          child: Text('Bloquear'),
                        ),
                      const PopupMenuItem(
                        value: 'reportar',
                        child: Text('Reportar'),
                      ),
                    ],
                  ),
          ),
        if (soyAdmin && sinAgregar.isNotEmpty)
          ListTile(
            leading: const Icon(Icons.person_add),
            title: const Text('Agregar personas'),
            onTap: () async {
              final elegidas = await _elegirContactos(context, sinAgregar);
              if (elegidas == null || elegidas.isEmpty || !context.mounted) {
                return;
              }
              await _intentar(
                context,
                () => _repo.agregarAlGrupo(c.id, elegidas),
              );
            },
          ),
        const Divider(),
        ListTile(
          leading: Icon(
            Icons.logout,
            color: Theme.of(context).colorScheme.error,
          ),
          title: const Text('Salir del grupo'),
          onTap: () async {
            final ok = await _intentar(
              context,
              () => _repo.salirDelGrupo(c.id),
            );
            if (ok && context.mounted) {
              Navigator.of(context).popUntil((r) => r.isFirst);
            }
          },
        ),
      ],
    );
  }

  Future<void> _renombrar(BuildContext context) async {
    final texto = TextEditingController(text: c.nombre);
    final nombre = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Nombre del grupo'),
        content: TextField(controller: texto, maxLength: 60, autofocus: true),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, texto.text),
            child: const Text('Guardar'),
          ),
        ],
      ),
    );
    if (nombre == null || !context.mounted) return;
    await _intentar(context, () => _repo.renombrarGrupo(c.id, nombre));
  }
}

Future<List<String>?> _elegirContactos(
  BuildContext context,
  List<String> opciones,
) {
  final elegidas = <String>{};
  return showDialog<List<String>>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: const Text('Elegir contactos'),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final id in opciones)
                CheckboxListTile(
                  title: Text(_repo.nombreDe(id)),
                  value: elegidas.contains(id),
                  onChanged: (v) => setState(
                    () => v == true ? elegidas.add(id) : elegidas.remove(id),
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, elegidas.toList()),
            child: const Text('Agregar'),
          ),
        ],
      ),
    ),
  );
}

// ============================================================== nuevo grupo

class PantallaNuevoGrupo extends StatefulWidget {
  const PantallaNuevoGrupo({super.key});

  @override
  State<PantallaNuevoGrupo> createState() => _PantallaNuevoGrupoState();
}

class _PantallaNuevoGrupoState extends State<PantallaNuevoGrupo> {
  final _nombre = TextEditingController();
  final _elegidas = <String>{};
  bool _creando = false;

  @override
  Widget build(BuildContext context) {
    final contactos = _repo.contactos;
    return Scaffold(
      appBar: AppBar(title: const Text('Nuevo grupo')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _creando ? null : _crear,
        icon: const Icon(Icons.check),
        label: const Text('Crear'),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 88),
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
              controller: _nombre,
              maxLength: 60,
              decoration: const InputDecoration(labelText: 'Nombre del grupo'),
            ),
          ),
          ListTile(
            title: Text('Integrantes (${_elegidas.length + 1} con contigo)'),
            subtitle: const Text('Solo puedes agregar a tus contactos.'),
          ),
          if (contactos.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Text('Primero agrega contactos por su usuario.'),
            ),
          for (final id in contactos)
            CheckboxListTile(
              title: Text(_repo.nombreDe(id)),
              value: _elegidas.contains(id),
              onChanged: (v) => setState(
                () => v == true ? _elegidas.add(id) : _elegidas.remove(id),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _crear() async {
    if (_nombre.text.trim().isEmpty) {
      _aviso(context, 'Ponle un nombre al grupo.');
      return;
    }
    if (_elegidas.isEmpty) {
      _aviso(context, 'Elige al menos una persona.');
      return;
    }
    setState(() => _creando = true);
    String? id;
    final ok = await _intentar(context, () async {
      id = await _repo.crearGrupo(_nombre.text, _elegidas.toList());
    });
    if (!mounted) return;
    setState(() => _creando = false);
    if (ok) {
      Navigator.of(context).pop();
      abrirChat(context, id!);
    }
  }
}

// ============================================================== reporte

Future<void> mostrarReporte(
  BuildContext context,
  String usuaria, {
  String? conversacion,
}) async {
  var motivo = 'acoso';
  var compartir = false;
  var bloquear = true;
  final detalle = TextEditingController();
  final enviar = await showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: Text('Reportar a ${_repo.nombreDe(usuaria)}'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              RadioGroup<String>(
                groupValue: motivo,
                onChanged: (v) => setState(() => motivo = v!),
                child: Column(
                  children: [
                    for (final MapEntry(:key, :value) in motivosReporte.entries)
                      RadioListTile<String>(
                        dense: true,
                        value: key,
                        title: Text(value),
                      ),
                  ],
                ),
              ),
              TextField(
                controller: detalle,
                maxLength: 2000,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Qué pasó (opcional)',
                ),
              ),
              if (conversacion != null)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: compartir,
                  onChanged: (v) => setState(() => compartir = v!),
                  title: const Text(
                    'Compartir los últimos mensajes de este chat',
                  ),
                  subtitle: const Text(
                    'Los chats están cifrados: el equipo solo podrá leerlos '
                    'si tú los compartes aquí.',
                  ),
                ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: bloquear,
                onChanged: (v) => setState(() => bloquear = v!),
                title: const Text('Bloquear también'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Reportar'),
          ),
        ],
      ),
    ),
  );
  if (enviar != true || !context.mounted) return;
  final ok = await _intentar(
    context,
    () => _repo.reportar(
      usuaria: usuaria,
      motivo: motivo,
      detalle: detalle.text,
      conversacion: conversacion,
      compartir: compartir,
      bloquearTambien: bloquear,
    ),
  );
  if (ok && context.mounted) {
    _aviso(context, 'Gracias. Revisaremos el reporte.');
  }
}
