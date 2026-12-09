# Seguridad de Sana y Salva

Revisión del 9 de diciembre de 2026 sobre la rama `prueba/apk-combinada`.
Todo se probó contra el propio proyecto, sin tocar el servidor real.

## Qué se encontró y qué se arregló

| Prioridad | Problema | Arreglo |
|---|---|---|
| **Grave** | Cualquier persona con cuenta podía llamar directo a funciones internas de la mensajería (`terminar_rotacion`, `guardar_claves`). Así, alguien ajeno a un grupo, o que salió de él, podía elegir la clave del grupo, cambiarle el nombre o dejarlo sin poder rotar la clave nunca más. Supabase da permiso de ejecución a `authenticated` por defecto y la migración solo lo quitó a `anon`. | `20261209100000_seguridad.sql` quita el permiso. Probado: el ataque funcionaba antes y ahora falla. |
| Alta | `son_contactos`, `hay_bloqueo`, `es_admin` y `es_miembro` respondían por cualquier par de personas: se podía averiguar quién es contacto de quién o quién bloqueó a quién. | Ya no se pueden llamar, y `es_miembro` solo responde por una misma. |
| Media | Las posiciones de un trayecto quedaban guardadas en el servidor después de "Llegué bien". | Se borran al terminar; los trayectos viejos de todas se limpian solos. |
| Media | Un audio de evidencia se podía reemplazar (también con una sesión robada) y no había tope de archivos. | Sin reemplazo (la app ya no usa `upsert`) y tope de 200 audios por usuaria. |
| Media | Las funciones `crear-cuenta` y `recuperar-cuenta` no tenían límite por IP ni tope de largo. | 20 cuentas/hora y 30 intentos de recuperación/hora por IP (la IP se guarda como huella SHA-256). |
| Media | Un enlace `sanaysalva://app/sos` lo puede abrir cualquier página o app. Con la cuenta atrás en 0, el SOS salía sin poder cancelarlo. | Desde un enlace siempre hay al menos 5 s para cancelar. |
| Media | Android copiaba los datos de la app en los respaldos de Google. | `allowBackup="false"` y reglas que excluyen todo. |
| Media | Se podía sacar captura de pantalla de las 6 palabras (quedan en la galería y en la nube). | Pantallas de palabras con `FLAG_SECURE`. |
| Baja | Las tablas tenían `TRUNCATE` para `anon` y `authenticated` (no respeta RLS). | Quitado. |
| Baja | Sin configuración de red explícita. | Solo HTTPS y solo certificados del sistema (no los que instala una app espía). |
| Baja | Página del mapa sin CSP. | CSP estricta y `no-referrer`. |

## Lo que ya estaba bien

- Cifrado: Argon2id (64 MiB), ChaCha20-Poly1305 / XChaCha20 con datos
  asociados, X25519 con clave efímera y HKDF, claves borradas de memoria.
- Ningún secreto en el código ni en el historial de git; solo la llave
  publicable de Supabase, que es pública por diseño.
- Ningún `print` de datos sensibles.
- RLS activado en todas las tablas; tokens de trayecto de 192 bits; bucket
  de evidencia privado con enlaces que vencen.
- Dependencias: `cargo audit` sin alertas; paquetes de Dart en versiones
  recientes.
- Filtro de palabras de recuperación: conserva los índices (siguen siendo
  66 bits) y las cuentas antiguas se recuperan igual.
- Sugerencias: tabla sin lectura desde la app, límite de envíos e IP con
  hash y sal.

## Pendiente (no se puede arreglar desde el código)

- El APK de release se firma con la llave de depuración. Antes de publicar
  hay que crear una llave propia (y guardarla bien: sin ella no se puede
  actualizar la app).
- En el panel de Supabase: Auth → Rate Limits, revisar que el inicio de
  sesión tenga límite (lo trae por defecto).

## Cómo correr las pruebas de seguridad

```sh
createdb prueba
psql -d prueba -f supabase/pruebas/entorno_supabase.sql
for f in supabase/migrations/*.sql; do psql -d prueba -f "$f"; done
psql -d prueba -v ON_ERROR_STOP=1 -f supabase/pruebas/pruebas_seguridad.sql
```

Termina con `OK: todas las pruebas de seguridad pasaron` o con un
`FALLO: …` que dice qué se permitió. Incluye un inventario: si una
migración nueva deja una función abierta a `anon` o una tabla sin RLS, la
prueba falla.
