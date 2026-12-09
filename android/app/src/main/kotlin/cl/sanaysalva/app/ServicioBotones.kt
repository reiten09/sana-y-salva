package cl.sanaysalva.app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ServiceInfo
import android.media.AudioManager
import android.media.VolumeProvider
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.os.Build
import android.os.IBinder
import android.os.PowerManager

/**
 * Escucha los botones de volumen con la pantalla apagada.
 *
 * Android no entrega las teclas a una app que no está a la vista, salvo a la
 * sesión multimedia activa. Este servicio en primer plano (con notificación
 * fija) crea una MediaSession con control de volumen "remoto": con la
 * pantalla apagada, cada pulsación llega a onAdjustVolume. No usa el
 * servicio de accesibilidad (Google Play lo restringe) ni reproduce audio.
 *
 * La sesión solo se activa con la pantalla apagada: con la pantalla
 * encendida los botones cambian el volumen como siempre (y si la app está a
 * la vista, MainActivity lee las teclas).
 */
class ServicioBotones : Service() {
    private var sesion: MediaSession? = null
    private lateinit var audio: AudioManager

    private val receptorPantalla = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            when (intent.action) {
                Intent.ACTION_SCREEN_OFF -> activarSesion(true)
                Intent.ACTION_SCREEN_ON -> activarSesion(false)
            }
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        audio = getSystemService(Context.AUDIO_SERVICE) as AudioManager
        ponerEnPrimerPlano()
        PuenteBotones.servicioActivo = true

        val volumen = object : VolumeProvider(VOLUME_CONTROL_RELATIVE, 100, 50) {
            override fun onAdjustVolume(direction: Int) {
                if (direction == 0 || PuenteBotones.actividadVisible) return
                PuenteBotones.tecla(direction > 0)
                // Si suena música, que el botón la siga controlando.
                if (audio.isMusicActive) {
                    audio.adjustStreamVolume(AudioManager.STREAM_MUSIC, direction, 0)
                }
            }
        }
        sesion = MediaSession(this, "SanaYSalvaBotones").apply {
            setPlaybackToRemote(volumen)
            setPlaybackState(
                PlaybackState.Builder()
                    .setState(PlaybackState.STATE_PLAYING, 0, 1f)
                    .build()
            )
        }
        val filtro = IntentFilter().apply {
            addAction(Intent.ACTION_SCREEN_OFF)
            addAction(Intent.ACTION_SCREEN_ON)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(receptorPantalla, filtro, Context.RECEIVER_NOT_EXPORTED)
        } else {
            registerReceiver(receptorPantalla, filtro)
        }
        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
        activarSesion(!pm.isInteractive)
    }

    private fun activarSesion(activa: Boolean) {
        sesion?.isActive = activa
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        ponerEnPrimerPlano()
        return START_STICKY
    }

    override fun onDestroy() {
        PuenteBotones.servicioActivo = false
        try {
            unregisterReceiver(receptorPantalla)
        } catch (_: IllegalArgumentException) {
        }
        sesion?.release()
        sesion = null
        super.onDestroy()
    }

    private fun ponerEnPrimerPlano() {
        val gestor = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            gestor.createNotificationChannel(
                NotificationChannel(
                    CANAL, "Atajos con botones", NotificationManager.IMPORTANCE_MIN,
                ).apply { setShowBadge(false) }
            )
        }
        val abrir = PendingIntent.getActivity(
            this, 0,
            Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val constructor = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CANAL)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this).setPriority(Notification.PRIORITY_MIN)
        }
        val aviso = constructor
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(
                if (PuenteSeguridad.discreto(this)) "Servicio activo"
                else "Atajos con botones activos"
            )
            .setContentText(
                if (PuenteSeguridad.discreto(this)) "Toca para abrir."
                else "Sana y Salva escucha los botones de volumen."
            )
            .setContentIntent(abrir)
            .setOngoing(true)
            .build()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startForeground(ID, aviso, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        } else {
            startForeground(ID, aviso)
        }
    }

    companion object {
        private const val CANAL = "atajos_botones"
        private const val ID = 4201
        private const val PREFS = "atajos_botones"
        private const val CLAVE = "activo"

        fun estabaActivo(contexto: Context): Boolean =
            contexto.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getBoolean(CLAVE, false)

        private fun recordar(contexto: Context, activo: Boolean) {
            contexto.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                .edit().putBoolean(CLAVE, activo).apply()
        }

        /** Devuelve false si Android no dejó iniciarlo (p. ej. desde segundo plano). */
        fun iniciar(contexto: Context): Boolean = try {
            val intent = Intent(contexto, ServicioBotones::class.java)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                contexto.startForegroundService(intent)
            } else {
                contexto.startService(intent)
            }
            recordar(contexto, true)
            true
        } catch (_: Exception) {
            false
        }

        fun detener(contexto: Context) {
            recordar(contexto, false)
            contexto.stopService(Intent(contexto, ServicioBotones::class.java))
        }
    }
}
