import 'package:material_ui/material_ui.dart';

import 'app/app.dart';
import 'src/rust/frb_generated.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Carga la librería nativa del núcleo Rust antes de mostrar la app.
  await RustLib.init();
  runApp(const AppSegura());
}
