import 'package:material_ui/material_ui.dart';

import '../../app/componentes.dart';
import '../../servicios/servicios.dart';
import '../../servicios/servidor_admin.dart';
import '../../servicios/servidor_cuentas.dart';
import '../../servicios/servidor_sugerencias.dart';
import '../mensajes/modelos.dart';

String _fecha(DateTime f) {
  String dos(int n) => n.toString().padLeft(2, '0');
  return '${dos(f.day)}/${dos(f.month)}/${f.year} ${dos(f.hour)}:${dos(f.minute)}';
}

String _error(Object e) =>
    e is ErrorServidor ? e.mensaje : 'Algo salió mal. Inténtalo de nuevo.';

void _aviso(BuildContext context, String texto) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(texto)));

/// Sección solo para administradoras: reportes, sugerencias, cuentas y el
/// registro de lo que hace el equipo.
///
/// Aquí no hay forma de leer mensajes ni evidencia: están cifrados de
/// extremo a extremo y el servidor no tiene las claves.
class PantallaAdmin extends StatelessWidget {
  const PantallaAdmin({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Administración'),
          bottom: const TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [
              Tab(text: 'Reportes'),
              Tab(text: 'Sugerencias'),
              Tab(text: 'Cuentas'),
              Tab(text: 'Registro'),
            ],
          ),
        ),
        body: const Column(
          children: [
            _AvisoPrivacidad(),
            Expanded(
              child: TabBarView(
                children: [
                  _PestanaReportes(),
                  _PestanaSugerencias(),
                  _PestanaCuentas(),
                  _PestanaRegistro(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AvisoPrivacidad extends StatelessWidget {
  const _AvisoPrivacidad();

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      color: c.secondaryContainer,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          Icon(Icons.lock_outline, size: 20, color: c.onSecondaryContainer),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'No puedes leer mensajes ni evidencia: están cifrados. En un '
              'reporte solo ves lo que la persona eligió compartir. Todo lo '
              'que hagas aquí queda registrado.',
              style: TextStyle(color: c.onSecondaryContainer, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}

/// Lista con filtro por estado, recarga y estados de carga y error.
class _Lista<T> extends StatefulWidget {
  const _Lista({
    super.key,
    required this.estados,
    required this.cargar,
    required this.fila,
    required this.vacio,
  });

  final Map<String, String> estados;
  final Future<List<T>> Function(String? estado) cargar;
  final Widget Function(BuildContext, T, VoidCallback recargar) fila;
  final String vacio;

  @override
  State<_Lista<T>> createState() => _ListaState<T>();
}

class _ListaState<T> extends State<_Lista<T>> {
  String? _estado;
  late Future<List<T>> _datos;

  @override
  void initState() {
    super.initState();
    _estado = widget.estados.keys.first;
    _datos = widget.cargar(_estado);
  }

  void _recargar() => setState(() {
    _datos = widget.cargar(_estado);
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
          child: Row(
            children: [
              for (final MapEntry(:key, :value) in {
                ...widget.estados,
                '': 'Todos',
              }.entries)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(value),
                    selected: (_estado ?? '') == key,
                    onSelected: (_) {
                      _estado = key.isEmpty ? null : key;
                      _recargar();
                    },
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: FutureBuilder<List<T>>(
            future: _datos,
            builder: (context, s) {
              if (s.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              if (s.hasError) {
                return _Error(texto: _error(s.error!), reintentar: _recargar);
              }
              final datos = s.data!;
              return RefreshIndicator(
                onRefresh: () async => _recargar(),
                child: datos.isEmpty
                    ? ListView(
                        children: [
                          Padding(
                            padding: const EdgeInsets.all(32),
                            child: Text(
                              widget.vacio,
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ],
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
                        itemCount: datos.length,
                        itemBuilder: (context, i) =>
                            widget.fila(context, datos[i], _recargar),
                      ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _Error extends StatelessWidget {
  const _Error({required this.texto, required this.reintentar});
  final String texto;
  final VoidCallback reintentar;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(texto, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: reintentar,
            child: const Text('Reintentar'),
          ),
        ],
      ),
    ),
  );
}

/// Pide estado y nota. Devuelve `null` si cancela.
Future<(String, String?)?> _pedirEstado(
  BuildContext context, {
  required String titulo,
  required Map<String, String> estados,
  required String actual,
  String? nota,
}) {
  var estado = actual;
  return showDialog<(String, String?)>(
    context: context,
    builder: (context) => _ConTexto(
      inicial: nota,
      builder: (context, texto) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: Text(titulo),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final MapEntry(:key, :value) in estados.entries)
                      ChoiceChip(
                        label: Text(value),
                        selected: estado == key,
                        onSelected: (_) => setState(() => estado = key),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: texto,
                  maxLength: 1000,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Nota interna (opcional)',
                    helperText: 'Solo la ve el equipo.',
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
              onPressed: () => Navigator.pop(context, (
                estado,
                texto.text.trim().isEmpty ? null : texto.text.trim(),
              )),
              child: const Text('Guardar'),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Crea un [TextEditingController] y lo libera cuando el diálogo termina de
/// cerrarse (no antes: la animación de salida todavía lo usa).
class _ConTexto extends StatefulWidget {
  const _ConTexto({required this.builder, this.inicial});
  final String? inicial;
  final Widget Function(BuildContext, TextEditingController) builder;

  @override
  State<_ConTexto> createState() => _ConTextoState();
}

class _ConTextoState extends State<_ConTexto> {
  late final _texto = TextEditingController(text: widget.inicial ?? '');

  @override
  void dispose() {
    _texto.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _texto);
}

Future<void> _guardar(
  BuildContext context,
  Future<void> Function() accion,
  String listo,
  VoidCallback recargar,
) async {
  try {
    await accion();
    if (context.mounted) _aviso(context, listo);
    recargar();
  } catch (e) {
    if (context.mounted) _aviso(context, _error(e));
  }
}

class _Etiqueta extends StatelessWidget {
  const _Etiqueta(this.texto, {this.fuerte = false});
  final String texto;
  final bool fuerte;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: fuerte ? c.errorContainer : c.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        texto,
        style: TextStyle(
          fontSize: 12,
          color: fuerte ? c.onErrorContainer : c.onSurfaceVariant,
        ),
      ),
    );
  }
}

// ============================================================== reportes

class _PestanaReportes extends StatelessWidget {
  const _PestanaReportes();

  @override
  Widget build(BuildContext context) => _Lista<ReporteAdmin>(
    estados: estadosReporte,
    cargar: (e) => Servicios.admin.reportes(estado: e),
    vacio: 'No hay reportes aquí.',
    fila: (context, r, recargar) => Card(
      child: ExpansionTile(
        shape: const Border(),
        title: Text(
          '@${r.usuarioReportado} · ${motivosReporte[r.motivo] ?? r.motivo}',
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              _Etiqueta(estadosReporte[r.estado] ?? r.estado),
              _Etiqueta(
                r.reportesContra == 1
                    ? '1 reporte'
                    : '${r.reportesContra} reportes',
                fuerte: r.reportesContra >= 3,
              ),
              if (r.reportadaSuspendida)
                const _Etiqueta('Suspendida', fuerte: true),
              _Etiqueta(_fecha(r.creado)),
            ],
          ),
        ),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Reportó: ${r.reportante == null ? '(cuenta borrada)' : '@${r.reportante}'}',
          ),
          if (r.detalle != null) ...[
            const SizedBox(height: 8),
            Text(r.detalle!),
          ],
          const SizedBox(height: 8),
          if (r.mensajes.isEmpty)
            const Text(
              'No compartió mensajes.',
              style: TextStyle(fontStyle: FontStyle.italic),
            )
          else ...[
            Text(
              'Mensajes que eligió compartir (${r.mensajes.length}):',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            for (final m in r.mensajes)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('${m.de}: ${m.texto}'),
              ),
          ],
          if (r.nota != null) ...[
            const SizedBox(height: 8),
            Text('Nota: ${r.nota}'),
          ],
          if (r.revisadoPor != null && r.revisadoEn != null)
            Text(
              'Revisado por @${r.revisadoPor} el ${_fecha(r.revisadoEn!)}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              FilledButton.tonal(
                onPressed: () async {
                  final r2 = await _pedirEstado(
                    context,
                    titulo: 'Reporte #${r.id}',
                    estados: estadosReporte,
                    actual: r.estado,
                    nota: r.nota,
                  );
                  if (r2 == null || !context.mounted) return;
                  await _guardar(
                    context,
                    () => Servicios.admin.cambiarReporte(r.id, r2.$1, r2.$2),
                    'Reporte actualizado.',
                    recargar,
                  );
                },
                child: const Text('Cambiar estado'),
              ),
              if (r.reportada != null)
                OutlinedButton(
                  onPressed: () async {
                    final hecho = await _moderar(
                      context,
                      usuaria: r.reportada!,
                      usuario: r.usuarioReportado,
                      suspendida: r.reportadaSuspendida,
                    );
                    if (hecho) recargar();
                  },
                  child: Text(
                    r.reportadaSuspendida ? 'Moderar cuenta' : 'Suspender',
                  ),
                ),
            ],
          ),
        ],
      ),
    ),
  );
}

// ============================================================== sugerencias

class _PestanaSugerencias extends StatelessWidget {
  const _PestanaSugerencias();

  static final _categorias = {
    for (final c in CategoriaSugerencia.values) c.clave: c.nombre,
  };

  @override
  Widget build(BuildContext context) => _Lista<SugerenciaAdmin>(
    estados: estadosSugerencia,
    cargar: (e) => Servicios.admin.sugerencias(estado: e),
    vacio: 'No hay sugerencias aquí.',
    fila: (context, s, recargar) => Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () async {
          final r = await _pedirEstado(
            context,
            titulo: 'Sugerencia',
            estados: estadosSugerencia,
            actual: s.estado,
            nota: s.nota,
          );
          if (r == null || !context.mounted) return;
          await _guardar(
            context,
            () => Servicios.admin.cambiarSugerencia(s.id, r.$1, r.$2),
            'Sugerencia actualizada.',
            recargar,
          );
        },
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  _Etiqueta(_categorias[s.categoria] ?? s.categoria),
                  _Etiqueta(estadosSugerencia[s.estado] ?? s.estado),
                  if (s.valoracion != null) _Etiqueta('${s.valoracion}/5'),
                  _Etiqueta(s.autora == null ? 'Anónima' : '@${s.autora}'),
                  _Etiqueta(_fecha(s.creada)),
                ],
              ),
              const SizedBox(height: 8),
              Text(s.texto),
              if (s.versionApp != null || s.dispositivo != null) ...[
                const SizedBox(height: 6),
                Text(
                  [?s.versionApp, ?s.dispositivo].join(' · '),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
              if (s.nota != null) ...[
                const SizedBox(height: 6),
                Text(
                  'Nota: ${s.nota}',
                  style: const TextStyle(fontStyle: FontStyle.italic),
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}

// ============================================================== cuentas

class _PestanaCuentas extends StatefulWidget {
  const _PestanaCuentas();

  @override
  State<_PestanaCuentas> createState() => _PestanaCuentasState();
}

class _PestanaCuentasState extends State<_PestanaCuentas> {
  final _texto = TextEditingController();
  Future<List<CuentaAdmin>>? _resultado;

  @override
  void dispose() {
    _texto.dispose();
    super.dispose();
  }

  void _buscar() {
    final t = _texto.text.trim().toLowerCase();
    if (t.length < 2) return;
    setState(() => _resultado = Servicios.admin.buscarCuentas(t));
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: TextField(
            controller: _texto,
            textInputAction: TextInputAction.search,
            autocorrect: false,
            onSubmitted: (_) => _buscar(),
            decoration: InputDecoration(
              labelText: 'Buscar por usuario',
              prefixText: '@',
              suffixIcon: IconButton(
                tooltip: 'Buscar',
                icon: const Icon(Icons.search),
                onPressed: _buscar,
              ),
            ),
          ),
        ),
        Expanded(
          child: _resultado == null
              ? const EstadoVacio(
                  icono: Icons.manage_accounts_outlined,
                  titulo: 'Busca una cuenta',
                  texto: 'Escribe al menos 2 letras del usuario.',
                )
              : FutureBuilder<List<CuentaAdmin>>(
                  future: _resultado,
                  builder: (context, s) {
                    if (s.connectionState != ConnectionState.done) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    if (s.hasError) {
                      return _Error(
                        texto: _error(s.error!),
                        reintentar: _buscar,
                      );
                    }
                    final cuentas = s.data!;
                    if (cuentas.isEmpty) {
                      return const Center(
                        child: Text('Ninguna cuenta coincide.'),
                      );
                    }
                    return ListView(
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
                      children: [
                        for (final c in cuentas) _filaCuenta(context, c),
                      ],
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _filaCuenta(BuildContext context, CuentaAdmin c) {
    final estado = switch (c.suspension) {
      'bloqueada' => 'Bloqueada',
      'suspendida' => 'Suspendida hasta ${_fecha(c.hasta!)}',
      _ => null,
    };
    return Card(
      child: ListTile(
        leading: AvatarIniciales(nombre: c.usuario, radio: 20),
        title: Text('@${c.usuario}'),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Desde ${_fecha(c.creada)} · '
              '${c.reportesRecibidos} ${c.reportesRecibidos == 1 ? 'reporte' : 'reportes'}',
            ),
            if (estado != null)
              Text(
                c.motivo == null ? estado : '$estado · ${c.motivo}',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
        trailing: c.esAdmin
            ? const _Etiqueta('Admin')
            : IconButton(
                tooltip: 'Moderar',
                icon: const Icon(Icons.gavel_outlined),
                onPressed: () async {
                  final hecho = await _moderar(
                    context,
                    usuaria: c.id,
                    usuario: c.usuario,
                    suspendida: c.suspension != null,
                  );
                  if (hecho) _buscar();
                },
              ),
      ),
    );
  }
}

/// Suspender, bloquear o reactivar. Devuelve `true` si se hizo algo.
Future<bool> _moderar(
  BuildContext context, {
  required String usuaria,
  required String usuario,
  required bool suspendida,
}) async {
  var accion = suspendida ? AccionCuenta.reactivar : AccionCuenta.suspender;
  var dias = 7;
  final motivoElegido = await showDialog<String>(
    context: context,
    builder: (context) => _ConTexto(
      builder: (context, motivo) => StatefulBuilder(
        builder: (context, setState) {
          final necesitaMotivo = accion != AccionCuenta.reactivar;
          final listo = !necesitaMotivo || motivo.text.trim().length >= 3;
          return AlertDialog(
            title: Text('Moderar a @$usuario'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  RadioGroup<AccionCuenta>(
                    groupValue: accion,
                    onChanged: (v) => setState(() => accion = v!),
                    child: const Column(
                      children: [
                        RadioListTile(
                          value: AccionCuenta.suspender,
                          title: Text('Suspender por unos días'),
                        ),
                        RadioListTile(
                          value: AccionCuenta.bloquear,
                          title: Text('Bloquear la cuenta'),
                          subtitle: Text('Sin fecha de término.'),
                        ),
                        RadioListTile(
                          value: AccionCuenta.reactivar,
                          title: Text('Reactivar'),
                        ),
                      ],
                    ),
                  ),
                  if (accion == AccionCuenta.suspender)
                    Row(
                      children: [
                        const Text('Días:'),
                        Expanded(
                          child: Slider(
                            value: dias.toDouble(),
                            min: 1,
                            max: 90,
                            divisions: 89,
                            label: '$dias',
                            onChanged: (v) => setState(() => dias = v.round()),
                          ),
                        ),
                        SizedBox(width: 32, child: Text('$dias')),
                      ],
                    ),
                  if (necesitaMotivo)
                    TextField(
                      controller: motivo,
                      maxLength: 500,
                      maxLines: 2,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        labelText: 'Motivo',
                        helperText: 'Queda en el registro del equipo.',
                      ),
                    ),
                  const SizedBox(height: 8),
                  Text(
                    'Una cuenta suspendida no puede iniciar sesión, escribir '
                    'mensajes, pedir contactos ni reportar. El botón SOS de su '
                    'teléfono sigue funcionando.',
                    style: Theme.of(context).textTheme.bodySmall,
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
                onPressed: listo
                    ? () => Navigator.pop(context, motivo.text.trim())
                    : null,
                child: Text(switch (accion) {
                  AccionCuenta.suspender => 'Suspender',
                  AccionCuenta.bloquear => 'Bloquear',
                  AccionCuenta.reactivar => 'Reactivar',
                }),
              ),
            ],
          );
        },
      ),
    ),
  );
  if (motivoElegido == null || !context.mounted) return false;
  try {
    await Servicios.admin.moderarCuenta(
      usuaria,
      accion,
      dias: accion == AccionCuenta.suspender ? dias : null,
      motivo: accion == AccionCuenta.reactivar ? null : motivoElegido,
    );
    if (context.mounted) {
      _aviso(context, switch (accion) {
        AccionCuenta.suspender => '@$usuario quedó suspendida por $dias días.',
        AccionCuenta.bloquear => '@$usuario quedó bloqueada.',
        AccionCuenta.reactivar => '@$usuario se reactivó.',
      });
    }
    return true;
  } catch (e) {
    if (context.mounted) _aviso(context, _error(e));
    return false;
  }
}

// ============================================================== registro

class _PestanaRegistro extends StatefulWidget {
  const _PestanaRegistro();

  @override
  State<_PestanaRegistro> createState() => _PestanaRegistroState();
}

class _PestanaRegistroState extends State<_PestanaRegistro> {
  late Future<List<AccionAdmin>> _datos = Servicios.admin.registro();

  static const _nombres = {
    'ver_reportes': 'Miró los reportes',
    'cambiar_reporte': 'Cambió un reporte',
    'cambiar_sugerencia': 'Cambió una sugerencia',
    'suspender': 'Suspendió',
    'bloquear': 'Bloqueó',
    'reactivar': 'Reactivó',
  };

  static const _iconos = {
    'ver_reportes': Icons.visibility_outlined,
    'cambiar_reporte': Icons.flag_outlined,
    'cambiar_sugerencia': Icons.rate_review_outlined,
    'suspender': Icons.pause_circle_outline,
    'bloquear': Icons.block,
    'reactivar': Icons.play_circle_outline,
  };

  void _recargar() => setState(() {
    _datos = Servicios.admin.registro();
  });

  String _detalle(AccionAdmin a) {
    final d = a.detalle ?? const {};
    return [
      if (a.objetivo != null) a.objetivo!.replaceFirst('cuenta:', '@'),
      if (d['de'] != null && d['a'] != null) '${d['de']} → ${d['a']}',
      if (d['dias'] != null) '${d['dias']} días',
      if (d['motivo'] != null) '«${d['motivo']}»',
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<AccionAdmin>>(
      future: _datos,
      builder: (context, s) {
        if (s.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (s.hasError) {
          return _Error(texto: _error(s.error!), reintentar: _recargar);
        }
        final acciones = s.data!;
        return RefreshIndicator(
          onRefresh: () async => _recargar(),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
            children: [
              if (acciones.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(32),
                  child: Text(
                    'Todavía no hay acciones.',
                    textAlign: TextAlign.center,
                  ),
                ),
              for (final a in acciones)
                ListTile(
                  leading: Icon(_iconos[a.accion] ?? Icons.history),
                  title: Text(
                    '@${a.admin} · ${_nombres[a.accion] ?? a.accion}',
                  ),
                  subtitle: Text(
                    [
                      _fecha(a.fecha),
                      _detalle(a),
                    ].where((x) => x.isNotEmpty).join('\n'),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
