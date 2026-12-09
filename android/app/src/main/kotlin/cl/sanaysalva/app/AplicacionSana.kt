package cl.sanaysalva.app

import android.app.Application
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
        val motor = FlutterEngine(this)
        PuenteBotones.conectar(this, motor.dartExecutor.binaryMessenger)
        PuenteSeguridad.conectar(this, motor.dartExecutor.binaryMessenger)
        motor.dartExecutor.executeDartEntrypoint(
            DartExecutor.DartEntrypoint.createDefault()
        )
        FlutterEngineCache.getInstance().put(MOTOR, motor)
    }

    companion object {
        const val MOTOR = "principal"
    }
}
