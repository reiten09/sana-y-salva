import 'package:material_ui/material_ui.dart';

/// Tema visual de la app. Colores provisionales.
ThemeData crearTema() {
  return ThemeData(
    colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF7B2CBF)),
    useMaterial3: true,
  );
}

/// Rojo de emergencia usado por el botón de pánico.
const Color colorEmergencia = Color(0xFFD62839);
