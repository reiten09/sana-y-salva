import 'package:material_ui/material_ui.dart';

import '../../app/componentes.dart';
import '../../servicios/servicio_agenda.dart';
import '../../servicios/servicios.dart';
import 'repositorio_contactos.dart';

/// Importar contactos de confianza desde la agenda del teléfono.
///
/// Muestra toda la agenda (con búsqueda) para elegir. Al confirmar, solo se
/// guardan los seleccionados (cifrados, como siempre); la lista completa
/// existe solo mientras esta pantalla está abierta y se descarta al salir.
class PantallaImportarContactos extends StatefulWidget {
  const PantallaImportarContactos({super.key});

  @override
  State<PantallaImportarContactos> createState() =>
      _PantallaImportarContactosState();
}

class _PantallaImportarContactosState extends State<PantallaImportarContactos> {
  List<EntradaAgenda>? _agenda;
  String? _error;
  String _busqueda = '';
  final Set<String> _seleccion = {}; // clave: nombre|telefono
  late final Set<String> _yaGuardados =
      RepositorioContactos.instancia.telefonosGuardados;
  bool _guardando = false;

  static String _clave(EntradaAgenda e) => '${e.nombre}|${e.telefono}';

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void dispose() {
    // La agenda completa no se guarda en ningún lado.
    _agenda = null;
    _seleccion.clear();
    super.dispose();
  }

  Future<void> _cargar() async {
    try {
      final agenda = await Servicios.agenda.leer();
      if (mounted) setState(() => _agenda = agenda);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'No se pudo leer la agenda del teléfono.');
      }
    }
  }

  List<EntradaAgenda> get _filtrada {
    final agenda = _agenda ?? const [];
    final q = _busqueda.trim().toLowerCase();
    if (q.isEmpty) return agenda;
    final digitos = q.replaceAll(RegExp(r'\D'), '');
    return agenda
        .where(
          (e) =>
              e.nombre.toLowerCase().contains(q) ||
              (digitos.isNotEmpty && e.telefono.contains(digitos)),
        )
        .toList();
  }

  Future<void> _guardar() async {
    final agenda = _agenda ?? const [];
    final elegidas = [
      for (final e in agenda)
        if (_seleccion.contains(_clave(e)))
          (nombre: e.nombre, telefono: e.telefono),
    ];
    setState(() => _guardando = true);
    final n = await RepositorioContactos.instancia.agregarVarios(elegidas);
    if (!mounted) return;
    Navigator.pop(context, n);
  }

  @override
  Widget build(BuildContext context) {
    final n = _seleccion.length;
    return Scaffold(
      appBar: AppBar(title: const Text('Elige tus contactos de confianza')),
      body: switch ((_agenda, _error)) {
        (_, final String error) => EstadoVacio(
          icono: Icons.error_outline,
          titulo: 'Algo salió mal',
          texto: error,
        ),
        (null, _) => const Center(child: CircularProgressIndicator()),
        (final List<EntradaAgenda> agenda, _) when agenda.isEmpty =>
          const EstadoVacio(
            icono: Icons.contacts_outlined,
            titulo: 'Tu agenda está vacía',
            texto: 'No encontramos contactos con un número de teléfono.',
          ),
        _ => Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: TextField(
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Buscar por nombre o número',
                ),
                onChanged: (v) => setState(() => _busqueda = v),
              ),
            ),
            Expanded(
              child: ListView.builder(
                itemCount: _filtrada.length,
                itemBuilder: (context, i) {
                  final e = _filtrada[i];
                  final guardado = _yaGuardados.contains(e.telefono);
                  final clave = _clave(e);
                  return CheckboxListTile(
                    value: guardado || _seleccion.contains(clave),
                    onChanged: guardado
                        ? null
                        : (v) => setState(() {
                            v == true
                                ? _seleccion.add(clave)
                                : _seleccion.remove(clave);
                          }),
                    secondary: AvatarIniciales(nombre: e.nombre),
                    title: Text(e.nombre),
                    subtitle: Text(
                      guardado
                          ? '${e.telefono} · ya es de confianza'
                          : [
                              e.telefono,
                              if (e.etiqueta.isNotEmpty) e.etiqueta,
                            ].join(' · '),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      },
      bottomNavigationBar: _agenda == null || _agenda!.isEmpty
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: FilledButton(
                  onPressed: n == 0 || _guardando ? null : _guardar,
                  child: Text(
                    n == 0
                        ? 'Selecciona al menos un contacto'
                        : 'Guardar $n contacto${n == 1 ? '' : 's'}',
                  ),
                ),
              ),
            ),
    );
  }
}
