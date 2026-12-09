# Notificaciones push (paso a paso)

Con esto, los mensajes, las solicitudes de contacto y las alertas SOS
llegan aunque la app esté cerrada. Usa Firebase Cloud Messaging (FCM), que
es gratis; en iPhone, FCM entrega a través del servicio de Apple (APNs).

## Cómo funciona

```
Teléfono A escribe ──► Supabase guarda el mensaje (cifrado)
                         │  disparador push_mensaje
                         ▼
                   Edge Function enviar-push ──► FCM ──► Teléfono B
                   (busca los tokens de B)            "Tienes un mensaje nuevo"
```

- **Nada de contenido en la notificación.** El servidor no puede leer los
  mensajes (cifrado de extremo a extremo), y además la notificación no
  dice quién escribe: se ve en la pantalla bloqueada y la app tiene su
  propio bloqueo con huella. Los textos son fijos:
  - «Tienes un mensaje nuevo»
  - «Tienes una solicitud de contacto nueva»
  - «Alerta SOS: Alguien de tus contactos activó una alerta SOS. Abre la
    app para ver dónde está.»
- **SOS:** canal propio en Android («Alertas SOS de tus contactos»),
  prioridad máxima, sonido de alarma y vibración larga. En iPhone, nivel
  «urgente» (time-sensitive): se muestra aunque haya un modo de
  concentración.
- **Reacciones** (emojis) no notifican.
- Al tocar la notificación se abre la app (pidiendo la huella si está
  activada) y luego el chat.
- Al cerrar sesión, el teléfono deja de recibir avisos de esa cuenta.

## Lo que necesitas

- Una cuenta de Google para crear el proyecto de Firebase.
- 15 minutos.
- Para iPhone (más adelante): cuenta de Apple Developer y un Mac.

---

## Paso 1. Crear el proyecto de Firebase

1. Entra a <https://console.firebase.google.com> con tu cuenta de Google.
2. Toca **Crear un proyecto** (o *Agregar proyecto*).
3. Nombre: `Sana y Salva`. Acepta las condiciones y **Continuar**.
4. **Google Analytics: desactívalo.** La app no lo usa y así no se
   comparten datos de uso con Google. Toca **Crear proyecto**.

## Paso 2. Agregar las dos apps Android y descargar `google-services.json`

La app se compila en dos versiones con distinto nombre de paquete: la de
Play Store (`cl.sanaysalva.app`) y la del APK para instalar a mano
(`cl.sanaysalva.app.sideload`). Firebase tiene que conocer **las dos**, y el
archivo se descarga **después** de agregarlas, para que traiga ambas.

1. En la página del proyecto, toca el ícono de **Android**.
2. **Nombre del paquete de Android:** `cl.sanaysalva.app` (exacto).
3. Apodo: `Sana y Salva (Play Store)`. El SHA-1 no hace falta. **Registrar
   app**. En los pasos siguientes del asistente («Descargar», «Agregar el
   SDK de Firebase») toca **Siguiente** hasta **Ir a la consola**: el código
   ya está hecho y el archivo se baja al final.
4. Vuelve a la página del proyecto → **Agregar app** → **Android** otra vez.
5. **Nombre del paquete:** `cl.sanaysalva.app.sideload` (exacto). Apodo:
   `Sana y Salva (APK)`. **Registrar app** y sigue hasta **Ir a la consola**.
6. Ahora toca el engranaje ⚙️ → **Configuración del proyecto** → pestaña
   **General**, baja hasta **Tus apps**, elige cualquiera de las dos apps
   Android y toca **google-services.json** para descargarlo. Es un solo
   archivo y trae las dos apps (si lo abres con el Bloc de notas, verás
   `cl.sanaysalva.app` y `cl.sanaysalva.app.sideload`).
7. Ponlo en la carpeta del proyecto, en `android\app\google-services.json`
   (al lado de `build.gradle.kts`). O súbelo al chat y Claude lo deja en su
   lugar.

> Este archivo no es una contraseña (identifica la app ante Firebase), pero
> igual queda fuera del repositorio (`.gitignore`). Si más adelante se agrega
> otra versión con otro nombre de paquete, hay que agregarla en Firebase y
> volver a descargar el archivo: sin ella la compilación falla con «No
> matching client found for package name».

## Paso 3. Crear la llave de la cuenta de servicio (secreta)

Es la llave con la que el servidor le pide a Firebase que mande las
notificaciones. **Es secreta: no la subas al chat, a GitHub ni a ningún
otro lado.** Va solo en los secretos de Supabase.

1. En Firebase, toca el engranaje ⚙️ → **Configuración del proyecto**.
2. Pestaña **Cuentas de servicio**.
3. Toca **Generar nueva clave privada** → **Generar clave**. Se descarga un
   archivo `.json` (algo como `sana-y-salva-firebase-adminsdk-xxxx.json`).
4. Ábrelo con el **Bloc de notas** y déjalo abierto para el paso 5.

## Paso 4. Instalar la parte de la base de datos

1. En Supabase abre **SQL Editor** → **New query**.
2. Pega todo el contenido de
   `supabase/migrations/20261209120000_notificaciones_push.sql` y toca
   **Run**. Debe decir *Success*.
3. En una consulta nueva, ejecuta:
   ```sql
   select decrypted_secret from vault.decrypted_secrets where name = 'push_secreto';
   ```
   Copia el valor (64 letras y números). Lo usas en el paso 5.

## Paso 5. Instalar la función `enviar-push`

1. En Supabase abre **Edge Functions** → **Secrets** y agrega dos:

   | Name | Value |
   |---|---|
   | `PUSH_SECRETO` | el valor del paso 4.3 |
   | `FCM_CUENTA_SERVICIO` | **todo** el contenido del `.json` del paso 3, desde `{` hasta `}` |

   Toca **Save**.
2. Ahora **borra el archivo `.json` del paso 3** de tu computador (y de la
   papelera). Si algún día lo necesitas, se genera otro.
3. **Edge Functions** → **Deploy a new function** → **Via Editor**.
4. Nombre: `enviar-push` (exacto).
5. Borra el código de ejemplo, pega `supabase/functions/enviar-push/index.ts`
   y toca **Deploy function**.
6. Entra a la función → **Details** y **apaga «Verify JWT» / «Enforce JWT
   verification»**. La función la llama la base de datos con el secreto
   compartido, no una usuaria.

## Paso 6. Compilar la app

Con `google-services.json` en `android\app\`, vuelve a compilar el APK
(o el App Bundle para Play Store). Sin ese archivo la app compila y funciona
igual, pero sin notificaciones.

## Paso 7. Probar

1. Instala la app en dos teléfonos con dos cuentas que sean contactos.
2. En el teléfono B, acepta el permiso de notificaciones y cierra la app.
3. Desde A, manda un mensaje a B → en B debe aparecer «Tienes un mensaje
   nuevo».
4. Desde A, activa el SOS → en B debe sonar la alarma «Alerta SOS».
5. Si no llega, en **SQL Editor**:
   ```sql
   -- ¿B tiene su teléfono registrado?
   select usuaria, plataforma, actualizado_en from dispositivos order by actualizado_en desc;
   -- ¿Qué respondió la función? (las últimas llamadas)
   select id, status_code, content, created from net._http_response order by id desc limit 5;
   ```
   - Sin filas en `dispositivos`: falta `google-services.json` en la app o
     el permiso de notificaciones.
   - `401`: `PUSH_SECRETO` no coincide con el de Vault.
   - `500 "Falta configurar FCM"`: falta `FCM_CUENTA_SERVICIO`.
   - Los registros de la función están en **Edge Functions → enviar-push →
     Logs**.

## iPhone (cuando haya cuenta de Apple Developer)

1. En <https://developer.apple.com/account/resources/authkeys/list> crea una
   **Key** con **Apple Push Notifications service (APNs)** y descarga el
   `.p8` (anota el *Key ID* y tu *Team ID*).
2. En Firebase: **Configuración del proyecto → Cloud Messaging → Apps de
   Apple → Clave de autenticación de APNs → Subir** el `.p8` con esos IDs.
3. En Firebase agrega una app **iOS** con el ID de paquete
   `cl.sanaysalva.app` y descarga `GoogleService-Info.plist`.
4. En el Mac, abre `ios/Runner.xcworkspace` en Xcode, arrastra
   `GoogleService-Info.plist` a la carpeta **Runner** (marca *Copy items if
   needed* y el destino *Runner*).
5. En **Runner → Signing & Capabilities** confirma que estén **Push
   Notifications**, **Time Sensitive Notifications** y **Background Modes →
   Remote notifications** (el código ya trae el archivo
   `Runner.entitlements` y el modo en `Info.plist`).

El sonido de alarma del SOS en iPhone es el predeterminado. Las «alertas
críticas» (que suenan con el teléfono en silencio) requieren un permiso
especial que Apple aprueba caso a caso; se puede pedir más adelante.

## Qué datos ve cada parte

| Quién | Qué ve |
|---|---|
| Supabase | Que una cuenta tiene tokens de teléfonos, y si un mensaje es normal, SOS o reacción. No el contenido. |
| Firebase / Google / Apple | El token del teléfono y el texto fijo de la notificación. No el usuario, no el contenido, no quién escribe. |
| La pantalla bloqueada | Solo el texto fijo. En Android el canal es «privado»: con bloqueo seguro dice «Contenido oculto» hasta desbloquear. |
