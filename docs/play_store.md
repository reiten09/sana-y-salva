# Publicar en Google Play

Materiales de la ficha (textos, formularios, gráficos, checklist):
carpeta `playstore/` de los archivos del proyecto. Aquí va la parte técnica.

## Sabores: `play` y `sideload`

| | `play` (Google Play) | `sideload` (APK a mano) |
|---|---|---|
| applicationId | `cl.sanaysalva.app` | `cl.sanaysalva.app.sideload` |
| SEND_SMS | **no** (Play lo rechaza si no eres la app de SMS predeterminada) | sí |
| Alerta SOS por SMS | abre Mensajes con números y texto listos: un toque en "Enviar" | sale sola, sin tocar nada |
| Aviso por la app a contactos con cuenta | sí, automático | sí, automático |

`flutter run` y `flutter test` usan `play` (por `default-flavor` en
`pubspec.yaml`). El código lo decide con `smsDirectoPermitido`
(`lib/servicios/canal_distribucion.dart`), que es una constante de
compilación.

```powershell
flutter build appbundle --release --flavor play       # para Play (mejor: tool\play\construir_aab.ps1)
flutter build apk --release --flavor sideload         # APK de prueba con SMS automático
flutter build apk --release --flavor play             # APK igual a la de Play
```

Las APK quedan en `build\app\outputs\flutter-apk\app-<sabor>-release.apk`.

> Limitación conocida del sabor `play`: con la pantalla apagada (atajo de
> botones), Android no deja abrir Mensajes desde segundo plano, así que el
> SOS sale solo por la app a los contactos con cuenta. Para cubrir ese caso
> sin SEND_SMS hace falta enviar el SMS desde el servidor (p. ej. una
> función de Supabase con un proveedor de SMS), o la notificación push que
> se está construyendo aparte.

## Firma (Play App Signing)

1. `powershell -ExecutionPolicy Bypass -File tool\play\crear_llave.ps1`
   crea la **llave de subida** en
   `%USERPROFILE%\Documents\llaves-sana-y-salva\` y escribe
   `android\key.properties`. Ninguno de los dos va a git.
2. Respalda esa carpeta en dos lugares (pendrive guardado en casa + gestor
   de contraseñas o nube con verificación en dos pasos).
3. Al crear la app en la consola, deja activado **Play App Signing**
   (viene por defecto). Google genera y guarda la llave final; la tuya solo
   sirve para subir. Si la pierdes, se pide un reemplazo en
   *Prueba y publicación → Configuración → Integridad de la app*.

Sin `key.properties`, el release se firma con la llave de depuración (sirve
para probar, Play lo rechaza).

## Versiones

`version: 1.0.0+1` en `pubspec.yaml` = versionName `1.0.0`, versionCode `1`.
Cada subida a Play necesita un versionCode mayor.
`tool\play\construir_aab.ps1` lo sube solo (+1) y deja el `.aab` en
`%USERPROFILE%\Documents\SanaySalva-play\`. Con `-Version 1.1.0` cambia
también el nombre.

## Eliminar cuenta (requisito de Play)

Menú de la cuenta → *Eliminar cuenta*, pide la contraseña. Usa la función
`supabase/functions/eliminar-cuenta`; hay que desplegarla antes de publicar:

```sh
supabase functions deploy eliminar-cuenta --no-verify-jwt
```

Enlace web para la consola: https://reiten09.github.io/sana-y-salva-web/eliminar-cuenta/

## API objetivo

`targetSdk = 36` (Android 16): obligatorio para apps nuevas desde el
31-08-2026.
