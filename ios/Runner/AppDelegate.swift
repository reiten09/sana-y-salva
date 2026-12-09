import AudioToolbox
import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registro = engineBridge.pluginRegistry.registrar(forPlugin: "SeguridadExtra") {
      SeguridadExtra.registrar(registro.messenger())
    }
  }
}

/// Canal "sanaysalva/seguridad" en iOS: avisos de "Avísame si no llego",
/// vibración de la llamada falsa e ícono alternativo del modo discreto.
///
/// iOS no deja que una app cerrada ejecute código a una hora dada, así que
/// aquí el temporizador se apoya en notificaciones locales: el SOS se envía
/// solo si la app está abierta o en segundo plano reciente; si no, la
/// notificación pide abrirla.
enum SeguridadExtra {
  private static var vibracion: Timer?
  private static let idRecordatorio = "llegada.recordatorio"
  private static let idVencido = "llegada.vencido"

  static func registrar(_ mensajero: FlutterBinaryMessenger) {
    let canal = FlutterMethodChannel(name: "sanaysalva/seguridad", binaryMessenger: mensajero)
    canal.setMethodCallHandler { llamada, resultado in
      let args = llamada.arguments as? [String: Any]
      switch llamada.method {
      case "programarLlegada":
        let fin = (args?["finMs"] as? NSNumber)?.doubleValue ?? 0
        let recordatorio = (args?["recordatorioMs"] as? NSNumber)?.doubleValue
        programarLlegada(recordatorioMs: recordatorio, finMs: fin)
        resultado(true)
      case "cancelarLlegada":
        UNUserNotificationCenter.current().removePendingNotificationRequests(
          withIdentifiers: [idRecordatorio, idVencido])
        UNUserNotificationCenter.current().removeDeliveredNotifications(
          withIdentifiers: [idRecordatorio, idVencido])
        resultado(nil)
      case "avisoLlegada":
        avisar(
          id: idRecordatorio, titulo: args?["titulo"] as? String ?? "",
          texto: args?["texto"] as? String ?? "", en: nil)
        resultado(nil)
      case "alarmasExactas":
        resultado(true)
      case "sonarLlamada":
        vibracion?.invalidate()
        AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
        vibracion = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { _ in
          AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
        }
        resultado(nil)
      case "pararLlamada":
        vibracion?.invalidate()
        vibracion = nil
        resultado(nil)
      case "cambiarIcono":
        let discreto = llamada.arguments as? Bool ?? false
        guard UIApplication.shared.supportsAlternateIcons else {
          resultado(nil)
          return
        }
        UIApplication.shared.setAlternateIconName(discreto ? "AppIconCalculadora" : nil) { _ in
          resultado(nil)
        }
      case "salirRapido":
        // iOS no permite cerrar la app: Dart ya puso la calculadora encima.
        resultado(nil)
      default:
        resultado(FlutterMethodNotImplemented)
      }
    }
  }

  private static func programarLlegada(recordatorioMs: Double?, finMs: Double) {
    let centro = UNUserNotificationCenter.current()
    centro.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    centro.removePendingNotificationRequests(withIdentifiers: [idRecordatorio, idVencido])
    let ahora = Date().timeIntervalSince1970 * 1000
    if let r = recordatorioMs, r > ahora {
      avisar(
        id: idRecordatorio, titulo: "¿Llegaste bien?",
        texto: "Abre la app y confirma tu llegada, o se avisará a tus contactos.",
        en: (r - ahora) / 1000)
    }
    if finMs > ahora {
      avisar(
        id: idVencido, titulo: "No confirmaste tu llegada",
        texto: "Abre la app para enviar el aviso a tus contactos de confianza.",
        en: (finMs - ahora) / 1000)
    }
  }

  private static func avisar(id: String, titulo: String, texto: String, en segundos: Double?) {
    let contenido = UNMutableNotificationContent()
    contenido.title = titulo
    contenido.body = texto
    contenido.sound = .default
    if #available(iOS 15.0, *) { contenido.interruptionLevel = .timeSensitive }
    let disparo = segundos.map {
      UNTimeIntervalNotificationTrigger(timeInterval: max($0, 1), repeats: false)
    }
    UNUserNotificationCenter.current().add(
      UNNotificationRequest(identifier: id, content: contenido, trigger: disparo))
  }
}
