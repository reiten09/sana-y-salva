// FCM está pasando de "tokens de registro" a ids de instalación (FID) con
// register()/onRegistered. Los dos sistemas conviven sin fecha de retiro, y
// la función del servidor (supabase/functions/enviar-push) envía por token,
// que es lo probado. Cuando se migre, cambian este archivo y esa función.
// ignore_for_file: deprecated_member_use

import 'dart:async';
import 'dart:io' show Platform;

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:material_ui/material_ui.dart';

import '../funciones/cuenta/repositorio_cuenta.dart';
import '../funciones/mensajes/repositorio_mensajes.dart';
import 'servicios.dart';
import 'servidor_cuentas.dart';

/// Qué abrir al tocar una notificación.
sealed class DestinoPush {
  const DestinoPush();
}

/// Un chat (mensaje nuevo o alerta SOS). `conversacion` puede faltar.
class DestinoChat extends DestinoPush {
  const DestinoChat(this.conversacion, {this.sos = false});
  final String? conversacion;
  final bool sos;
}

/// La lista de solicitudes de contacto.
class DestinoSolicitudes extends DestinoPush {
  const DestinoSolicitudes();
}

/// Notificaciones push (Firebase Cloud Messaging; en iPhone, por APNs).
///
/// - El servidor manda la notificación cuando llega un mensaje, una
///   solicitud de contacto o una alerta SOS (ver
///   `supabase/functions/enviar-push`). El texto nunca trae contenido ni
///   nombres: los mensajes están cifrados y la app tiene bloqueo propio.
/// - Este servicio registra el token del teléfono para la cuenta, lo borra
///   al cerrar sesión y avisa a la interfaz qué abrir al tocar una.
/// - Sin `google-services.json` (o `GoogleService-Info.plist` en iPhone) la
///   app funciona igual, solo que sin push.
class ServicioPush {
  ServicioPush._();
  static final instancia = ServicioPush._();

  /// Último destino tocado, hasta que la interfaz lo atienda.
  final destino = ValueNotifier<DestinoPush?>(null);

  bool _activo = false;
  bool get activo => _activo;
  String? _registrado; // "cuenta/token" ya enviado al servidor

  Future<void> iniciar() async {
    if (_activo || !(Platform.isAndroid || Platform.isIOS)) return;
    try {
      await Firebase.initializeApp();
    } catch (e) {
      debugPrint('Push desactivado: falta la configuración de Firebase ($e)');
      return;
    }
    _activo = true;
    final fcm = FirebaseMessaging.instance;
    // Con la app abierta, la mensajería ya recibe todo en tiempo real: la
    // notificación no se muestra y solo se pide ponerse al día.
    FirebaseMessaging.onMessage.listen((m) {
      final repo = RepositorioMensajes.instancia;
      if (repo.lista) repo.recargar().ignore();
    });
    FirebaseMessaging.onMessageOpenedApp.listen(_tocada);
    // En Android el motor de Flutter arranca con el proceso, antes que la
    // ventana: la notificación que abrió la app se revisa cuando la
    // ventana ya existe (al volver al frente).
    AppLifecycleListener(onResume: () => revisarNotificacionInicial().ignore());
    fcm.onTokenRefresh.listen((t) => _registrar(token: t).ignore());
    RepositorioCuenta.instancia.addListener(_cuentaCambio);
    _cuentaCambio();
  }

  final _atendidas = <String>{};

  /// La notificación que abrió la app, si la hay. La interfaz lo llama al
  /// mostrarse.
  Future<void> revisarNotificacionInicial() async {
    if (!_activo) return;
    try {
      final m = await FirebaseMessaging.instance.getInitialMessage();
      if (m != null) _tocada(m);
    } catch (_) {}
  }

  void _tocada(RemoteMessage m) {
    final id = m.messageId;
    if (id != null && !_atendidas.add(id)) return;
    final tipo = m.data['tipo'];
    destino.value = tipo == 'solicitud'
        ? const DestinoSolicitudes()
        : DestinoChat(m.data['conversacion'] as String?, sos: tipo == 'sos');
  }

  void _cuentaCambio() {
    if (RepositorioCuenta.instancia.sesionIniciada) _registrar().ignore();
  }

  /// En iPhone pide permiso (Android 13+ lo pide la pantalla de permisos).
  Future<void> pedirPermiso() async {
    if (!_activo) return;
    try {
      await FirebaseMessaging.instance.requestPermission();
    } catch (_) {}
  }

  Future<void> _registrar({String? token}) async {
    if (!_activo) return;
    final servidor = Servicios.cuentas;
    if (servidor is! ServidorSupabase) return;
    try {
      if (!await RepositorioCuenta.instancia.esperarSesionServidor()) return;
      final cliente = servidor.cliente;
      final yo = cliente.auth.currentUser?.id;
      if (yo == null) return;
      if (Platform.isIOS) {
        await pedirPermiso();
        // En iPhone el token de FCM necesita antes el de APNs.
        if (await FirebaseMessaging.instance.getAPNSToken() == null) return;
      }
      token ??= await FirebaseMessaging.instance.getToken();
      if (token == null || _registrado == '$yo/$token') return;
      await cliente.rpc(
        'registrar_dispositivo',
        params: {
          'p_token': token,
          'p_plataforma': Platform.isIOS ? 'ios' : 'android',
        },
      );
      _registrado = '$yo/$token';
    } catch (e) {
      // Sin conexión o sin la migración: se reintenta en el próximo inicio.
      debugPrint('No se pudo registrar el dispositivo: $e');
    }
  }

  /// Al cerrar sesión: este teléfono deja de recibir avisos de la cuenta.
  /// Se llama ANTES de cerrar la sesión del servidor.
  Future<void> olvidarDispositivo() async {
    if (!_activo) return;
    _registrado = null;
    try {
      final servidor = Servicios.cuentas;
      final token = await FirebaseMessaging.instance.getToken().timeout(
        const Duration(seconds: 5),
      );
      if (servidor is ServidorSupabase && token != null) {
        await servidor.cliente
            .rpc('quitar_dispositivo', params: {'p_token': token})
            .timeout(const Duration(seconds: 5));
      }
    } catch (_) {}
    // Aunque no haya conexión, el token viejo deja de existir: FCM le dirá
    // al servidor que ya no sirve y este lo borrará.
    try {
      await FirebaseMessaging.instance.deleteToken().timeout(
        const Duration(seconds: 5),
      );
    } catch (_) {}
  }
}
