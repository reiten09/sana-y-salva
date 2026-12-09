import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../cuenta/repositorio_cuenta.dart';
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
        icon: const Icon(Icons.group_add),
        label: const Text('Nuevo grupo'),
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const PantallaNuevoGrupo()),
        ),
      ),
      body: convs.isEmpty
          ? ListView(
              children: const [
                Padding(
                  padding: EdgeInsets.all(32),
                  child: Text(
                    'Aún no tienes chats.\n\nAgrega a alguien por su usuario en '
                    '"Contactos" y, cuando acepte, toca su nombre para escribirle.',
                    textAlign: TextAlign.center,
                  ),
                ),
              ],
            )
          : ListView.builder(
              itemCount: convs.length,
              itemBuilder: (context, i) {
                final c = convs[i];
                return ListTile(
                  leading: CircleAvatar(
                    child: Icon(c.esGrupo ? Icons.group : Icons.person),
                  ),
                  title: Text(_repo.tituloDe(c)),
                  subtitle: Text(
                    c.esGrupo
                        ? '${c.integrantes.length} personas'
                        : 'Chat cifrado',
                  ),
                  trailing: Text(_hora(c.actualizada.toLocal())),
                  onTap: () => abrirChat(context, c.id),
                );
              },
            ),
    );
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
              leading: const CircleAvatar(child: Icon(Icons.person)),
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
            leading: const CircleAvatar(child: Icon(Icons.person_outline)),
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
  bool _enviando = false;

  @override
  void initState() {
    super.initState();
    _repo.cargarMensajes(widget.conversacion).catchError((Object e) {
      if (mounted) _aviso(context, mensajeErrorMensajes(e));
    });
  }

  @override
  void dispose() {
    _texto.dispose();
    super.dispose();
  }

  Future<void> _enviar() async {
    final texto = _texto.text;
    if (texto.trim().isEmpty || _enviando) return;
    setState(() => _enviando = true);
    final ok = await _intentar(
      context,
      () => _repo.enviar(widget.conversacion, texto),
    );
    if (!mounted) return;
    setState(() => _enviando = false);
    if (ok) _texto.clear();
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
            body: const Center(
              child: Text('Ya no estás en esta conversación.'),
            ),
          );
        }
        final mensajes = _repo.mensajesDe(c.id).reversed.toList();
        final otra = c.esGrupo ? null : c.ids.firstWhere((i) => i != _repo.yo);
        final bloqueada = otra != null && _repo.bloqueadas.contains(otra);
        final esquema = Theme.of(context).colorScheme;
        return Scaffold(
          appBar: AppBar(
            title: Text(_repo.tituloDe(c)),
            actions: [
              IconButton(
                tooltip: 'Información',
                icon: const Icon(Icons.info_outline),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => PantallaInfoChat(conversacion: c.id),
                  ),
                ),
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
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => PantallaInfoChat(conversacion: c.id),
                        ),
                      ),
                      child: const Text('Verificar'),
                    ),
                  ],
                ),
              Expanded(
                child: ListView.builder(
                  reverse: true,
                  padding: const EdgeInsets.all(8),
                  itemCount: mensajes.length,
                  itemBuilder: (context, i) {
                    final m = mensajes[i];
                    final mio = m.de == _repo.yo;
                    return Align(
                      alignment: mio
                          ? Alignment.centerRight
                          : Alignment.centerLeft,
                      child: GestureDetector(
                        onLongPress: mio ? () => _borrar(m) : null,
                        child: Container(
                          constraints: BoxConstraints(
                            maxWidth: MediaQuery.of(context).size.width * 0.78,
                          ),
                          margin: const EdgeInsets.symmetric(vertical: 3),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: mio
                                ? esquema.primaryContainer
                                : esquema.surfaceContainerHigh,
                            borderRadius: BorderRadius.only(
                              topLeft: const Radius.circular(20),
                              topRight: const Radius.circular(20),
                              bottomLeft: Radius.circular(mio ? 20 : 6),
                              bottomRight: Radius.circular(mio ? 6 : 20),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (c.esGrupo && !mio)
                                Text(
                                  _repo.nombreDe(m.de),
                                  style: Theme.of(context).textTheme.labelSmall,
                                ),
                              Text(
                                m.texto ?? m.error!,
                                style: m.texto == null
                                    ? const TextStyle(
                                        fontStyle: FontStyle.italic,
                                      )
                                    : null,
                              ),
                              Text(
                                _hora(m.creado),
                                style: Theme.of(context).textTheme.labelSmall,
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              SafeArea(
                top: false,
                child: bloqueada
                    ? const Padding(
                        padding: EdgeInsets.all(16),
                        child: Text(
                          'La bloqueaste. Desbloquéala para escribirle.',
                        ),
                      )
                    : Padding(
                        padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                        child: Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _texto,
                                minLines: 1,
                                maxLines: 5,
                                textCapitalization:
                                    TextCapitalization.sentences,
                                decoration: const InputDecoration(
                                  hintText: 'Mensaje cifrado',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            IconButton.filled(
                              tooltip: 'Enviar',
                              onPressed: _enviando ? null : _enviar,
                              icon: const Icon(Icons.send),
                            ),
                          ],
                        ),
                      ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _borrar(Mensaje m) async {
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
    if (si == true && mounted) {
      await _intentar(context, () => _repo.borrarMensaje(m));
    }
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
