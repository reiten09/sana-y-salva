# Sana y Salva

App de seguridad personal para mujeres, para **iOS y Android**.

Esta es la **base del proyecto**: la estructura, la conexión entre Flutter y
Rust, y pantallas de ejemplo para las cuatro funciones principales. Los
servicios de plataforma (GPS real, SMS, grabación) todavía están simulados.

## Arquitectura

```
┌──────────────────────────────────────────────┐
│ Flutter (Dart)  ─  interfaz y plataforma      │
│  • Pantallas: pánico, contactos, ruta,        │
│    evidencia                                  │
│  • Plugins: GPS, notificaciones, SMS,         │
│    SOS en segundo plano, micrófono/cámara     │
└───────────────────┬──────────────────────────┘
                    │ flutter_rust_bridge (FFI)
┌───────────────────▼──────────────────────────┐
│ Núcleo Rust (nucleo_seguro)  ─  lógica común  │
│  • Cifrado de datos sensibles                 │
│  • Contactos de confianza                     │
│  • Ubicación y ruta compartida                │
│  • Alerta SOS y huella de la evidencia        │
└──────────────────────────────────────────────┘
```

**¿Por qué así?** Flutter permite una sola interfaz para iOS y Android. La
lógica sensible (cifrado, validaciones, reglas de alerta) vive en Rust: se
escribe una vez, se prueba aparte y es la misma en ambos teléfonos. Lo que
depende de cada sistema operativo (permisos, GPS, servicios en segundo plano)
se hace con plugins de Flutter.

## Estructura de carpetas

```
app_segura/
├── lib/
│   ├── main.dart                 # Arranque: carga el núcleo Rust
│   ├── app/                      # App, navegación y tema
│   ├── funciones/
│   │   ├── panico/               # Botón SOS (mantener presionado)
│   │   ├── contactos/            # Contactos de confianza
│   │   ├── ruta/                 # Compartir ruta en tiempo real
│   │   └── evidencia/            # Grabación de evidencia
│   ├── servicios/                # Interfaces de plataforma (hoy simuladas)
│   └── src/rust/                 # Código Dart GENERADO, no editar a mano
├── rust/                         # Núcleo Rust
│   └── src/api/
│       ├── cifrado.rs            # ChaCha20-Poly1305
│       ├── contactos.rs          # Modelo y validación de teléfonos (+56)
│       ├── ubicacion.rs          # Distancias, enlaces de mapa, desvíos
│       ├── ruta.rs               # Cuándo avisar y mensajes del trayecto
│       ├── sos.rs                # Mensaje y destinatarios de la alerta
│       ├── evidencia.rs          # Huella SHA-256 de los archivos
│       └── inicio.rs             # Inicialización
├── rust_builder/                 # Compila Rust dentro de Android/iOS (cargokit)
├── flutter_rust_bridge.yaml      # Configuración del generador
├── integration_test/             # Pruebas en dispositivo (incluye Rust)
└── test/                         # Pruebas rápidas de Dart
```

## Requisitos

- [Flutter](https://docs.flutter.dev/get-started/install) estable (probado con 3.50)
- [Rust](https://rustup.rs) estable
- Generador de enlaces:
  ```bash
  cargo install flutter_rust_bridge_codegen --version 2.13.0
  ```
- **Android:** Android Studio con el NDK instalado, y los destinos de Rust:
  ```bash
  rustup target add aarch64-linux-android armv7-linux-androideabi x86_64-linux-android
  ```
- **iOS (solo en Mac):** Xcode, CocoaPods y:
  ```bash
  rustup target add aarch64-apple-ios aarch64-apple-ios-sim x86_64-apple-ios
  ```

## Compilar y ejecutar

```bash
flutter pub get
flutter run            # con un emulador o teléfono conectado
```

El núcleo Rust se compila solo durante `flutter run` / `flutter build`
gracias a `rust_builder`. La primera compilación tarda varios minutos.

## Cambiar el núcleo Rust

1. Edita o agrega funciones públicas en `rust/src/api/`.
2. Regenera los enlaces:
   ```bash
   flutter_rust_bridge_codegen generate
   ```
3. Usa las nuevas funciones desde Dart importando
   `package:app_segura/src/rust/api/<modulo>.dart`.

## Pruebas

```bash
cd rust && cargo test          # lógica del núcleo
flutter test                   # pruebas de Dart
flutter test integration_test  # en dispositivo, llama a Rust de verdad
```

## Próximos pasos

| Función | Plugins previstos | Estado |
|---|---|---|
| Envío de alertas SOS por SMS | `another_telephony` (Android), `url_launcher` (iOS) | **Listo** |
| Ubicación GPS en la alerta | `geolocator` | **Listo** |
| Contactos y nombre guardados cifrados | `flutter_secure_storage`, `shared_preferences` + `cifrado.rs` | **Listo** |
| Compartir trayecto por SMS con mapa | `geolocator`, `flutter_map` + `ruta.rs` | **Listo** |
| Modo oscuro (según el sistema o manual) | — | **Listo** |
| Grabación de evidencia | `record`, `camera` | Simulado |
| Botón de pánico en segundo plano | `flutter_background_service`, `flutter_local_notifications` | Pendiente |

### Cómo funciona el SOS

1. Mantén presionado el botón **SOS**.
2. La app toma tu ubicación GPS (si no hay señal en 10 s, usa la última conocida).
3. El núcleo Rust arma el mensaje con un enlace de Google Maps y elige a los
   contactos que tienen activado "avisar en SOS".
4. **Android:** los SMS se envían solos (pide el permiso de SMS la primera vez).
   **iOS:** Apple no permite enviar SMS automáticamente, así que se abre
   Mensajes con todo escrito y basta con tocar "Enviar".

> Ojo para publicar en Google Play: el permiso `SEND_SMS` está restringido y
> requiere declarar el uso en la consola de Play. Si no se aprueba, la app
> abre la app de mensajes igual que en iOS.

La app se llama **Sana y Salva** (identificador `cl.sanaysalva.app`). El
nombre interno del proyecto Dart sigue siendo `app_segura`. El ícono
(corazón con curita) es provisional.

### Cómo funciona compartir trayecto

1. En la pestaña **Ruta**, toca "Compartir mi trayecto": tus contactos con
   "ver ruta" reciben un SMS con tu ubicación.
2. Mientras te mueves, el núcleo Rust decide cuándo enviar otro aviso: si
   avanzaste 500 m o pasaron 10 minutos, nunca más de uno cada 2 minutos.
   En iPhone los avisos se envían con el botón "Enviar mi ubicación ahora".
3. Al tocar "Llegué bien", tus contactos reciben el aviso de llegada.

Los mapas (app y página del enlace) usan las teselas World Street Map de
Esri, con atribución. OpenStreetMap bloquea apps y CARTO ahora exige clave.
Antes de publicar en las tiendas conviene crear una cuenta gratuita de
ArcGIS Location Platform (o de otro proveedor) y usar una clave propia.

## Permisos

La primera vez que se entra, la app muestra la pantalla **Permisos** con
cada uno explicado (también se abre desde el ícono del escudo en Pánico).
Además se piden en contexto: el micrófono al grabar evidencia, y la
ubicación y las notificaciones al compartir trayecto. El SOS nunca muestra
explicaciones: pide directo para no perder tiempo.

| Permiso | Android | iOS | Para qué |
|---|---|---|---|
| Ubicación | `ACCESS_FINE/COARSE_LOCATION` | `NSLocationWhenInUseUsageDescription` | SOS y trayecto |
| Seguir con pantalla apagada | `FOREGROUND_SERVICE(_LOCATION)`, `WAKE_LOCK` | `NSLocationAlwaysAndWhenInUseUsageDescription`, `UIBackgroundModes: location` | Trayecto |
| Notificaciones | `POST_NOTIFICATIONS` | — | Aviso del trayecto activo |
| SMS | `SEND_SMS` | — (se abre Mensajes) | SOS |
| Micrófono | `RECORD_AUDIO` | `NSMicrophoneUsageDescription`, `UIBackgroundModes: audio` | Evidencia |
| Internet | `INTERNET` | — | Servidor y mapas |

En iOS, `ios/Podfile` activa solo esos permisos en `permission_handler`.

## Trayecto en vivo por WhatsApp

WhatsApp no deja que otras apps usen su "ubicación en tiempo real", así que
Sana y Salva usa un enlace propio:

1. En **Ruta**, "Compartir por WhatsApp" crea un trayecto en el servidor con
   un token secreto (192 bits) que vence en 8 horas.
2. Se abre WhatsApp con el mensaje y el enlace; tú eliges a quién mandarlo.
3. Mientras te mueves, la app sube tu posición cada 10 s como máximo.
4. Quien abre el enlace ve el mapa en una página web (`web_trayecto/`) que se
   actualiza cada 15 s, sin instalar nada.
5. Al tocar "Llegué bien" (o al vencer), la página dice que llegaste bien y
   deja de mostrar tu ubicación.

Servidor: `supabase/migrations/20261209050000_trayectos_compartidos.sql`.
La página se publica con GitHub Pages en `urlPaginaTrayecto`
(`lib/servicios/config_supabase.dart`).

## Licencia

Sana y Salva es software libre bajo la [GNU GPL v3.0](LICENSE). Puedes usarlo,
estudiarlo, modificarlo y compartirlo, siempre que las versiones modificadas
se publiquen con la misma licencia.
