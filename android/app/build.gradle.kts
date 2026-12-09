import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Llave de subida (upload key) para Google Play. El archivo android/key.properties
// y la llave .jks NO van en git (ver .gitignore y docs/play_store.md).
// Sin key.properties, el release se firma con la llave de depuración para que
// `flutter run --release` siga funcionando, pero ese .aab no sirve para Play.
val propiedadesLlave = Properties()
val archivoLlave = rootProject.file("key.properties")
val hayLlave = archivoLlave.exists()
if (hayLlave) {
    FileInputStream(archivoLlave).use { propiedadesLlave.load(it) }
}

// Notificaciones push: solo si está la configuración de Firebase. Ese
// archivo no se sube al repositorio (ver docs/notificaciones_push.md); sin
// él la app compila igual, sin push.
if (file("google-services.json").exists()) {
    apply(plugin = "com.google.gms.google-services")
}

android {
    namespace = "cl.sanaysalva.app"
    // permission_handler_android exige compilar con Android 37.
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    // AGP 9 desactiva resValue por defecto; los sabores lo usan para el nombre.
    buildFeatures {
        resValues = true
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "cl.sanaysalva.app"
        minSdk = flutter.minSdkVersion
        // Google Play exige apuntar a Android 16 (API 36) desde el 31-08-2026.
        targetSdk = 36
        // Salen de pubspec.yaml (version: NOMBRE+CODIGO) o de
        // --build-name / --build-number. Cada .aab que se sube a Play debe
        // tener un versionCode mayor que el anterior.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // Dos sabores (ver lib/servicios/canal_distribucion.dart):
    //  - play: Google Play, sin SEND_SMS (abre Mensajes con todo escrito).
    //  - sideload: APK para instalar a mano, con envío automático de SMS.
    // `flutter run` usa "play" por defecto (default-flavor en pubspec.yaml).
    flavorDimensions += "canal"
    productFlavors {
        create("play") {
            dimension = "canal"
            resValue("string", "app_name", "Sana y Salva")
        }
        create("sideload") {
            dimension = "canal"
            applicationIdSuffix = ".sideload"
            versionNameSuffix = "-sideload"
            resValue("string", "app_name", "Sana y Salva (APK)")
        }
    }

    signingConfigs {
        if (hayLlave) {
            create("subida") {
                keyAlias = propiedadesLlave.getProperty("keyAlias")
                keyPassword = propiedadesLlave.getProperty("keyPassword")
                storeFile = file(propiedadesLlave.getProperty("storeFile"))
                storePassword = propiedadesLlave.getProperty("storePassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (hayLlave) {
                signingConfigs.getByName("subida")
            } else {
                signingConfigs.getByName("debug")
            }
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
