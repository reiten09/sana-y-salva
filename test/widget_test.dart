import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:app_segura/app/tema.dart';

// Las pruebas que llaman al núcleo Rust están en integration_test/,
// porque necesitan la librería nativa compilada.
void main() {
  test('el tema usa Material 3', () {
    expect(crearTema().useMaterial3, isTrue);
    expect(colorEmergencia, isA<Color>());
  });
}
