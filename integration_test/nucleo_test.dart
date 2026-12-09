import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'package:app_segura/app/app.dart';
import 'package:app_segura/src/rust/api/contactos.dart';
import 'package:app_segura/src/rust/api/inicio.dart';
import 'package:app_segura/src/rust/frb_generated.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async => await RustLib.init());

  test('el núcleo Rust responde', () {
    expect(versionNucleo(), isNotEmpty);
    expect(normalizarTelefono(entrada: '9 1234 5678'), '+56912345678');
  });

  testWidgets('la app muestra el botón SOS', (tester) async {
    await tester.pumpWidget(const AppSegura());
    expect(find.text('SOS'), findsOneWidget);
  });
}
