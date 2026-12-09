-- Sugerencias: las personas mandan ideas o problemas para mejorar la app.
--
-- Seguridad y privacidad:
--   * Nadie puede leer las sugerencias desde la app: la tabla tiene RLS
--     activado, sin políticas, y se le quitan todos los permisos a anon y
--     authenticated. Solo la dueña del proyecto las ve en el panel de
--     Supabase (Table Editor -> sugerencias), que usa el rol postgres.
--   * La única forma de escribir es la función enviar_sugerencia(), que
--     valida todo y solo inserta. No se puede editar ni borrar nada.
--   * Anónima: la app manda la sugerencia SIN sesión, así que el servidor no
--     sabe quién es (autora queda vacía). Si la persona elige firmarla, se
--     guarda su id de cuenta.
--   * Límite de envíos: 3 cada 10 minutos y 10 al día por cuenta (o por IP
--     si es anónima), y como máximo 300 anónimas al día en total. La IP no
--     se guarda: solo un hash con sal secreta, que se borra a los 2 días.
--   * No hay ninguna vista pública (una vista expondría los datos por la API).

create table public.sugerencias (
  id uuid primary key default gen_random_uuid(),
  creada_en timestamptz not null default now(),
  categoria text not null
    check (categoria in ('idea', 'problema', 'diseno', 'seguridad', 'otro')),
  texto text not null check (char_length(texto) between 10 and 2000),
  valoracion smallint check (valoracion between 1 and 5),
  version_app text check (char_length(version_app) <= 40),
  dispositivo text check (char_length(dispositivo) <= 120),
  -- null = anónima.
  autora uuid references public.cuentas (id) on delete set null,
  -- Para que la dueña lleve el seguimiento desde el panel.
  estado text not null default 'nueva'
    check (estado in ('nueva', 'leida', 'en_curso', 'hecha', 'descartada')),
  nota_interna text
);
create index on public.sugerencias (creada_en desc);

-- Registro de envíos para el límite. Solo hashes, sin texto ni IP.
create table public.sugerencias_envios (
  clave text not null,
  anonima boolean not null,
  enviado_en timestamptz not null default now()
);
create index on public.sugerencias_envios (clave, enviado_en);
create index on public.sugerencias_envios (enviado_en);

-- Sal secreta para los hashes (se crea una sola vez).
create table public.sugerencias_sal (
  unica boolean primary key default true check (unica),
  sal bytea not null default extensions.gen_random_bytes(32)
);
insert into public.sugerencias_sal default values;

alter table public.sugerencias enable row level security;
alter table public.sugerencias_envios enable row level security;
alter table public.sugerencias_sal enable row level security;
revoke all on public.sugerencias from anon, authenticated;
revoke all on public.sugerencias_envios from anon, authenticated;
revoke all on public.sugerencias_sal from anon, authenticated;

create or replace function public.enviar_sugerencia(
  p_categoria text,
  p_texto text,
  p_valoracion int default null,
  p_version_app text default null,
  p_dispositivo text default null
) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_yo uuid := auth.uid();
  v_texto text := btrim(coalesce(p_texto, ''));
  v_cabeceras json;
  v_origen text;
  v_clave text;
begin
  if p_categoria is null
     or p_categoria not in ('idea', 'problema', 'diseno', 'seguridad', 'otro') then
    raise exception 'Elige un tipo de sugerencia.' using errcode = 'P0001';
  end if;
  if char_length(v_texto) < 10 then
    raise exception 'Cuéntanos un poco más (al menos 10 letras).' using errcode = 'P0001';
  end if;
  if char_length(v_texto) > 2000 then
    raise exception 'El texto es muy largo (máximo 2000 caracteres).' using errcode = 'P0001';
  end if;
  if p_valoracion is not null and p_valoracion not between 1 and 5 then
    raise exception 'La valoración va de 1 a 5.' using errcode = 'P0001';
  end if;

  -- Quién manda, para el límite: la cuenta, o la IP si es anónima.
  -- cf-connecting-ip la pone Cloudflare y no se puede falsear desde el
  -- teléfono (x-forwarded-for sí).
  if v_yo is not null then
    v_origen := 'cuenta:' || v_yo::text;
  else
    begin
      v_cabeceras := nullif(current_setting('request.headers', true), '')::json;
    exception when others then
      v_cabeceras := null;
    end;
    v_origen := 'ip:' || coalesce(
      v_cabeceras ->> 'cf-connecting-ip',
      v_cabeceras ->> 'x-real-ip',
      'desconocida');
  end if;
  v_clave := encode(extensions.digest(
    convert_to(v_origen, 'UTF8') || (select s.sal from public.sugerencias_sal s),
    'sha256'), 'hex');

  -- Evita que dos envíos simultáneos se salten el límite.
  perform pg_advisory_xact_lock(hashtextextended(v_clave, 0));

  delete from public.sugerencias_envios e
   where e.enviado_en < now() - interval '2 days';

  if (select count(*) from public.sugerencias_envios e
       where e.clave = v_clave and e.enviado_en > now() - interval '10 minutes') >= 3
     or (select count(*) from public.sugerencias_envios e
       where e.clave = v_clave and e.enviado_en > now() - interval '1 day') >= 10 then
    raise exception 'Ya enviaste varias sugerencias. Prueba de nuevo más tarde.'
      using errcode = 'P0001';
  end if;
  if v_yo is null and (select count(*) from public.sugerencias_envios e
       where e.anonima and e.enviado_en > now() - interval '1 day') >= 300 then
    raise exception 'Recibimos muchas sugerencias hoy. Prueba de nuevo mañana.'
      using errcode = 'P0001';
  end if;

  insert into public.sugerencias_envios (clave, anonima)
  values (v_clave, v_yo is null);

  insert into public.sugerencias
    (categoria, texto, valoracion, version_app, dispositivo, autora)
  values (
    p_categoria,
    v_texto,
    p_valoracion,
    nullif(left(btrim(p_version_app), 40), ''),
    nullif(left(btrim(p_dispositivo), 120), ''),
    v_yo
  );
end $$;

revoke all on function public.enviar_sugerencia(text, text, int, text, text) from public;
grant execute on function public.enviar_sugerencia(text, text, int, text, text)
  to anon, authenticated;
