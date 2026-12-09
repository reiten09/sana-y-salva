# Atajos con los botones del teléfono

Permiten pedir ayuda sin mirar la pantalla. Se configuran en
**Pánico > Atajos con botones**.

| Acción | Patrón por defecto |
|---|---|
| Enviar SOS | Subir volumen 3 veces |
| Compartir ruta en vivo | Bajar volumen 3 veces |

Otras opciones: 5 veces el mismo botón, o alternar subir/bajar 4 veces.
No se pueden elegir dos patrones que se confundan (p. ej. subir ×3 y subir ×5).

## Cómo se evita activarlo sin querer

- Las pulsaciones tienen que ser seguidas (menos de 0,7 s entre una y otra).
- Mantener el botón apretado para cambiar el volumen no cuenta (las
  repeticiones automáticas llegan a menos de 90 ms y reinician la cuenta).
- Al reconocer el patrón el teléfono vibra 3 veces y empieza una cuenta atrás
  (5 s por defecto; 0, 3, 5 o 10 s) que se puede cancelar en la app o en la
  notificación. Al enviar, vibra una vez largo.
- En la pantalla de ajustes los patrones no envían nada: sirve para practicar.

## Android

- **Con la app abierta:** `MainActivity.dispatchKeyEvent` lee las teclas de
  volumen (sin consumirlas: el volumen cambia igual).
- **Con la pantalla apagada (opcional):** `ServicioBotones`, un servicio en
  primer plano con notificación fija, crea una `MediaSession` con control de
  volumen remoto (`VolumeProvider`). Android entrega las teclas de volumen a
  esa sesión cuando la pantalla está apagada. Con la pantalla encendida la
  sesión se desactiva y los botones funcionan como siempre.
  - No usa el servicio de accesibilidad: Google Play solo lo permite para
    apps de accesibilidad y lo revisa con lupa.
  - Tipo de servicio `specialUse` (Android 14+). Al publicar en Play hay que
    justificarlo en la Play Console (ya hay un texto en el manifiesto).
  - Limitaciones: si otra app está reproduciendo música, Android puede darle
    los botones a esa app. Algunas marcas (Xiaomi, Huawei, Oppo) cierran apps
    en segundo plano: hay que quitarle el ahorro de batería.
  - Se vuelve a activar solo al reiniciar el teléfono.
- El motor de Flutter se crea en `AplicacionSana` (no en la ventana), así el
  código Dart sigue vivo para enviar el SOS aunque se cierre la ventana.
- Android 12+ trae además "Emergencia SOS" (5 veces el botón de encendido),
  que funciona aparte.

## iOS

Apple no deja que ninguna app lea los botones de volumen en segundo plano.
La alternativa son los enlaces `sanaysalva://app/sos` y
`sanaysalva://app/ruta` (con la misma cuenta atrás), que se pueden usar desde:

- **Atajos** (acción "Abrir URL") y pedírselo a Siri por el nombre del atajo.
- **Tocar atrás** (Ajustes > Accesibilidad > Tocar > Tocar atrás): dos o tres
  golpecitos en la parte de atrás del iPhone ejecutan el atajo.

Los mismos enlaces funcionan en Android (rutinas, widgets de atajos).
