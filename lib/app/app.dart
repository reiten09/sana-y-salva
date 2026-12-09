import 'package:material_ui/material_ui.dart';

import '../funciones/contactos/pantalla_contactos.dart';
import '../funciones/evidencia/pantalla_evidencia.dart';
import '../funciones/panico/pantalla_panico.dart';
import '../funciones/ruta/pantalla_ruta.dart';
import 'tema.dart';

class AppSegura extends StatelessWidget {
  const AppSegura({super.key});

  @override
  Widget build(BuildContext context) {
    final tema = ControladorTema.instancia;
    return ListenableBuilder(
      listenable: tema,
      builder: (context, _) => MaterialApp(
        title: 'App Segura',
        theme: crearTema(Brightness.light),
        darkTheme: crearTema(Brightness.dark),
        themeMode: tema.modo,
        home: const Inicio(),
      ),
    );
  }
}

/// Pantalla principal con navegación inferior entre las cuatro funciones.
class Inicio extends StatefulWidget {
  const Inicio({super.key});

  @override
  State<Inicio> createState() => _InicioState();
}

class _InicioState extends State<Inicio> {
  int _indice = 0;

  static const _pantallas = <Widget>[
    PantallaPanico(),
    PantallaContactos(),
    PantallaRuta(),
    PantallaEvidencia(),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // IndexedStack mantiene vivas las pantallas al cambiar de pestaña: así
      // compartir la ruta no se corta y no se reconstruye todo cada vez.
      body: SafeArea(
        child: IndexedStack(index: _indice, children: _pantallas),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _indice,
        onDestinationSelected: (i) => setState(() => _indice = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.sos), label: 'Pánico'),
          NavigationDestination(icon: Icon(Icons.people), label: 'Contactos'),
          NavigationDestination(icon: Icon(Icons.route), label: 'Ruta'),
          NavigationDestination(icon: Icon(Icons.mic), label: 'Evidencia'),
        ],
      ),
    );
  }
}
