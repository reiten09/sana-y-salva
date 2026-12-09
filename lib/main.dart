import 'package:material_ui/material_ui.dart';

import 'app/app.dart';
import 'app/tema.dart';
import 'funciones/contactos/repositorio_contactos.dart';
import 'funciones/patrones/controlador_patrones.dart';
import 'funciones/perfil/repositorio_perfil.dart';
import 'servicios/servicio_push.dart';
import 'src/rust/frb_generated.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Carga la librería nativa del núcleo Rust antes de mostrar la app.
  await RustLib.init();
  // El tema se lee de SharedPreferences (unos pocos ms) y se espera para que
  // la app no aparezca un instante con el modo equivocado.
  await ControladorTema.instancia.cargar();
  // Los datos cifrados se cargan en paralelo con el primer cuadro: leer la
  // clave del Keychain/Keystore puede tardar cientos de ms y no hace falta
  // esperarla para mostrar el botón SOS. Las pantallas se actualizan solas al
  // terminar, y el SOS espera la carga antes de enviar.
  RepositorioContactos.instancia.cargar();
  RepositorioPerfil.instancia.cargar();
  // Atajos con botones y enlaces sanaysalva://. Se registra antes de
  // runApp para atender primero los enlaces (iOS).
  ControladorPatrones.instancia.iniciar();
  // Notificaciones push (sin Firebase configurado, la app sigue igual).
  ServicioPush.instancia.iniciar();
  runApp(const AppSegura());
}
