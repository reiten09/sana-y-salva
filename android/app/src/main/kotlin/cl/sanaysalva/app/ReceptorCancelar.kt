package cl.sanaysalva.app

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/** Botón "Cancelar" de la notificación de cuenta atrás. */
class ReceptorCancelar : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        PuenteBotones.emitir(mapOf("evento" to "cancelar"))
    }
}
