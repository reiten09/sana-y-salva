import 'package:material_ui/material_ui.dart';

import 'app/app.dart';
import 'app/tema.dart';
import 'funciones/contactos/repositorio_contactos.dart';
import 'funciones/perfil/repositorio_perfil.dart';
import 'src/rust/frb_generated.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Carga la librería nativa del núcleo Rust antes de mostrar la app.
  await RustLib.init();
  // Datos guardados (cifrados) en el teléfono.
  await Future.wait([
    ControladorTema.instancia.cargar(),
    RepositorioContactos.instancia.cargar(),
    RepositorioPerfil.instancia.cargar(),
  ]);
  runApp(const AppSegura());
}
