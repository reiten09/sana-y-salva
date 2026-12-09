package cl.sanaysalva.app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.os.VibrationAttributes
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

/**
 * Comunicación entre Android y el código Dart de los atajos con botones.
 *
 * Eventos hacia Dart (canal "sanaysalva/botones/eventos"):
 *  - {evento: "tecla", tecla: "subir"|"bajar", ms}
 *  - {evento: "cancelar"} (botón Cancelar de la notificación)
 *  - {evento: "enlace", ruta} (sanaysalva://app/sos, sanaysalva://app/ruta)
 */
object PuenteBotones {
    private const val CANAL_AVISOS = "atajos_botones_avisos"
    private const val ID_AVISO = 4202

    private lateinit var app: Context
    private val principal = Handler(Looper.getMainLooper())
    private var sumidero: EventChannel.EventSink? = null
    private val enEspera = ArrayDeque<Map<String, Any>>()
    private var despierto: PowerManager.WakeLock? = null

    /** La ventana de la app está a la vista (las teclas llegan a la actividad). */
    @Volatile
    var actividadVisible = false

    @Volatile
    var servicioActivo = false

    fun conectar(contexto: Context, mensajero: BinaryMessenger) {
        app = contexto.applicationContext
        EventChannel(mensajero, "sanaysalva/botones/eventos").setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                    sumidero = events
                    while (enEspera.isNotEmpty()) events.success(enEspera.removeFirst())
                }

                override fun onCancel(arguments: Any?) {
                    sumidero = null
                }
            }
        )
        MethodChannel(mensajero, "sanaysalva/botones").setMethodCallHandler { llamada, resultado ->
            when (llamada.method) {
                "iniciarServicio" -> resultado.success(ServicioBotones.iniciar(app))
                "detenerServicio" -> {
                    ServicioBotones.detener(app)
                    resultado.success(null)
                }
                "servicioActivo" -> resultado.success(servicioActivo)
                "vibrar" -> {
                    vibrar(llamada.arguments as? String ?: "prueba")
                    resultado.success(null)
                }
                "despertar" -> {
                    despertar((llamada.arguments as? Number)?.toLong() ?: 60_000L)
                    resultado.success(null)
                }
                "mostrarAviso" -> {
                    mostrarAviso(
                        llamada.argument<String>("titulo") ?: "",
                        llamada.argument<String>("texto") ?: "",
                        llamada.argument<Boolean>("cancelable") ?: false,
                    )
                    resultado.success(null)
                }
                "pantallaPrivada" -> {
                    MainActivity.pantallaPrivada(llamada.arguments as? Boolean ?: false)
                    resultado.success(null)
                }
                "quitarAviso" -> {
                    gestorNotificaciones().cancel(ID_AVISO)
                    resultado.success(null)
                }
                else -> resultado.notImplemented()
            }
        }
    }

    fun emitir(evento: Map<String, Any>) {
        principal.post {
            val s = sumidero
            if (s != null) {
                s.success(evento)
            } else {
                // Dart aún no empieza a escuchar (la app recién se abre).
                if (enEspera.size > 20) enEspera.removeFirst()
                enEspera.addLast(evento)
            }
        }
    }

    fun tecla(subir: Boolean) = emitir(
        mapOf(
            "evento" to "tecla",
            "tecla" to if (subir) "subir" else "bajar",
            "ms" to SystemClock.elapsedRealtime(),
        )
    )

    fun enlace(uri: Uri?) {
        if (uri == null || uri.scheme != "sanaysalva") return
        emitir(mapOf("evento" to "enlace", "ruta" to uri.toString()))
    }

    private fun despertar(ms: Long) {
        val pm = app.getSystemService(Context.POWER_SERVICE) as PowerManager
        val bloqueo = despierto ?: pm.newWakeLock(
            PowerManager.PARTIAL_WAKE_LOCK, "SanaYSalva:atajo"
        ).also {
            it.setReferenceCounted(false)
            despierto = it
        }
        bloqueo.acquire(ms.coerceIn(1_000L, 5 * 60_000L))
    }

    private fun vibrar(tipo: String) {
        val vibrador: Vibrator = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            (app.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as VibratorManager).defaultVibrator
        } else {
            @Suppress("DEPRECATION")
            app.getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
        }
        if (!vibrador.hasVibrator()) return
        val tiempos = when (tipo) {
            // Tres pulsos largos: "te escuché, voy a enviar".
            "detectado" -> longArrayOf(0, 350, 150, 350, 150, 350)
            "cancelado" -> longArrayOf(0, 80, 120, 80)
            "enviado" -> longArrayOf(0, 900)
            else -> longArrayOf(0, 60)
        }
        val efecto = VibrationEffect.createWaveform(tiempos, -1)
        // Uso "alarma": Android deja vibrar así aunque la pantalla esté apagada.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            vibrador.vibrate(efecto, VibrationAttributes.createForUsage(VibrationAttributes.USAGE_ALARM))
        } else {
            @Suppress("DEPRECATION")
            vibrador.vibrate(
                efecto,
                AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ALARM).build(),
            )
        }
    }

    private fun gestorNotificaciones() =
        app.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

    private fun mostrarAviso(titulo: String, texto: String, cancelable: Boolean) {
        val gestor = gestorNotificaciones()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            gestor.createNotificationChannel(
                NotificationChannel(
                    CANAL_AVISOS, "Atajos: cuenta atrás y resultado",
                    NotificationManager.IMPORTANCE_HIGH,
                ).apply { enableVibration(false) }
            )
        }
        val abrir = PendingIntent.getActivity(
            app, 0,
            Intent(app, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val constructor = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(app, CANAL_AVISOS)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(app).setPriority(Notification.PRIORITY_HIGH)
        }
        constructor
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(titulo)
            .setContentText(texto)
            .setStyle(Notification.BigTextStyle().bigText(texto))
            .setContentIntent(abrir)
            .setOnlyAlertOnce(true)
            .setAutoCancel(!cancelable)
            .setOngoing(cancelable)
            .setCategory(Notification.CATEGORY_ALARM)
        if (cancelable) {
            val cancelar = PendingIntent.getBroadcast(
                app, 1, Intent(app, ReceptorCancelar::class.java),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )
            constructor.addAction(
                Notification.Action.Builder(null, "Cancelar", cancelar).build()
            )
        }
        try {
            gestor.notify(ID_AVISO, constructor.build())
        } catch (_: SecurityException) {
            // Sin permiso de notificaciones: queda la vibración.
        }
    }
}
