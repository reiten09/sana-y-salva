package cl.sanaysalva.app

import android.app.Activity
import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.Ringtone
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.lang.ref.WeakReference

/**
 * Funciones de seguridad extra (canal "sanaysalva/seguridad"):
 *
 *  - "Avísame si no llego": alarmas del sistema para el recordatorio y el
 *    vencimiento. Funcionan aunque Android haya cerrado la app: la alarma
 *    vuelve a abrir el proceso, AplicacionSana crea el motor de Flutter y el
 *    código Dart envía el SOS.
 *  - Llamada falsa: timbre del teléfono, vibración y notificación de
 *    llamada entrante.
 *  - Modo discreto: cambia el ícono y el nombre del lanzador
 *    (activity-alias) y la salida rápida.
 *
 * Los eventos hacia Dart van por el mismo canal de eventos de los botones
 * (PuenteBotones.emitir):
 *  - {evento: "llegada", tipo: "recordatorio"|"vencido"|"confirmar"}
 *  - {evento: "llamada"} (se tocó la notificación de la llamada falsa)
 */
object PuenteSeguridad {
    const val ACCION_RECORDATORIO = "cl.sanaysalva.app.LLEGADA_RECORDATORIO"
    const val ACCION_VENCIDO = "cl.sanaysalva.app.LLEGADA_VENCIDO"
    const val ACCION_CONFIRMAR = "cl.sanaysalva.app.LLEGADA_CONFIRMAR"

    private const val CANAL_LLEGADA = "llegada"
    private const val CANAL_LLAMADA = "llamada_falsa"
    const val ID_AVISO_LLEGADA = 4301
    private const val ID_AVISO_LLAMADA = 4302

    private const val PREFS = "seguridad_extra"
    private const val CLAVE_DISCRETO = "discreto"

    private const val ALIAS_NORMAL = "cl.sanaysalva.app.LanzadorNormal"
    private const val ALIAS_CALCULADORA = "cl.sanaysalva.app.LanzadorCalculadora"

    private lateinit var app: Context
    private var timbre: Ringtone? = null
    var actividad = WeakReference<Activity>(null)

    fun conectar(contexto: Context, mensajero: BinaryMessenger) {
        app = contexto.applicationContext
        MethodChannel(mensajero, "sanaysalva/seguridad").setMethodCallHandler { llamada, r ->
            when (llamada.method) {
                "programarLlegada" -> {
                    programarLlegada(
                        app,
                        (llamada.argument<Number>("recordatorioMs"))?.toLong(),
                        llamada.argument<Number>("finMs")!!.toLong(),
                    )
                    r.success(exactasPermitidas(app))
                }
                "cancelarLlegada" -> {
                    cancelarLlegada(app)
                    r.success(null)
                }
                "avisoLlegada" -> {
                    avisoLlegada(
                        app,
                        llamada.argument<String>("titulo") ?: "",
                        llamada.argument<String>("texto") ?: "",
                    )
                    r.success(null)
                }
                "alarmasExactas" -> r.success(exactasPermitidas(app))
                "pedirAlarmasExactas" -> {
                    pedirAlarmasExactas()
                    r.success(null)
                }
                "sonarLlamada" -> {
                    sonarLlamada(llamada.argument<String>("nombre") ?: "")
                    r.success(null)
                }
                "pararLlamada" -> {
                    pararLlamada()
                    r.success(null)
                }
                "cambiarIcono" -> {
                    cambiarIcono(llamada.arguments as? Boolean ?: false)
                    r.success(null)
                }
                "salirRapido" -> {
                    actividad.get()?.let { a -> a.runOnUiThread { a.finishAndRemoveTask() } }
                    r.success(null)
                }
                else -> r.notImplemented()
            }
        }
    }

    // ------------------------------------------------ Avísame si no llego

    private fun alarmas(c: Context) = c.getSystemService(Context.ALARM_SERVICE) as AlarmManager

    private fun intentAlarma(c: Context, accion: String, codigo: Int) = PendingIntent.getBroadcast(
        c, codigo,
        Intent(c, ReceptorLlegada::class.java).setAction(accion),
        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
    )

    fun exactasPermitidas(c: Context): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.S || alarmas(c).canScheduleExactAlarms()

    private fun pedirAlarmasExactas() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return
        val intent = Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM)
            .setData(Uri.parse("package:${app.packageName}"))
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        try {
            app.startActivity(intent)
        } catch (_: Exception) {
        }
    }

    /** Alarma que despierta el teléfono incluso en reposo (Doze). */
    private fun programar(c: Context, cuandoMs: Long, pi: PendingIntent) {
        val am = alarmas(c)
        if (exactasPermitidas(c)) {
            am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, cuandoMs, pi)
        } else {
            // Sin permiso de alarmas exactas Android puede atrasarla unos
            // minutos. La app avisa de esto en la pantalla.
            am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, cuandoMs, pi)
        }
    }

    fun programarLlegada(c: Context, recordatorioMs: Long?, finMs: Long) {
        cancelarLlegada(c, quitarAviso = false)
        if (recordatorioMs != null && recordatorioMs > System.currentTimeMillis()) {
            programar(c, recordatorioMs, intentAlarma(c, ACCION_RECORDATORIO, 11))
        }
        programar(c, finMs, intentAlarma(c, ACCION_VENCIDO, 12))
    }

    fun cancelarLlegada(c: Context, quitarAviso: Boolean = true) {
        alarmas(c).cancel(intentAlarma(c, ACCION_RECORDATORIO, 11))
        alarmas(c).cancel(intentAlarma(c, ACCION_VENCIDO, 12))
        if (quitarAviso) gestor(c).cancel(ID_AVISO_LLEGADA)
    }

    private fun gestor(c: Context) =
        c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

    private fun abrirApp(c: Context, codigo: Int, uri: Uri? = null): PendingIntent =
        PendingIntent.getActivity(
            c, codigo,
            Intent(c, MainActivity::class.java)
                .setData(uri)
                .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_NEW_TASK),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )

    private fun constructor(c: Context, canal: String, nombreCanal: String, importancia: Int) =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            gestor(c).createNotificationChannel(
                NotificationChannel(canal, nombreCanal, importancia)
            )
            Notification.Builder(c, canal)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(c).setPriority(Notification.PRIORITY_HIGH)
        }

    /** Notificación del temporizador con el botón "Llegué bien". */
    fun avisoLlegada(c: Context, titulo: String, texto: String) {
        val confirmar = PendingIntent.getBroadcast(
            c, 13,
            Intent(c, ReceptorLlegada::class.java).setAction(ACCION_CONFIRMAR),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val aviso = constructor(
            c, CANAL_LLEGADA, "Avísame si no llego", NotificationManager.IMPORTANCE_HIGH,
        )
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(titulo)
            .setContentText(texto)
            .setStyle(Notification.BigTextStyle().bigText(texto))
            .setContentIntent(abrirApp(c, 14))
            .setCategory(Notification.CATEGORY_REMINDER)
            .setOnlyAlertOnce(false)
            .setAutoCancel(false)
            .addAction(Notification.Action.Builder(null, "Llegué bien", confirmar).build())
            .build()
        try {
            gestor(c).notify(ID_AVISO_LLEGADA, aviso)
        } catch (_: SecurityException) {
        }
    }

    // ------------------------------------------------------ Llamada falsa

    private fun vibrador(): Vibrator = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
        (app.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as VibratorManager).defaultVibrator
    } else {
        @Suppress("DEPRECATION")
        app.getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
    }

    private fun sonarLlamada(nombre: String) {
        pararLlamada()
        try {
            val uri = RingtoneManager.getActualDefaultRingtoneUri(app, RingtoneManager.TYPE_RINGTONE)
                ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
            timbre = RingtoneManager.getRingtone(app, uri)?.apply {
                audioAttributes = AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build()
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) isLooping = true
                play()
            }
        } catch (_: Exception) {
        }
        val v = vibrador()
        if (v.hasVibrator()) {
            v.vibrate(VibrationEffect.createWaveform(longArrayOf(0, 1000, 1000), 0))
        }
        // Si la app no está a la vista, una notificación de llamada entrante
        // la abre en la pantalla de la llamada.
        if (actividad.get() == null || !PuenteBotones.actividadVisible) {
            val aviso = constructor(
                app, CANAL_LLAMADA, "Llamada simulada", NotificationManager.IMPORTANCE_HIGH,
            )
                .setSmallIcon(android.R.drawable.sym_call_incoming)
                .setContentTitle(nombre)
                .setContentText("Llamada entrante")
                .setContentIntent(abrirApp(app, 15, Uri.parse("sanaysalva://app/llamada")))
                .setCategory(Notification.CATEGORY_CALL)
                .setAutoCancel(true)
                .setOngoing(true)
                .build()
            try {
                gestor(app).notify(ID_AVISO_LLAMADA, aviso)
            } catch (_: SecurityException) {
            }
        }
    }

    private fun pararLlamada() {
        timbre?.stop()
        timbre = null
        vibrador().cancel()
        gestor(app).cancel(ID_AVISO_LLAMADA)
    }

    // ------------------------------------------------------ Modo discreto

    fun discreto(c: Context): Boolean =
        c.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getBoolean(CLAVE_DISCRETO, false)

    /**
     * Activa uno de los dos alias del lanzador: "Sana y Salva" o
     * "Calculadora". DONT_KILL_APP evita que Android cierre la app (y con
     * ella los atajos y el temporizador) al cambiarlo.
     */
    private fun cambiarIcono(discreto: Boolean) {
        app.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit().putBoolean(CLAVE_DISCRETO, discreto).apply()
        val pm = app.packageManager
        fun poner(alias: String, activo: Boolean) = pm.setComponentEnabledSetting(
            ComponentName(app.packageName, alias),
            if (activo) PackageManager.COMPONENT_ENABLED_STATE_ENABLED
            else PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
            PackageManager.DONT_KILL_APP,
        )
        // Primero se enciende el nuevo: nunca quedan los dos apagados.
        if (discreto) {
            poner(ALIAS_CALCULADORA, true)
            poner(ALIAS_NORMAL, false)
        } else {
            poner(ALIAS_NORMAL, true)
            poner(ALIAS_CALCULADORA, false)
        }
    }
}
