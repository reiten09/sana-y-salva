import 'package:material_ui/material_ui.dart';

import 'app/app.dart';
import 'funciones/contactos/repositorio_contactos.dart';
import 'funciones/perfil/repositorio_perfil.dart';
import 'src/rust/frb_generated.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Carga la librería nativa del núcleo Rust antes de mostrar la app.
  await RustLib.init();
  // Los datos guardados (cifrados) se cargan en paralelo con el primer
  // cuadro: leer la clave del Keychain/Keystore puede tardar cientos de ms y
  // no hace falta esperarla para mostrar el botón SOS. Las pantallas se
  // actualizan solas al terminar, y el SOS espera la carga antes de enviar.
  RepositorioContactos.instancia.cargar();
  RepositorioPerfil.instancia.cargar();
  runApp(const AppSegura());
}
