-- Refuerzo de seguridad (revisión del 9 de diciembre de 2026).
--
-- Se puede ejecutar más de una vez sin problema.
--
-- 1. GRAVE. En Supabase, toda función nueva del esquema public queda
--    ejecutable por el rol `authenticated` (privilegios por defecto). La
--    migración de mensajería revocó a `public` y `anon`, pero no a
--    `authenticated`, así que cualquier persona con cuenta podía llamar
--    directo a funciones internas que no revisan permisos:
--      * terminar_rotacion / guardar_claves: una persona AJENA al grupo (o
--        alguien que salió de él) podía elegir la clave de la época
--        siguiente, cambiar el nombre y la época, o meter claves de una
--        época futura para que el grupo no pudiera volver a rotar.
--      * son_contactos / hay_bloqueo / es_admin: revelaban quién es
--        contacto de quién y quién bloqueó a quién, entre dos personas
--        cualesquiera.
--    Probado con supabase/pruebas/pruebas_seguridad.sql.
-- 2. Las tablas tenían TRUNCATE, TRIGGER y REFERENCES para anon y
--    authenticated (TRUNCATE no respeta RLS). Se quitan.
-- 3. es_miembro solo responde por la propia usuaria (antes servía para
--    averiguar si otra persona está en una conversación).
-- 4. Trayectos: las posiciones se borran al tocar "Llegué bien" y las de
--    trayectos vencidos se limpian solas. Antes quedaban en el servidor.
-- 5. Evidencia: un audio subido ya no se puede reemplazar (ni con la sesión
--    robada). Y hay un tope de 200 audios por usuaria para que nadie llene
--    el almacenamiento.
-- 6. Límite de intentos por IP para las funciones crear-cuenta y
--    recuperar-cuenta (la IP se guarda como huella SHA-256, no en claro).
-- 7. Topes de largo en las columnas de `cuentas`.

-- ------------------------------------------------------------ 1. funciones internas

do $$
declare f text;
begin
  foreach f in array array[
    'guardar_claves(uuid,integer,jsonb)', 'preparar_rotacion(uuid,integer)',
    'terminar_rotacion(uuid,integer,jsonb,text)', 'hay_bloqueo(uuid,uuid)',
    'son_contactos(uuid,uuid)', 'es_admin(uuid)', 'tocar_conversacion()'
  ] loop
    execute format(
      'revoke execute on function public.%s from public, anon, authenticated', f);
  end loop;
end $$;

-- ------------------------------------------------------------ 2. tablas

do $$
declare t text;
begin
  for t in select c.relname from pg_class c
           where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'p', 'v', 'm')
  loop
    execute format(
      'revoke truncate, trigger, references on public.%I from public, anon, authenticated', t);
  end loop;
end $$;

-- ------------------------------------------------------------ 3. es_miembro

-- Todas las llamadas usan la propia usuaria (en las políticas RLS y dentro
-- de las funciones). Con otra persona responde siempre "no".
create or replace function public.es_miembro (p_conversacion uuid, p_usuaria uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select p_usuaria = (select auth.uid()) and exists (
    select 1 from public.miembros
    where conversacion = p_conversacion and usuaria = p_usuaria
  );
$$;

-- ------------------------------------------------------------ 4. trayectos

create index if not exists trayectos_compartidos_vence_en
  on public.trayectos_compartidos (vence_en);

create or replace function public.terminar_trayecto(p_trayecto uuid)
returns void
language plpgsql security definer set search_path = '' as $$
begin
  update public.trayectos_compartidos t
     set terminado_en = coalesce(t.terminado_en, now())
   where t.id = p_trayecto and t.duena = auth.uid();
  if found then
    -- La página ya no muestra posiciones de un trayecto terminado: no hay
    -- por qué guardarlas.
    delete from public.trayecto_puntos p where p.trayecto = p_trayecto;
  end if;
end $$;

-- Borra los trayectos (y sus posiciones) de TODAS las usuarias que
-- terminaron o vencieron hace más de un día. Se llama al iniciar un
-- trayecto, así la limpieza no depende de que cada usuaria vuelva a usarlo.
create or replace function public.limpiar_trayectos_viejos()
returns void
language sql security definer set search_path = '' as $$
  delete from public.trayectos_compartidos t
   where t.vence_en < now() - interval '1 day'
      or t.terminado_en < now() - interval '1 day';
$$;
revoke execute on function public.limpiar_trayectos_viejos() from public, anon, authenticated;

create or replace function public.iniciar_trayecto(p_nombre text, p_horas int default 8)
returns table (id uuid, token text, vence_en timestamptz)
language plpgsql security definer set search_path = '' as $$
declare
  v_yo uuid := auth.uid();
begin
  if v_yo is null then
    raise exception 'Debes iniciar sesión' using errcode = '28000';
  end if;
  perform public.limpiar_trayectos_viejos();
  -- Termina cualquier trayecto propio que siguiera activo (y borra sus
  -- posiciones).
  delete from public.trayecto_puntos p
   using public.trayectos_compartidos t
   where p.trayecto = t.id and t.duena = v_yo and t.terminado_en is null;
  update public.trayectos_compartidos t
     set terminado_en = now()
   where t.duena = v_yo and t.terminado_en is null;

  return query
  insert into public.trayectos_compartidos (duena, token, nombre, vence_en)
  values (
    v_yo,
    encode(extensions.gen_random_bytes(24), 'hex'),
    left(trim(p_nombre), 60),
    now() + make_interval(hours => least(greatest(coalesce(p_horas, 8), 1), 24))
  )
  returning trayectos_compartidos.id, trayectos_compartidos.token,
            trayectos_compartidos.vence_en;
end $$;

-- Limpieza inicial de lo que ya quedó guardado.
delete from public.trayecto_puntos p
 using public.trayectos_compartidos t
 where p.trayecto = t.id and t.terminado_en is not null;
select public.limpiar_trayectos_viejos();

revoke all on function public.iniciar_trayecto(text, int) from public, anon;
revoke all on function public.terminar_trayecto(uuid) from public, anon;
grant execute on function public.iniciar_trayecto(text, int) to authenticated;
grant execute on function public.terminar_trayecto(uuid) to authenticated;

-- ------------------------------------------------------------ 5. evidencia

-- La evidencia no se reemplaza: el nombre del archivo es su huella SHA-256 y
-- la app ya no usa "upsert". Sin política de UPDATE (ni de DELETE), un audio
-- subido queda tal cual hasta que el equipo lo borre.
drop policy if exists "evidencia: reemplazar en carpeta propia" on storage.objects;

create or replace function public.evidencia_bajo_cupo()
returns boolean language sql stable security definer set search_path = '' as $$
  select (select count(*) from storage.objects o
          where o.bucket_id = 'evidencia'
            and o.name like (select auth.uid())::text || '/%') < 200;
$$;
revoke execute on function public.evidencia_bajo_cupo() from public, anon;
grant execute on function public.evidencia_bajo_cupo() to authenticated;

drop policy if exists "evidencia: subir en carpeta propia" on storage.objects;
create policy "evidencia: subir en carpeta propia"
  on storage.objects for insert to authenticated
  with check (
    bucket_id = 'evidencia'
    and (storage.foldername(name))[1] = (select auth.uid())::text
    and public.evidencia_bajo_cupo()
  );

-- ------------------------------------------------------------ 6. límite por IP

create table if not exists public.limites_ip (
  clave text primary key,          -- "<función>:<sha256 de la IP>"
  ventana timestamptz not null,
  usos integer not null default 0
);
alter table public.limites_ip enable row level security;
revoke all on public.limites_ip from public, anon, authenticated;

-- Suma un uso en la ventana actual. `false` si ya se pasó del máximo.
create or replace function public.consumir_limite_ip (
  p_clave text, p_maximo integer, p_ventana_segundos integer
) returns boolean language plpgsql security definer set search_path = '' as $$
declare v_usos integer;
begin
  -- Limpieza ocasional de ventanas viejas.
  if random() < 0.01 then
    delete from public.limites_ip where ventana < now() - interval '1 day';
  end if;
  insert into public.limites_ip as l (clave, ventana, usos)
  values (p_clave, now(), 1)
  on conflict (clave) do update set
    ventana = case when l.ventana < now() - make_interval(secs => p_ventana_segundos)
                   then now() else l.ventana end,
    usos = case when l.ventana < now() - make_interval(secs => p_ventana_segundos)
                then 1 else l.usos + 1 end
  returning usos into v_usos;
  return v_usos <= p_maximo;
end $$;
revoke execute on function public.consumir_limite_ip(text, integer, integer)
  from public, anon, authenticated;

-- ------------------------------------------------------------ 7. cuentas

alter table public.cuentas
  drop constraint if exists cuentas_largos,
  add constraint cuentas_largos check (
    length(clave_envuelta_contrasena) <= 200
    and length(clave_envuelta_palabras) <= 200
    and length(hash_verificador_palabras) <= 100
  ) not valid;
