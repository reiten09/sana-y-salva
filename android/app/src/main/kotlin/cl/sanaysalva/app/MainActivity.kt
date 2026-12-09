package cl.sanaysalva.app

import android.content.Intent
import android.os.Bundle
import android.view.KeyEvent
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngineCache
import java.lang.ref.WeakReference

// FragmentActivity: la necesita local_auth para el diálogo de huella / patrón.
class MainActivity : FlutterFragmentActivity() {
    companion object {
        private var actual = WeakReference<MainActivity>(null)

        /** Pantallas con las palabras de recuperación: sin capturas ni vista
         *  previa en "apps recientes". */
        @Volatile
        var privada = false
            private set

        fun pantallaPrivada(activa: Boolean) {
            privada = activa
            actual.get()?.let { a -> a.runOnUiThread { a.aplicarPrivada() } }
        }
    }

    private fun aplicarPrivada() {
        if (privada) {
            window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        } else {
            window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
        }
    }

    // Usa el motor creado por AplicacionSana, que sobrevive a esta ventana.
    override fun getCachedEngineId(): String? =
        if (FlutterEngineCache.getInstance().contains(AplicacionSana.MOTOR)) {
            AplicacionSana.MOTOR
        } else {
            null
        }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        actual = WeakReference(this)
        PuenteSeguridad.actividad = WeakReference(this)
        aplicarPrivada()
        if (savedInstanceState == null) PuenteBotones.enlace(intent?.data)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        PuenteBotones.enlace(intent.data)
    }

    override fun onResume() {
        super.onResume()
        PuenteBotones.actividadVisible = true
        actual = WeakReference(this)
        PuenteSeguridad.actividad = WeakReference(this)
        aplicarPrivada()
    }

    override fun onPause() {
        PuenteBotones.actividadVisible = false
        super.onPause()
    }

    // Con la app a la vista, las teclas de volumen llegan aquí. No se
    // consumen: el volumen cambia igual que siempre.
    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        if (event.action == KeyEvent.ACTION_DOWN) {
            when (event.keyCode) {
                KeyEvent.KEYCODE_VOLUME_UP -> PuenteBotones.tecla(true)
                KeyEvent.KEYCODE_VOLUME_DOWN -> PuenteBotones.tecla(false)
            }
        }
        return super.dispatchKeyEvent(event)
    }
}
