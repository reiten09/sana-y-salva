import 'package:material_ui/material_ui.dart';

import '../funciones/contactos/pantalla_contactos.dart';
import '../funciones/cuenta/pantallas_cuenta.dart';
import '../funciones/evidencia/pantalla_evidencia.dart';
import '../funciones/mensajes/pantallas_mensajes.dart';
import '../funciones/mensajes/repositorio_mensajes.dart';
import '../funciones/panico/pantalla_panico.dart';
import '../funciones/patrones/capa_cuenta_atras.dart';
import '../funciones/permisos/pantalla_permisos.dart';
import '../funciones/ruta/pantalla_ruta.dart';
import '../servicios/servicio_push.dart';
import '../funciones/seguridad/llamada_falsa.dart';
import '../funciones/seguridad/modo_discreto.dart';
import 'tema.dart';

class AppSegura extends StatelessWidget {
  const AppSegura({super.key});

  @override
  Widget build(BuildContext context) {
    final tema = ControladorTema.instancia;
    return ListenableBuilder(
      listenable: tema,
      builder: (context, _) => MaterialApp(
        title: 'Sana y Salva',
        theme: crearTema(Brightness.light),
        darkTheme: crearTema(Brightness.dark),
        themeMode: tema.modo,
        // Los enlaces sanaysalva://app/sos los atiende ControladorPatrones;
        // la app siempre parte en la pantalla principal.
        initialRoute: '/',
        home: const PuertaCuenta(child: Inicio()),
        // De abajo hacia arriba: la app, la calculadora del modo discreto,
        // la llamada falsa y la cuenta atrás del SOS (siempre visible).
        builder: (context, child) => CapaCuentaAtras(
          child: CapaLlamadaFalsa(child: CapaDiscreta(child: child!)),
        ),
      ),
    );
  }
}

/// Pantalla principal con navegación inferior entre las cinco funciones.
class Inicio extends StatefulWidget {
  const Inicio({super.key});

  @override
  State<Inicio> createState() => _InicioState();
}

class _InicioState extends State<Inicio> {
  @override
  void initState() {
    super.initState();
    // La primera vez, pide los permisos con calma (no en plena emergencia).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      PantallaPermisos.mostrarSiHaceFalta(context);
      // Si la app se abrió tocando una notificación (o se tocó con la app
      // bloqueada), se atiende ahora que ya pasó el desbloqueo.
      _abrirDestino();
      ServicioPush.instancia.revisarNotificacionInicial();
    });
    ServicioPush.instancia.destino.addListener(_abrirDestino);
  }

  @override
  void dispose() {
    ServicioPush.instancia.destino.removeListener(_abrirDestino);
    super.dispose();
  }

  /// Notificación tocada: va a Mensajes y, si es de un chat, lo abre.
  Future<void> _abrirDestino() async {
    final destino = ServicioPush.instancia.destino.value;
    if (destino == null || !mounted) return;
    ServicioPush.instancia.destino.value = null;
    _irA(2);
    if (destino is! DestinoChat || destino.conversacion == null) return;
    final repo = RepositorioMensajes.instancia;
    try {
      await repo.iniciar().timeout(const Duration(seconds: 15));
      if (repo.conversacion(destino.conversacion!) == null) {
        await repo.recargar();
      }
    } catch (_) {}
    if (!mounted || repo.conversacion(destino.conversacion!) == null) return;
    Navigator.of(context).popUntil((r) => r.isFirst);
    abrirChat(context, destino.conversacion!);
  }

  int _indice = 0;

  /// Cambia cada vez que se vuelve a la pestaña Pánico, para que esa
  /// pantalla parta de cero (sin el mensaje de la alerta anterior). Las
  /// demás pantallas se mantienen vivas.
  int _generacionPanico = 0;

  void _irA(int i) => setState(() {
    if (i == 0 && _indice != 0) _generacionPanico++;
    _indice = i;
  });

  static const _otrasPantallas = <Widget>[
    PantallaContactos(),
    PantallaMensajes(),
    PantallaRuta(),
    PantallaEvidencia(),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // IndexedStack mantiene vivas las pantallas al cambiar de pestaña: así
      // compartir la ruta no se corta y no se reconstruye todo cada vez.
      body: SafeArea(
        child: IndexedStack(
          index: _indice,
          children: [
            PantallaPanico(key: ValueKey(_generacionPanico)),
            ..._otrasPantallas,
          ],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _indice,
        onDestinationSelected: _irA,
        destinations: const [
          NavigationDestination(icon: Icon(Icons.sos), label: 'Pánico'),
          NavigationDestination(icon: Icon(Icons.people), label: 'Contactos'),
          NavigationDestination(icon: Icon(Icons.forum), label: 'Mensajes'),
          NavigationDestination(icon: Icon(Icons.route), label: 'Ruta'),
          NavigationDestination(icon: Icon(Icons.mic), label: 'Evidencia'),
        ],
      ),
    );
  }
}
