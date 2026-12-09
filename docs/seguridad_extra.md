# Funciones de seguridad extra

Están en **Pánico**, bajo el botón SOS: una fila con 133 · 1455 · 149 y
cuatro tarjetas. El código vive en `lib/funciones/seguridad/` y, del lado
nativo, en `PuenteSeguridad.kt` / `ReceptorLlegada.kt` (Android) y
`SeguridadExtra` en `AppDelegate.swift` (iOS). Canal: `sanaysalva/seguridad`.

## Avísame si no llego

1. La usuaria elige cuánto se demora (15 min a 2 h, u otra hora) y, si
   quiere, a dónde va.
2. Recordatorio 5 min antes (o a la mitad si el plazo es corto), con el botón
   **Llegué bien** en la notificación.
3. A la hora empieza la misma cuenta atrás del SOS (30 s, se puede cancelar en
   la app o en la notificación) y después se envía el SOS normal (SMS + app),
   con la frase "No confirmó que llegó bien a "destino" a la hora acordada."

**Android:** `AlarmManager.setExactAndAllowWhileIdle` despierta el teléfono
aunque esté en reposo. Si Android había cerrado la app, la alarma vuelve a
crear el proceso; `AplicacionSana` arranca el motor de Flutter y
`ControladorLlegada.iniciar()` ve que la hora pasó y envía. El estado está en
`SharedPreferences`, así que sobrevive a cierres y reinicios (al reiniciar, el
receptor de arranque abre el proceso y Dart vuelve a poner las alarmas).

- Permiso `SCHEDULE_EXACT_ALARM`: en Android 14+ viene apagado. La pantalla
  lo detecta y ofrece abrir "Alarmas y recordatorios". Sin él la alarma puede
  atrasarse unos minutos. No se usa `USE_EXACT_ALARM` (Play lo reserva a apps
  de alarma y calendario).
- Con el sabor **play** (sin `SEND_SMS`) el SOS automático solo puede avisar
  por la app y abrir Mensajes; con la pantalla apagada no se puede abrir
  Mensajes. Las notificaciones push (PR 14) cubren el aviso por la app.
- La ubicación con la app en segundo plano puede ser la última conocida.

**iOS:** no deja ejecutar código a una hora con la app cerrada. Se programan
notificaciones locales (recordatorio y vencimiento); el SOS sale solo si la
app sigue viva. Para que funcione siempre, el siguiente paso es que el
servidor (Supabase, con un cron) envíe el aviso si no llega la confirmación.

## Llamada falsa

Inmediata o en 10 s, 30 s, 1, 5 o 15 min, con el nombre que se quiera. La
pantalla de llamada (entrante y en curso, con cronómetro) va sobre todo lo
demás: también sobre la calculadora y el desbloqueo. Deja de sonar a los 45 s.

- **Android:** suena el tono de llamada del teléfono y vibra. Si la app no está
  a la vista, aparece una notificación de llamada entrante que abre la
  pantalla. No usa `USE_FULL_SCREEN_INTENT` (Play lo limita a apps de llamadas
  y alarmas).
- **iOS:** vibra; hay que dejar la app abierta hasta que suene.

## Modo discreto

- **Ícono:** Android cambia entre dos `activity-alias` (`.LanzadorNormal` y
  `.LanzadorCalculadora`) con `PackageManager.DONT_KILL_APP`. Los nombres de
  clase dependen del `namespace` (`cl.sanaysalva.app`) y el paquete de
  `applicationId`, así que funciona igual con `cl.sanaysalva.app.sideload`.
  Algunos lanzadores tardan unos segundos y quitan el acceso directo del
  escritorio. iOS usa el ícono alternativo `AppIconCalculadora` (el nombre no
  se puede cambiar y el sistema muestra un aviso).
- **Calculadora:** al abrir la app, o al volver a ella, se ve una calculadora
  que funciona. Código secreto (4 a 8 números, cifrado en el teléfono) + "="
  para entrar. Mantener "=" 2 s pide el SOS con cuenta atrás.
- **Salida rápida:** tocar con tres dedos a la vez (o el botón del ojo en
  Pánico). Tapa la app con la calculadora y, en Android, cierra la ventana y
  la quita de recientes. El motor sigue vivo: trayecto, temporizador y atajos
  continúan.
- Con el modo activo, la notificación fija de los atajos dice "Servicio
  activo" en vez de nombrar la app.

El SOS, los atajos de volumen y la cuenta atrás funcionan con el bloqueo con
huella y con el modo discreto: viven fuera de la interfaz y la tarjeta de la
cuenta atrás va por encima de todo.

## Números de ayuda

Revisados el 9 de diciembre de 2026 en ChileAtiende:

| Número | Servicio | Horario |
|---|---|---|
| 133 | Carabineros | 24 h |
| 1455 | Orientación en violencias de género (SernamEG) | Lunes a domingo, 8:00 a 00:00, festivos incluidos (ficha actualizada el 3-feb-2026) |
| 149 | Fono Familia (Carabineros), violencia intrafamiliar | 24 h (ficha actualizada el 20-may-2026) |
| 131 | SAMU | 24 h |
| 132 | Bomberos | 24 h |

Tocar un número abre el marcador con el número escrito (no llama solo, para
evitar llamadas por error). Conviene revisarlos antes de cada versión.
