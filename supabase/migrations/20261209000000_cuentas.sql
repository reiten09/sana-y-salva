-- Cuentas sin correo: usuario + contraseña + 6 palabras de recuperación.
--
-- La contraseña y las palabras nunca llegan al servidor. El teléfono deriva
-- con Argon2id (núcleo Rust, rust/src/api/cuentas.rs):
--   * una "clave de acceso" que Supabase Auth usa como contraseña, y
--   * un verificador de las palabras, del que aquí solo se guarda el SHA-256.
-- La clave de cuenta se guarda cifrada (con la contraseña y con las palabras);
-- el servidor no puede abrirla.
--
-- Supabase Auth exige un correo, así que cada usuario recibe uno sintético
-- `<usuario>@usuarios.app-segura.invalid` (.invalid es un dominio reservado:
-- nunca recibe correo). No hay ningún dato real de la usuaria.

create table public.cuentas (
  id uuid primary key references auth.users (id) on delete cascade,
  usuario text not null unique check (usuario ~ '^[a-z0-9._-]{3,32}$'),
  version integer not null default 1,
  -- base64
  clave_envuelta_contrasena text not null,
  clave_envuelta_palabras text not null,
  hash_verificador_palabras text not null,
  creada_en timestamptz not null default now()
);

alter table public.cuentas enable row level security;

-- Cada usuaria solo ve su propia fila.
create policy "leer su cuenta" on public.cuentas
  for select to authenticated
  using ((select auth.uid()) = id);

-- Y solo puede cambiar la clave envuelta con la contraseña (al cambiarla).
-- Las filas se crean desde la función crear-cuenta, con la llave de servicio.
create policy "cambiar su contraseña" on public.cuentas
  for update to authenticated
  using ((select auth.uid()) = id)
  with check ((select auth.uid()) = id);

revoke insert, update, delete on public.cuentas from anon, authenticated;
grant update (clave_envuelta_contrasena) on public.cuentas to authenticated;

-- Límite de intentos de recuperación por usuario. Solo lo usa la función
-- recuperar-cuenta (llave de servicio); sin políticas, nadie más lo ve.
create table public.intentos_recuperacion (
  usuario text primary key,
  fallos integer not null default 0,
  bloqueada_hasta timestamptz,
  actualizado timestamptz not null default now()
);

alter table public.intentos_recuperacion enable row level security;
revoke all on public.intentos_recuperacion from anon, authenticated;

-- Suma un fallo. Desde el 5.º, bloquea 1, 2, 4, 8… minutos (máx. 24 h).
-- Con 66 bits en las palabras, esto deja al atacante en línea sin opciones.
create function public.registrar_fallo_recuperacion (p_usuario text)
returns timestamptz
language sql
security definer
set search_path = ''
as $$
  insert into public.intentos_recuperacion as i (usuario, fallos)
  values (p_usuario, 1)
  on conflict (usuario) do update set
    fallos = i.fallos + 1,
    bloqueada_hasta = case
      when i.fallos + 1 >= 5 then now() + least(
        interval '24 hours',
        interval '1 minute' * power(2, i.fallos + 1 - 5)
      )
    end,
    actualizado = now()
  returning bloqueada_hasta;
$$;

revoke execute on function public.registrar_fallo_recuperacion (text)
  from public, anon, authenticated;
