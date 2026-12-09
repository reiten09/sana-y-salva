package cl.sanaysalva.app

import android.app.Application
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.ContentResolver
import android.content.Context
import android.media.AudioAttributes
import android.net.Uri
import android.os.Build
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.embedding.engine.dart.DartExecutor

/**
 * Crea el motor de Flutter junto con el proceso (no con la pantalla), para
 * que los atajos con botones sigan funcionando aunque se cierre la ventana
 * de la app: mientras el servicio de botones o el del trayecto mantengan
 * vivo el proceso, el código Dart puede enviar el SOS.
 */
class AplicacionSana : Application() {
    override fun onCreate() {
        super.onCreate()
        crearCanalesPush()
        val motor = FlutterEngine(this)
        PuenteBotones.conectar(this, motor.dartExecutor.binaryMessenger)
        PuenteSeguridad.conectar(this, motor.dartExecutor.binaryMessenger)
        motor.dartExecutor.executeDartEntrypoint(
            DartExecutor.DartEntrypoint.createDefault()
        )
        FlutterEngineCache.getInstance().put(MOTOR, motor)
    }

    /**
     * Canales de las notificaciones push. Tienen que existir antes de que
     * llegue la primera (FCM las muestra solo, sin pasar por Dart). Crear un
     * canal que ya existe no cambia lo que la usuaria haya ajustado.
     */
    private fun crearCanalesPush() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val gestor = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        gestor.createNotificationChannel(
            NotificationChannel(
                "mensajes", "Mensajes y solicitudes", NotificationManager.IMPORTANCE_HIGH,
            ).apply {
                description = "Mensajes nuevos y solicitudes de contacto. " +
                    "No muestran lo que dicen ni quién los envía."
                lockscreenVisibility = android.app.Notification.VISIBILITY_PRIVATE
            }
        )
        val sonido = Uri.Builder()
            .scheme(ContentResolver.SCHEME_ANDROID_RESOURCE)
            .authority(packageName)
            .appendPath("raw")
            .appendPath(resources.getResourceEntryName(R.raw.sos))
            .build()
        gestor.createNotificationChannel(
            NotificationChannel(
                "sos", "Alertas SOS de tus contactos", NotificationManager.IMPORTANCE_HIGH,
            ).apply {
                description = "Cuando alguien de tus contactos activa el SOS. " +
                    "Suena aunque el teléfono esté en No molestar, si lo permites."
                setSound(
                    sonido,
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_ALARM)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                        .build(),
                )
                enableVibration(true)
                vibrationPattern = longArrayOf(0, 600, 300, 600, 300, 600)
                enableLights(true)
                lightColor = 0xFFC8102E.toInt()
                // Solo tiene efecto si la usuaria le da a la app acceso a
                // No molestar; si no, Android lo ignora.
                setBypassDnd(true)
                lockscreenVisibility = android.app.Notification.VISIBILITY_PRIVATE
            }
        )
    }

    companion object {
        const val MOTOR = "principal"
    }
}
