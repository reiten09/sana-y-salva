# Administración

La app distingue dos tipos de cuenta: **usuarias** (todas) y
**administradoras** (el equipo). El rol vive solo en el servidor, en la tabla
`administradoras`, y la app no puede escribirla. Solo se cambia desde el
editor SQL de Supabase (`supabase/admin/primera_administradora.sql`).

## Qué puede hacer una administradora

En la app: menú de la cuenta → **Administración** (solo aparece con el rol).

| Pestaña | Qué hace |
|---|---|
| Reportes | Ver reportes de abuso, cuántos reportes tiene cada cuenta, marcarlos como revisados o cerrados con una nota interna, y suspender desde ahí. |
| Sugerencias | Ver sugerencias y cambiar su estado (nueva, leída, en curso, hecha, descartada) con nota interna. |
| Cuentas | Buscar por usuario, ver reportes recibidos y suspender (1 a 90 días), bloquear (sin fecha) o reactivar. |
| Registro | Todo lo que hizo el equipo: quién, qué y cuándo. |

Cada acción queda en `registro_admin`, que nadie puede editar ni borrar
desde la API (ni con la llave de servicio). Mirar los reportes también queda
registrado, porque pueden traer mensajes compartidos por una víctima.

## Qué NO puede hacer una administradora

- **Leer mensajes.** Están cifrados de extremo a extremo y las claves solo
  existen en los teléfonos. Ninguna función de administración toca
  `mensajes`, `claves_conversacion` ni `identidades`.
- **Escuchar evidencia.** El bucket `evidencia` sigue siendo solo de cada
  usuaria.
- Ver contactos, bloqueos, trayectos ni ubicaciones de nadie.
- Saber quién mandó una sugerencia anónima (el servidor tampoco lo sabe).
- Nombrar administradoras, suspender a otra administradora o a sí misma.

En un reporte solo se ve lo que la persona que reportó eligió compartir,
ya descifrado en su propio teléfono.

## Cómo funciona una suspensión

1. La app llama a la función `admin-cuentas` con el token de la
   administradora.
2. La función comprueba el token con Supabase Auth y llama a
   `aplicar_suspension()`, que revisa el rol en la base de datos, guarda la
   suspensión y la anota en el registro.
3. La función bloquea la cuenta en Supabase Auth (`ban_duration`): no puede
   iniciar sesión ni renovar su sesión.
4. Mientras su último token siga vigente (hasta 1 hora), la base de datos ya
   le impide escribir mensajes, pedir contactos, crear chats o reportar.

El botón SOS del teléfono de una cuenta suspendida sigue funcionando: no
depende del servidor.

## Instalar

1. SQL Editor: ejecutar `supabase/migrations/20261209110000_administracion.sql`
   (después de `20261209100000_seguridad.sql`).
2. SQL Editor: ejecutar `supabase/admin/primera_administradora.sql` con tu
   usuario.
3. Edge Functions → crear `admin-cuentas` con
   `supabase/functions/admin-cuentas/index.ts`, con "Verify JWT" apagado
   (la función revisa el token por su cuenta).

## Pruebas

```sh
psql -d prueba -v ON_ERROR_STOP=1 -f supabase/pruebas/pruebas_administracion.sql
```

(después de `pruebas_seguridad.sql`; ver `docs/seguridad.md`).
