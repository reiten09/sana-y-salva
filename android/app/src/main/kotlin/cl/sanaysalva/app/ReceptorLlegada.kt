package cl.sanaysalva.app

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.PowerManager

/**
 * Alarmas de "Avísame si no llego" y el botón "Llegué bien" de la
 * notificación. Si Android había cerrado la app, recibir la alarma vuelve a
 * crear el proceso (y con él el motor de Flutter en AplicacionSana); el
 * evento queda en cola hasta que Dart empieza a escuchar.
 */
class ReceptorLlegada : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        // Que la CPU no se duerma mientras Dart arranca y envía el SOS.
        val pm = context.getSystemService(Context.POWER_SERVICE) as PowerManager
        pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "SanaYSalva:llegada").apply {
            setReferenceCounted(false)
            acquire(2 * 60_000L)
        }
        when (intent.action) {
            PuenteSeguridad.ACCION_RECORDATORIO -> {
                // Aviso inmediato desde aquí, por si Dart tarda en arrancar.
                PuenteSeguridad.avisoLlegada(
                    context,
                    "¿Llegaste bien?",
                    "Confirma tu llegada o se avisará a tus contactos de confianza.",
                )
                PuenteBotones.emitir(mapOf("evento" to "llegada", "tipo" to "recordatorio"))
            }
            PuenteSeguridad.ACCION_VENCIDO ->
                PuenteBotones.emitir(mapOf("evento" to "llegada", "tipo" to "vencido"))
            PuenteSeguridad.ACCION_CONFIRMAR -> {
                PuenteSeguridad.cancelarLlegada(context)
                PuenteBotones.emitir(mapOf("evento" to "llegada", "tipo" to "confirmar"))
            }
        }
    }
}
