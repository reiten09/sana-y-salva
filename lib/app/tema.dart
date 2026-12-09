import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Rojo de emergencia del botón SOS. Es un carmesí profundo, distinto del
/// rosa de la marca, para que el SOS no se confunda con nada más. Con texto
/// blanco tiene un contraste de 6,9:1 (WCAG AA y AAA para texto grande).
const Color colorEmergencia = Color(0xFFC8102E);

/// Versión más oscura del rojo, para el degradado y el borde del SOS.
const Color colorEmergenciaProfundo = Color(0xFF8E0A20);

/// Familias tipográficas incluidas en la app (ver pubspec.yaml).
///
/// Fraunces, una serif suave, para títulos y saludos; Manrope, una sans
/// geométrica muy legible, para el texto, los botones y las etiquetas.
const String fuenteTitulos = 'Fraunces';
const String fuenteTexto = 'Manrope';

// Rosa pastel del ícono y rosa de la curita: la base de la paleta.
const Color _rosaPastel = Color(0xFFF9D6E0);

const ColorScheme _esquemaClaro = ColorScheme(
  brightness: Brightness.light,
  primary: Color(0xFFA8325B),
  onPrimary: Color(0xFFFFFFFF),
  primaryContainer: _rosaPastel,
  onPrimaryContainer: Color(0xFF4A0F27),
  secondary: Color(0xFF75525F),
  onSecondary: Color(0xFFFFFFFF),
  secondaryContainer: Color(0xFFF6E1E8),
  onSecondaryContainer: Color(0xFF2E1520),
  tertiary: Color(0xFF3B6A58),
  onTertiary: Color(0xFFFFFFFF),
  tertiaryContainer: Color(0xFFD3ECE0),
  onTertiaryContainer: Color(0xFF0F3325),
  error: Color(0xFFB3261E),
  onError: Color(0xFFFFFFFF),
  errorContainer: Color(0xFFFFDAD6),
  onErrorContainer: Color(0xFF410002),
  surface: Color(0xFFFFF9FA),
  onSurface: Color(0xFF2B1B21),
  onSurfaceVariant: Color(0xFF6E5660),
  surfaceContainerLowest: Color(0xFFFFFFFF),
  surfaceContainerLow: Color(0xFFFDF1F4),
  surfaceContainer: Color(0xFFF9EAEF),
  surfaceContainerHigh: Color(0xFFF4E2E8),
  surfaceContainerHighest: Color(0xFFEEDAE1),
  outline: Color(0xFFA48A95),
  outlineVariant: Color(0xFFEBD3DC),
  inverseSurface: Color(0xFF3B2B31),
  onInverseSurface: Color(0xFFFDEEF2),
  inversePrimary: Color(0xFFF4A6BF),
  shadow: Color(0xFF000000),
  scrim: Color(0xFF000000),
  surfaceTint: Color(0xFFA8325B),
);

const ColorScheme _esquemaOscuro = ColorScheme(
  brightness: Brightness.dark,
  primary: Color(0xFFF4A6BF),
  onPrimary: Color(0xFF5A1533),
  primaryContainer: Color(0xFF7C2647),
  onPrimaryContainer: Color(0xFFFFD9E3),
  secondary: Color(0xFFE2BDCB),
  onSecondary: Color(0xFF432832),
  secondaryContainer: Color(0xFF5B3E49),
  onSecondaryContainer: Color(0xFFFFD9E3),
  tertiary: Color(0xFFA3D2BD),
  onTertiary: Color(0xFF0B3828),
  tertiaryContainer: Color(0xFF24503F),
  onTertiaryContainer: Color(0xFFBFEFD9),
  error: Color(0xFFFFB4AB),
  onError: Color(0xFF690005),
  errorContainer: Color(0xFF93000A),
  onErrorContainer: Color(0xFFFFDAD6),
  surface: Color(0xFF1A1115),
  onSurface: Color(0xFFF3E1E7),
  onSurfaceVariant: Color(0xFFD5BFC8),
  surfaceContainerLowest: Color(0xFF140C10),
  surfaceContainerLow: Color(0xFF22181D),
  surfaceContainer: Color(0xFF271C21),
  surfaceContainerHigh: Color(0xFF32262B),
  surfaceContainerHighest: Color(0xFF3D3036),
  outline: Color(0xFF9E8891),
  outlineVariant: Color(0xFF4F3F46),
  inverseSurface: Color(0xFFF3E1E7),
  onInverseSurface: Color(0xFF3B2B31),
  inversePrimary: Color(0xFFA8325B),
  shadow: Color(0xFF000000),
  scrim: Color(0xFF000000),
  surfaceTint: Color(0xFFF4A6BF),
);

/// Escala tipográfica: Fraunces para display, headline y titleLarge;
/// Manrope para todo lo demás.
TextTheme _escalaTipografica(Color texto, Color textoSuave) {
  TextStyle titulo(double tam, double alto, {double espaciado = -0.4}) =>
      TextStyle(
        fontFamily: fuenteTitulos,
        fontSize: tam,
        height: alto,
        fontWeight: FontWeight.w600,
        letterSpacing: espaciado,
        color: texto,
      );
  TextStyle sans(
    double tam,
    double alto,
    FontWeight peso, {
    double espaciado = 0,
    Color? color,
  }) => TextStyle(
    fontFamily: fuenteTexto,
    fontSize: tam,
    height: alto,
    fontWeight: peso,
    letterSpacing: espaciado,
    color: color ?? texto,
  );
  return TextTheme(
    displayLarge: titulo(52, 1.08, espaciado: -1.2),
    displayMedium: titulo(42, 1.1, espaciado: -1),
    displaySmall: titulo(34, 1.15, espaciado: -0.8),
    headlineLarge: titulo(30, 1.2, espaciado: -0.6),
    headlineMedium: titulo(26, 1.22, espaciado: -0.5),
    headlineSmall: titulo(22, 1.27, espaciado: -0.3),
    titleLarge: titulo(22, 1.27, espaciado: -0.2),
    titleMedium: sans(16, 1.4, FontWeight.w700, espaciado: 0.1),
    titleSmall: sans(14, 1.4, FontWeight.w700, espaciado: 0.1),
    bodyLarge: sans(16, 1.5, FontWeight.w400),
    bodyMedium: sans(14.5, 1.5, FontWeight.w400),
    bodySmall: sans(12.5, 1.45, FontWeight.w500, color: textoSuave),
    labelLarge: sans(15, 1.3, FontWeight.w700, espaciado: 0.2),
    labelMedium: sans(12.5, 1.3, FontWeight.w600, espaciado: 0.3),
    labelSmall: sans(11.5, 1.3, FontWeight.w600, espaciado: 0.4),
  );
}

/// Tema visual de la app para el brillo indicado.
ThemeData crearTema([Brightness brillo = Brightness.light]) {
  final c = brillo == Brightness.light ? _esquemaClaro : _esquemaOscuro;
  final texto = _escalaTipografica(c.onSurface, c.onSurfaceVariant);

  const pildora = StadiumBorder();
  const tamBoton = Size(64, 54);
  const rellenoBoton = EdgeInsets.symmetric(horizontal: 26, vertical: 14);
  final etiquetaBoton = texto.labelLarge!;
  final radioCampo = BorderRadius.circular(18);

  OutlineInputBorder borde(Color color, [double ancho = 1]) =>
      OutlineInputBorder(
        borderRadius: radioCampo,
        borderSide: BorderSide(color: color, width: ancho),
      );

  return ThemeData(
    useMaterial3: true,
    colorScheme: c,
    fontFamily: fuenteTexto,
    textTheme: texto,
    scaffoldBackgroundColor: c.surface,
    visualDensity: VisualDensity.standard,
    splashFactory: InkSparkle.splashFactory,

    appBarTheme: AppBarTheme(
      backgroundColor: c.surface,
      foregroundColor: c.onSurface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleSpacing: 20,
      toolbarHeight: 68,
      titleTextStyle: texto.headlineSmall!.copyWith(fontSize: 24),
      iconTheme: IconThemeData(color: c.onSurfaceVariant),
      actionsIconTheme: IconThemeData(color: c.onSurfaceVariant),
    ),

    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: tamBoton,
        padding: rellenoBoton,
        shape: pildora,
        textStyle: etiquetaBoton,
        elevation: 0,
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        minimumSize: tamBoton,
        padding: rellenoBoton,
        shape: pildora,
        textStyle: etiquetaBoton,
        backgroundColor: c.surfaceContainerLowest,
        foregroundColor: c.primary,
        elevation: 1,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: tamBoton,
        padding: rellenoBoton,
        shape: pildora,
        textStyle: etiquetaBoton,
        foregroundColor: c.primary,
        side: BorderSide(color: c.primary.withValues(alpha: 0.55), width: 1.5),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        shape: pildora,
        textStyle: etiquetaBoton,
        foregroundColor: c.primary,
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: c.primary,
      foregroundColor: c.onPrimary,
      elevation: 2,
      focusElevation: 3,
      hoverElevation: 3,
      highlightElevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      extendedTextStyle: etiquetaBoton,
      extendedPadding: const EdgeInsets.symmetric(horizontal: 24),
      extendedSizeConstraints: const BoxConstraints.tightFor(height: 58),
    ),

    cardTheme: CardThemeData(
      color: c.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: c.outlineVariant),
      ),
    ),
    listTileTheme: ListTileThemeData(
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 2),
      minVerticalPadding: 10,
      iconColor: c.onSurfaceVariant,
      titleTextStyle: texto.bodyLarge!.copyWith(fontWeight: FontWeight.w600),
      subtitleTextStyle: texto.bodyMedium!.copyWith(color: c.onSurfaceVariant),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    ),
    dividerTheme: DividerThemeData(color: c.outlineVariant, thickness: 1),

    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: c.surfaceContainer,
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
      border: borde(c.outlineVariant),
      enabledBorder: borde(Colors.transparent),
      focusedBorder: borde(c.primary, 2),
      errorBorder: borde(c.error, 1.5),
      focusedErrorBorder: borde(c.error, 2),
      labelStyle: texto.bodyLarge!.copyWith(color: c.onSurfaceVariant),
      floatingLabelStyle: texto.labelLarge!.copyWith(color: c.primary),
      helperStyle: texto.bodySmall,
      errorStyle: texto.bodySmall!.copyWith(color: c.error),
      hintStyle: texto.bodyLarge!.copyWith(color: c.onSurfaceVariant),
    ),

    navigationBarTheme: NavigationBarThemeData(
      height: 76,
      elevation: 0,
      backgroundColor: c.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      indicatorColor: c.primaryContainer,
      indicatorShape: const StadiumBorder(),
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (estados) => texto.labelMedium!.copyWith(
          color: estados.contains(WidgetState.selected)
              ? c.onSurface
              : c.onSurfaceVariant,
          fontWeight: estados.contains(WidgetState.selected)
              ? FontWeight.w800
              : FontWeight.w600,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (estados) => IconThemeData(
          size: 24,
          color: estados.contains(WidgetState.selected)
              ? c.onPrimaryContainer
              : c.onSurfaceVariant,
        ),
      ),
    ),

    dialogTheme: DialogThemeData(
      backgroundColor: c.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
      titleTextStyle: texto.headlineSmall,
      contentTextStyle: texto.bodyLarge!.copyWith(color: c.onSurfaceVariant),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: c.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: c.surfaceContainerHigh,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      textStyle: texto.bodyLarge,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: c.inverseSurface,
      contentTextStyle: texto.bodyMedium!.copyWith(color: c.onInverseSurface),
      actionTextColor: c.inversePrimary,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    checkboxTheme: CheckboxThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
    ),
    chipTheme: ChipThemeData(
      shape: const StadiumBorder(),
      labelStyle: texto.labelMedium,
      side: BorderSide(color: c.outlineVariant),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: c.primary,
      linearTrackColor: c.primaryContainer,
    ),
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
