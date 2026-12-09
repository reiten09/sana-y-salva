# Mensajería cifrada

Las usuarias se agregan por su **nombre de usuario exacto**, aceptan o
rechazan solicitudes y conversan en **chats 1:1 o grupos** (de 2 a 50
personas). Todo va cifrado de extremo a extremo: Supabase solo guarda texto
cifrado. También se puede **bloquear** y **reportar**, **reaccionar** con
emojis y ver si el mensaje se **leyó**.

## Dónde está cada cosa

| Parte | Archivo |
|---|---|
| Criptografía | `rust/src/api/mensajeria.rs` |
| Estado y servidor en la app | `lib/funciones/mensajes/repositorio_mensajes.dart` |
| Pantallas (pestaña Mensajes) | `lib/funciones/mensajes/pantallas_mensajes.dart` |
| Tablas, RLS y funciones | `supabase/migrations/20261209010000_mensajeria.sql` |
| Avisos en tiempo real | `supabase/migrations/20261209020000_avisos_tiempo_real.sql` |
| Limpieza de grupos vacíos | `supabase/migrations/20261209030000_conversaciones_huerfanas.sql` |
| Estado en una llamada | `supabase/migrations/20261209040000_estado_mensajeria.sql` |
| Leído y vista previa | `supabase/migrations/20261209060000_lecturas_y_vista_previa.sql` |
| Reacciones (formato) | `lib/funciones/mensajes/contenido.dart` |

## SOS por la app

- Al activar el SOS, además de los SMS, cada contacto de la app recibe una
  **alerta cifrada** en su chat directo con el texto del SMS y un botón
  "Ver ubicación". Se ve roja, distinta de un mensaje normal.
- Va **en paralelo**: el SMS no espera a la app. Si no hay conexión, la
  alerta queda guardada en el teléfono y se reintenta al conectar, al
  volver a la app y cada 20 s, durante 24 horas.
- Por defecto la reciben todos los contactos aceptados. Se puede apagar
  por contacto en la información del chat ("Avisarle cuando active el
  SOS"); esa preferencia vive solo en el teléfono.
- Formato: U+0001 + `{"t":"sos","x":texto,"u":enlace}`. El botón solo abre
  enlaces https a Google Maps, OpenStreetMap o Apple Maps. Una versión
  antigua de la app no muestra la alerta (la ignora), así que ambas
  personas necesitan esta versión o una más nueva.
- Aún no hay notificaciones push: la alerta se ve al abrir la app.

## Reacciones y leído

- **Reacciones**: se mantiene presionado un mensaje (o doble toque para ❤️)
  y se elige ❤️ 👍 😂 😮 😢 🙏. Tocar la reacción debajo del mensaje la
  pone o la quita. Cada persona tiene una reacción por mensaje.
- Una reacción viaja como un **mensaje cifrado más** (con la misma clave,
  relleno y datos asociados), así que el servidor no puede distinguir una
  reacción de un texto corto ni saber a qué mensaje responde. No hay tabla
  nueva ni se revela nada que antes no se supiera.
- **Leído**: un visto = enviado, dos vistos = leído por todas (en grupos,
  dos vistos tenues = leído por algunas). La tabla `lecturas` guarda hasta
  qué id de mensaje leyó cada integrante; solo la ven las integrantes y
  llega por tiempo real. Revela al servidor *cuándo* se abrió un chat, igual
  que cualquier app con confirmación de lectura.
- La lista de chats muestra el último mensaje (descifrado en el teléfono),
  la hora y un punto si hay mensajes sin leer.
- Capturas del diseño: `flutter test test/capturas --update-goldens`
  (con `cd rust && cargo build` antes) genera `test/capturas/salida/8-*`,
  `9-*` y `10-*`.

## Usuario único

`cuentas.usuario` es `UNIQUE` y el check solo admite minúsculas
(`^[a-z0-9._-]{3,32}$`), y la app pasa todo a minúsculas antes de enviarlo.
Así "Ana" y "ana" son la misma cuenta. Además hay un índice único sobre
`lower(usuario)` por si el check cambia algún día. Probado en el proyecto
real: repetir un usuario da 409 y con mayúsculas da 400.

## Cifrado

```
clave de cuenta ──HKDF──► envuelve la clave privada X25519 (se guarda en el servidor)

por conversación y época:
  clave al azar (32 B) ──X25519 efímero + HKDF + XChaCha20-Poly1305──► un sobre por integrante
  mensaje ──XChaCha20-Poly1305 (datos asociados: chat, época, remitente)──► texto cifrado
```

- **Identidad**: un par X25519 por usuaria. La privada se guarda en el
  servidor cifrada con la clave de cuenta, así que funciona en un teléfono
  nuevo y tras recuperar la cuenta con las 6 palabras. La pública no se
  puede cambiar (RLS), para que una sesión robada no la reemplace.
- **Grupos**: cuando alguien entra o sale, se crea una **época** nueva con
  otra clave que solo reciben quienes están. Quien entra no lee lo
  anterior; quien sale no lee lo siguiente. Si alguien sale por su cuenta,
  el grupo queda marcado y la próxima integrante que escriba rota la clave
  (quien sale no puede elegir la clave nueva).
- El nombre del grupo también va cifrado.
- Los mensajes se rellenan a múltiplos de 64 bytes para ocultar su largo.
- **Código de seguridad**: 60 cifras para comparar en persona. La app
  guarda la huella de la clave de cada contacto la primera vez y avisa si
  cambia.

### Límites conocidos

- No hay *forward secrecy* por mensaje como en Signal: si alguien roba el
  teléfono desbloqueado puede leer el historial de las épocas en las que
  la usuaria estuvo. Rotar la clave de un grupo (`rotar_clave`) limita el
  daño hacia adelante.
- El servidor sabe quién habla con quién y cuándo (metadatos), aunque no
  el contenido.
- Dentro de un grupo, cualquier integrante tiene la clave de la época; la
  remitente la fija el servidor (RLS obliga a `de = auth.uid()`) y va en
  los datos asociados, pero no hay firma por mensaje.

## Servidor (Supabase)

- Las tablas solo se leen con RLS; los cambios de contactos, grupos y
  bloqueos pasan por funciones `security definer` que validan permisos:
  `enviar_solicitud`, `responder_solicitud`, `bloquear`, `reportar`,
  `crear_conversacion`, `agregar_integrantes`, `quitar_integrante`,
  `salir_de_grupo`, `rotar_clave`, etc.
- Solo se puede invitar a contactos aceptados, y en un chat directo nadie
  puede escribir si una bloqueó a la otra.
- Si alguien te bloqueó, no te aparece al buscarla y tus solicitudes
  parecen enviadas, pero no le llegan (no se revela el bloqueo).
- **Reportes**: los chats están cifrados, así que el equipo solo ve los
  mensajes que la usuaria decide compartir al reportar. Los reportes se
  revisan en el panel de Supabase (tabla `reportes`); la app no puede
  leerlos.
- **Tiempo real**: la app escucha `mensajes` (INSERT) y su propia fila de
  `avisos`. Realtime envía los DELETE a todas las suscripciones sin aplicar
  RLS, así que las tablas de contactos, solicitudes e integrantes no están
  en la publicación: cada cambio toca la fila de `avisos` de las afectadas.

## Pruebas

- `cd rust && cargo test mensajeria`: 6 pruebas del cifrado.
- `cd rust && cargo build --release && cd .. && flutter test`: incluye la
  prueba del puente Dart ↔ Rust (`test/mensajeria_puente_test.dart`).
- Contra el proyecto real (9 de diciembre de 2026), con 3 cuentas de prueba
  ya borradas:

| Prueba | Resultado |
|---|---|
| Crear usuario repetido / con mayúsculas | 409 / 400 |
| Buscar por usuario exacto / parcial | 1 resultado / 0 |
| Ver perfiles sin relación | 0 |
| Solicitud, aceptar, aceptación automática si ambas se envían | OK |
| Crear chat directo; leer como integrante / como extraña | 1 / 0 mensajes |
| Escribir como extraña, o haciéndose pasar por otra | rechazado (RLS) |
| Crear grupo con claves que no coinciden con las integrantes | rechazado |
| Quitar personas sin ser administradora | rechazado |
| Salir del grupo: escribir sin rotar / tras rotar | rechazado / OK |
| Rotar con una época equivocada | "La conversación cambió" |
| Entrar de nuevo al grupo: ver mensajes anteriores | 0 |
| Bloquear: escribir, buscar, enviar solicitud | rechazado / 0 / no llega |
| Reportar; leer la tabla de reportes desde la app | OK / sin permiso |
| Sin sesión: llamar funciones o leer mensajes | 401 |
| Tiempo real: mensaje del grupo / chat privado ajeno / avisos ajenos | llega / no llega / no llega |
| Marcar leído: integrante / extraña / volver a un id anterior | OK / rechazado / no retrocede |
| Leído en tiempo real: la otra persona / una extraña | llega en ~370 ms / no llega |
| Leer `lecturas` como extraña | 0 filas |
| `estado_mensajeria` con los 5 últimos mensajes y lecturas | OK, ~280 ms |

## Velocidad

El proyecto está en **East US (Ohio)**: desde Chile cada viaje al servidor
tarda unos 220–300 ms. Por eso la app hace lo mínimo de viajes:

- `estado_mensajeria()` trae identidad, contactos, solicitudes, bloqueos,
  chats, claves y perfiles en **una** llamada (~250 ms).
- Abrir un chat que ya está en la lista no pregunta al servidor.
- Las solicitudes y aceptaciones llegan a los dos teléfonos en menos de
  1 s por tiempo real. Si el canal se corta, la app se reconecta sola
  (2, 4, 8… hasta 60 s), consulta cada 15 s mientras tanto y se pone al
  día al volver a primer plano.
- Crear y recuperar la cuenta hacen dos derivaciones Argon2id; ahora corren
  a la vez.

Para bajar a ~40 ms por viaje habría que crear el proyecto en **South
America (São Paulo)** y mover los datos.

## Pendiente

- Probar en dos teléfonos reales.
- Notificaciones push (hoy los mensajes llegan con la app abierta).
- Revisar reportes: por ahora en el panel de Supabase.
