package cl.sanaysalva.app

import android.content.Intent
import android.os.Bundle
import android.view.KeyEvent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngineCache

class MainActivity : FlutterActivity() {
    // Usa el motor creado por AplicacionSana, que sobrevive a esta ventana.
    override fun getCachedEngineId(): String? =
        if (FlutterEngineCache.getInstance().contains(AplicacionSana.MOTOR)) {
            AplicacionSana.MOTOR
        } else {
            null
        }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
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
