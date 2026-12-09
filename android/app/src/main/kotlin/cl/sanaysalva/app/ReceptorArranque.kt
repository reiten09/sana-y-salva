package cl.sanaysalva.app

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/** Vuelve a activar los atajos con la pantalla apagada al reiniciar el teléfono. */
class ReceptorArranque : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED -> {
                if (ServicioBotones.estabaActivo(context)) ServicioBotones.iniciar(context)
            }
        }
    }
}
