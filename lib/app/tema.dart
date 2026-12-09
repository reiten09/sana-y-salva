import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Rojo de emergencia usado por el botón de pánico. Se ve bien en ambos
/// modos, así que no cambia con el tema.
const Color colorEmergencia = Color(0xFFD62839);

const Color _semilla = Color(0xFF7B2CBF);

/// Tema visual de la app para el brillo indicado.
ThemeData crearTema([Brightness brillo = Brightness.light]) {
  return ThemeData(
    colorScheme: ColorScheme.fromSeed(seedColor: _semilla, brightness: brillo),
    useMaterial3: true,
  );
}

/// Preferencia de modo claro/oscuro, guardada en el teléfono.
///
/// Por defecto sigue la configuración del sistema.
class ControladorTema extends ChangeNotifier {
  ControladorTema._();
  static final instancia = ControladorTema._();

  static const _clave = 'tema.modo';

  ThemeMode _modo = ThemeMode.system;
  ThemeMode get modo => _modo;

  Future<void> cargar() async {
    final prefs = await SharedPreferences.getInstance();
    final guardado = prefs.getString(_clave);
    _modo = ThemeMode.values.firstWhere(
      (m) => m.name == guardado,
      orElse: () => ThemeMode.system,
    );
    notifyListeners();
  }

  Future<void> cambiar(ThemeMode modo) async {
    _modo = modo;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_clave, modo.name);
  }
}

/// Botón que abre un menú para elegir Sistema / Claro / Oscuro.
class BotonTema extends StatelessWidget {
  const BotonTema({super.key});

  static const _opciones = {
    ThemeMode.system: ('Según el sistema', Icons.brightness_auto),
    ThemeMode.light: ('Claro', Icons.light_mode),
    ThemeMode.dark: ('Oscuro', Icons.dark_mode),
  };

  @override
  Widget build(BuildContext context) {
    final control = ControladorTema.instancia;
    return ListenableBuilder(
      listenable: control,
      builder: (context, _) => PopupMenuButton<ThemeMode>(
        tooltip: 'Apariencia',
        icon: Icon(_opciones[control.modo]!.$2),
        initialValue: control.modo,
        onSelected: control.cambiar,
        itemBuilder: (context) => [
          for (final MapEntry(key: modo, value: (texto, icono))
              in _opciones.entries)
            PopupMenuItem(
              value: modo,
              child: ListTile(
                leading: Icon(icono),
                title: Text(texto),
                contentPadding: EdgeInsets.zero,
              ),
            ),
        ],
      ),
    );
  }
}
