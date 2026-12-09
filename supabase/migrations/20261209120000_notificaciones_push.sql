-- Notificaciones push (Firebase Cloud Messaging; en iPhone, APNs a través
-- de FCM).
--
-- Antes, los mensajes, las solicitudes de contacto y las alertas SOS dentro
-- de la app solo llegaban con la app abierta (Supabase Realtime). Ahora,
-- cuando pasa algo, la base de datos llama a la Edge Function `enviar-push`,
-- que manda una notificación a los teléfonos de las destinatarias.
--
-- Privacidad:
--   * Los mensajes están cifrados de extremo a extremo y el servidor no los
--     puede leer, así que la notificación dice solo "Tienes un mensaje
--     nuevo". Tampoco lleva el nombre de quien escribe: la notificación se
--     ve en la pantalla bloqueada, y la app tiene su propio bloqueo con
--     huella. El contenido se ve al abrir la app.
--   * El teléfono marca cada mensaje con `aviso`: 'normal', 'silencioso'
--     (reacciones: no notifican) o 'sos' (alerta SOS: notificación urgente,
--     canal y sonido propios). Es lo único que el servidor sabe del mensaje.
--     Para que nadie use 'sos' para molestar, pasado un tope se baja a
--     'normal' (el mensaje se entrega igual).
--   * Los tokens de los teléfonos (tabla `dispositivos`) solo los ve su
--     dueña y se registran con funciones que validan los datos.
--
-- Requisitos (ver docs/notificaciones_push.md):
--   * Extensiones pg_net (llamar a la función) y supabase_vault (guardar el
--     secreto compartido con la función). Las dos vienen en Supabase.
--   * El secreto `push_secreto` en Vault. Esta migración lo crea si falta.
--     Mientras la función no esté instalada, las llamadas fallan sin afectar
--     a nada: guardar un mensaje NUNCA depende de la notificación.
--
-- Se puede ejecutar más de una vez.

-- (El "if" es solo para las pruebas en un Postgres local, que no las trae;
-- ahí las imita supabase/pruebas/entorno_supabase.sql.)
do $$
begin
  if exists (select 1 from pg_available_extensions where name = 'pg_net') then
    create extension if not exists pg_net;
  end if;
  if exists (select 1 from pg_available_extensions where name = 'supabase_vault') then
    create extension if not exists supabase_vault;
  end if;
end $$;

-- ------------------------------------------------------------ dispositivos

create table if not exists public.dispositivos (
  -- Token de FCM: identifica la instalación de la app en un teléfono.
  token text primary key check (length(token) between 20 and 4096),
  usuaria uuid not null references public.cuentas (id) on delete cascade,
  plataforma text not null check (plataforma in ('android', 'ios')),
  creado_en timestamptz not null default now(),
  actualizado_en timestamptz not null default now()
);
create index if not exists dispositivos_usuaria on public.dispositivos (usuaria);

alter table public.dispositivos enable row level security;
revoke all on public.dispositivos from public, anon, authenticated;

drop policy if exists "ver sus dispositivos" on public.dispositivos;
create policy "ver sus dispositivos" on public.dispositivos
  for select to authenticated using ((select auth.uid()) = usuaria);
grant select on public.dispositivos to authenticated;

-- Guarda (o renueva) el token de este teléfono para la cuenta que inició
-- sesión. Si el teléfono estaba con otra cuenta, el token pasa a esta: así
-- la cuenta anterior deja de recibir avisos en un teléfono que ya no usa.
create or replace function public.registrar_dispositivo (p_token text, p_plataforma text)
returns void language plpgsql security definer set search_path = '' as $$
declare yo uuid := auth.uid();
begin
  if yo is null then raise exception 'Inicia sesión' using errcode = '42501'; end if;
  if p_token is null or length(p_token) not between 20 and 4096
     or p_token !~ '^[A-Za-z0-9_:\-]+$' then
    raise exception 'Token inválido' using errcode = '22023';
  end if;
  if p_plataforma not in ('android', 'ios') then
    raise exception 'Plataforma inválida' using errcode = '22023';
  end if;
  insert into public.dispositivos (token, usuaria, plataforma)
  values (p_token, yo, p_plataforma)
  on conflict (token) do update
    set usuaria = excluded.usuaria,
        plataforma = excluded.plataforma,
        actualizado_en = now();
  -- Hasta 10 teléfonos por cuenta: se olvidan los que llevan más tiempo
  -- sin renovar su token.
  delete from public.dispositivos
  where usuaria = yo and token in (
    select token from public.dispositivos where usuaria = yo
    order by actualizado_en desc offset 10);
end;
$$;

-- Al cerrar sesión en un teléfono: deja de recibir avisos en él.
create or replace function public.quitar_dispositivo (p_token text)
returns void language sql security definer set search_path = '' as $$
  delete from public.dispositivos
  where token = p_token and usuaria = (select auth.uid());
$$;

-- ------------------------------------------------------------ mensajes.aviso

alter table public.mensajes
  add column if not exists aviso text not null default 'normal'
  check (aviso in ('normal', 'silencioso', 'sos'));

grant insert (conversacion, epoca, cifrado, aviso) on public.mensajes to authenticated;

-- Una alerta SOS va a cada contacto por separado, así que una usuaria con
-- muchos contactos manda varias seguidas. Pasadas 60 en 10 minutos, las
-- siguientes se notifican como mensaje normal.
create or replace function public.limitar_aviso_sos ()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.aviso = 'sos' and (
    select count(*) from public.mensajes
    where de = new.de and aviso = 'sos'
      and creado_en > now() - interval '10 minutes'
  ) >= 60 then
    new.aviso := 'normal';
  end if;
  return new;
end;
$$;
drop trigger if exists limitar_aviso_sos on public.mensajes;
create trigger limitar_aviso_sos before insert on public.mensajes
  for each row execute function public.limitar_aviso_sos();

-- ------------------------------------------------------------ envío

-- Pide a la Edge Function que notifique a estas usuarias. No espera la
-- respuesta (pg_net la manda después de confirmar la transacción) y nunca
-- lanza un error: si algo falla, el mensaje se guarda igual.
create or replace function public.pedir_push (p_tipo text, p_usuarias uuid[], p_ref text)
returns void language plpgsql security definer set search_path = '' as $$
declare
  secreto text;
begin
  if p_usuarias is null or cardinality(p_usuarias) = 0 then return; end if;
  select decrypted_secret into secreto from vault.decrypted_secrets
    where name = 'push_secreto' limit 1;
  if secreto is null then return; end if;
  perform net.http_post(
    url := 'https://woldfwvcgithvzlfsvac.supabase.co/functions/v1/enviar-push',
    body := jsonb_build_object('tipo', p_tipo, 'usuarias', to_jsonb(p_usuarias), 'ref', p_ref),
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'x-push-secreto', secreto),
    timeout_milliseconds := 8000
  );
exception when others then
  raise warning 'pedir_push: %', sqlerrm;
end;
$$;

-- Mensaje nuevo: a las demás integrantes que tengan teléfono registrado y
-- no hayan bloqueado a quien escribe.
create or replace function public.push_mensaje ()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.aviso = 'silencioso' then return null; end if;
  perform public.pedir_push(
    case when new.aviso = 'sos' then 'sos' else 'mensaje' end,
    array(
      select m.usuaria from public.miembros m
      where m.conversacion = new.conversacion
        and m.usuaria <> new.de
        and not exists (select 1 from public.bloqueos b
                        where b.usuaria = m.usuaria and b.bloqueada = new.de)
        and exists (select 1 from public.dispositivos d where d.usuaria = m.usuaria)
    ),
    -- La conversación (un uuid opaco) agrupa las notificaciones del mismo
    -- chat y abre ese chat al tocarla. El id distingue cada alerta SOS.
    new.conversacion::text || ':' || new.id::text
  );
  return null;
end;
$$;
drop trigger if exists push_mensaje on public.mensajes;
create trigger push_mensaje after insert on public.mensajes
  for each row execute function public.push_mensaje();

-- Solicitud de contacto nueva.
create or replace function public.push_solicitud ()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if exists (select 1 from public.dispositivos d where d.usuaria = new.para) then
    perform public.pedir_push('solicitud', array[new.para], null);
  end if;
  return null;
end;
$$;
drop trigger if exists push_solicitud on public.solicitudes;
create trigger push_solicitud after insert on public.solicitudes
  for each row execute function public.push_solicitud();

-- ------------------------------------------------------------ secreto

-- Secreto compartido entre la base de datos y la función: así nadie más
-- puede pedirle a `enviar-push` que mande notificaciones. Se crea una sola
-- vez; para verlo (y copiarlo a la función):
--   select decrypted_secret from vault.decrypted_secrets where name = 'push_secreto';
do $$
begin
  if not exists (select 1 from vault.secrets where name = 'push_secreto') then
    perform vault.create_secret(
      replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', ''),
      'push_secreto',
      'Secreto compartido con la Edge Function enviar-push');
  end if;
end $$;

-- ------------------------------------------------------------ permisos

-- En Supabase toda función nueva de public queda ejecutable por
-- `authenticated`: se cierra explícitamente lo interno.
revoke execute on function public.pedir_push(text, uuid[], text) from public, anon, authenticated;
revoke execute on function public.push_mensaje() from public, anon, authenticated;
revoke execute on function public.push_solicitud() from public, anon, authenticated;
revoke execute on function public.limitar_aviso_sos() from public, anon, authenticated;
revoke execute on function public.registrar_dispositivo(text, text) from public, anon;
revoke execute on function public.quitar_dispositivo(text) from public, anon;
grant execute on function public.registrar_dispositivo(text, text) to authenticated;
grant execute on function public.quitar_dispositivo(text) to authenticated;
grant select, delete on public.dispositivos to service_role;
