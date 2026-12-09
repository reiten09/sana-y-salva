# Instalar Supabase (paso a paso)

Proyecto: `https://woldfwvcgithvzlfsvac.supabase.co`. La URL y la llave
publicable ya están en `lib/servicios/config_supabase.dart`.

Todo se hace desde el panel de [supabase.com](https://supabase.com/dashboard), sin instalar nada.

## 1. Crear las tablas

1. En el menú izquierdo abre **SQL Editor** y toca **New query**.
2. Pega todo el contenido de `supabase/migrations/20261209000000_cuentas.sql`.
3. Toca **Run**. Debe decir *Success. No rows returned*.
4. En **Table Editor** deben aparecer `cuentas` e `intentos_recuperacion`,
   ambas con el candado de RLS activado.

## 2. Crear las dos funciones

Repite esto dos veces, una por función:

| Nombre (exacto) | Código |
|---|---|
| `crear-cuenta` | `supabase/functions/crear-cuenta/index.ts` |
| `recuperar-cuenta` | `supabase/functions/recuperar-cuenta/index.ts` |

1. Abre **Edge Functions** → **Deploy a new function** → **Via Editor**.
2. Escribe el nombre de la tabla de arriba.
3. Borra el código de ejemplo y pega el código de la función.
4. Toca **Deploy function**.
5. Entra a la función → **Details** (o *Settings*) y **apaga
   "Verify JWT with legacy secret" / "Enforce JWT verification"**. Estas
   funciones se usan antes de iniciar sesión.

Las funciones leen solas `SUPABASE_URL` y `SUPABASE_SERVICE_ROLE_KEY`: no hay
que configurar secretos.

## 3. Ajustar la autenticación

En **Authentication** → **Sign In / Providers**:

- **Allow new users to sign up**: apagado. Las cuentas solo se crean desde
  `crear-cuenta`, que valida los datos.
- **Email** → **Confirm email**: apagado.

## 4. Mensajería

En **SQL Editor** ejecuta, en orden, cada archivo (pega todo y toca
**Run**; si avisa de operaciones destructivas, confirma con **Run query**):

1. `supabase/migrations/20261209010000_mensajeria.sql`
2. `supabase/migrations/20261209020000_avisos_tiempo_real.sql`
3. `supabase/migrations/20261209030000_conversaciones_huerfanas.sql`
4. `supabase/migrations/20261209040000_estado_mensajeria.sql`
5. `supabase/migrations/20261209060000_lecturas_y_vista_previa.sql`

Ya están instalados en `woldfwvcgithvzlfsvac` (ver `docs/mensajeria.md`).
Los reportes se revisan en **Table Editor → reportes**.

## 5. Audios de evidencia

Para que «Enviar a mis contactos de confianza» funcione en la pantalla
Evidencia, ejecuta en **SQL Editor**
`supabase/migrations/20261209070000_evidencia_storage.sql`. Crea el bucket
privado `evidencia` (máx. 50 MB, solo audio) con políticas para que cada
usuaria solo use su propia carpeta. La app sube el audio y manda por SMS un
enlace firmado que vence en 7 días, junto con la huella SHA-256.

Sin este paso, la app avisa que no pudo crear el enlace y ofrece mandar el
archivo por WhatsApp.

## 6. Sugerencias

Para que la pantalla **Sugerencias** (menú de la cuenta, arriba a la derecha)
funcione, ejecuta en **SQL Editor**
`supabase/migrations/20261209093000_sugerencias.sql`.

- Las sugerencias se leen en **Table Editor → sugerencias**. La columna
  `estado` (`nueva`, `leida`, `en_curso`, `hecha`, `descartada`) y
  `nota_interna` son para tu seguimiento.
- `autora` vacía = anónima. Para ver el usuario de las firmadas:
  `select s.*, c.usuario from sugerencias s left join cuentas c on c.id = s.autora order by s.creada_en desc;`
- Nadie puede leerlas, editarlas ni borrarlas desde la app: solo se insertan
  con la función `enviar_sugerencia`, que valida el texto y limita los envíos
  (3 cada 10 min y 10 al día por persona o IP; 300 anónimas al día en total).
  La IP no se guarda, solo un hash con sal que se borra a los 2 días.
- No crees vistas sobre esta tabla: una vista en `public` la expondría por la API.

## 7. Notificaciones push

Mensajes, solicitudes y alertas SOS con la app cerrada. Requiere un proyecto
de Firebase. Sigue `docs/notificaciones_push.md`.

## Qué NO hacer

- No pongas la llave `service_role` (o `sb_secret_…`) en la app ni la compartas.
- No apagues RLS en ninguna tabla.

## Estado (9 de diciembre de 2026)

Instalado y probado en el proyecto `woldfwvcgithvzlfsvac` con una cuenta de
prueba (ya borrada):

| Prueba | Resultado |
|---|---|
| Crear cuenta | 201 |
| Crear el mismo usuario otra vez | 409 "Ese usuario ya existe" |
| Entrar con la clave de acceso / con una equivocada | 200 / 400 |
| Leer su propia fila (RLS) | 200, datos correctos |
| Cambiar el hash del verificador desde la app | 403 (prohibido) |
| Recuperar con palabras equivocadas | 401 |
| Recuperar con las palabras correctas + contraseña nueva | 200; la vieja deja de servir y la nueva entra |
| 6.º intento fallido seguido | 429 (bloqueado) |
