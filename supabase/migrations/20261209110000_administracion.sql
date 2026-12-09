-- Roles: usuarias normales y administradoras del equipo.
--
-- Se puede ejecutar más de una vez sin problema. Va después de
-- 20261209100000_seguridad.sql.
--
-- Quién es administradora
--   * Solo lo dice la tabla `administradoras`, en el servidor. La app no
--     puede escribirla de ninguna forma (RLS sin políticas y sin permisos
--     para anon ni authenticated). Solo se cambia desde el editor SQL de
--     Supabase (rol postgres): ver supabase/admin/primera_administradora.sql.
--   * El rol no va en el token (ni en user_metadata, que la propia usuaria
--     puede editar): cada función lo comprueba en la tabla en el momento.
--     Así quitar a una administradora tiene efecto inmediato.
--
-- Qué puede hacer una administradora (todo queda en `registro_admin`)
--   * Ver y clasificar sugerencias (estado y nota interna).
--   * Ver reportes de abuso y marcarlos como revisados o cerrados.
--   * Buscar cuentas por usuario y suspenderlas (por días), bloquearlas
--     (sin fecha de término) o reactivarlas. Esto último pasa por la función
--     admin-cuentas, que además cierra el acceso en Supabase Auth.
--
-- Qué NO puede hacer una administradora (a propósito)
--   * Leer mensajes. Están cifrados de extremo a extremo con claves que
--     solo existen en los teléfonos de las integrantes; ninguna función de
--     aquí toca `mensajes`, `claves_conversacion` ni `identidades`, y las
--     políticas RLS de esas tablas no cambian.
--   * Escuchar o descargar evidencia. El bucket `evidencia` sigue siendo
--     solo de cada usuaria; aquí no hay ninguna política nueva sobre él.
--   * Ver contactos, bloqueos, trayectos ni ubicaciones de nadie.
--   * Saber quién mandó una sugerencia anónima (el servidor no lo sabe).
--   * Suspender a otra administradora ni a sí misma, ni nombrar
--     administradoras.
--   En un reporte solo ve los mensajes que la persona que reportó eligió
--   compartir (ya descifrados en su teléfono, con su consentimiento).

-- ------------------------------------------------------------ tablas

create table if not exists public.administradoras (
  usuaria uuid primary key references public.cuentas (id) on delete cascade,
  otorgada_en timestamptz not null default now(),
  nota text check (char_length(nota) <= 200)
);

create table if not exists public.suspensiones (
  usuaria uuid primary key references public.cuentas (id) on delete cascade,
  -- 'suspendida': hasta una fecha. 'bloqueada': sin fecha de término.
  tipo text not null check (tipo in ('suspendida', 'bloqueada')),
  hasta timestamptz,
  motivo text not null check (char_length(motivo) between 3 and 500),
  por uuid references public.cuentas (id) on delete set null,
  desde timestamptz not null default now(),
  check ((tipo = 'suspendida') = (hasta is not null))
);

-- Registro de todo lo que hacen las administradoras. Solo se agrega:
-- nadie lo puede editar ni borrar desde la API (ni la llave de servicio).
create table if not exists public.registro_admin (
  id bigint generated always as identity primary key,
  creado_en timestamptz not null default now(),
  admin uuid references public.cuentas (id) on delete set null,
  -- El nombre se copia para que el registro se entienda aunque la cuenta
  -- se borre.
  admin_usuario text not null,
  accion text not null check (accion in (
    'ver_reportes', 'cambiar_reporte', 'cambiar_sugerencia',
    'suspender', 'bloquear', 'reactivar')),
  objetivo text check (char_length(objetivo) <= 120),
  detalle jsonb check (pg_column_size(detalle) <= 4096)
);
create index if not exists registro_admin_creado_en
  on public.registro_admin (creado_en desc);

alter table public.reportes
  add column if not exists nota_interna text
    check (char_length(nota_interna) <= 1000),
  add column if not exists revisado_por uuid
    references public.cuentas (id) on delete set null,
  add column if not exists revisado_en timestamptz;
create index if not exists reportes_reportada on public.reportes (reportada);
create index if not exists reportes_creado_en on public.reportes (creado_en desc);

alter table public.administradoras enable row level security;
alter table public.suspensiones enable row level security;
alter table public.registro_admin enable row level security;
revoke all on public.administradoras, public.suspensiones, public.registro_admin
  from public, anon, authenticated;
-- La función admin-cuentas usa la llave de servicio, pero tampoco necesita
-- tocar estas tablas directo: todo pasa por aplicar_suspension().
revoke all on public.administradoras, public.suspensiones, public.registro_admin
  from service_role;

create or replace function public.registro_admin_inmutable()
returns trigger language plpgsql set search_path = '' as $$
begin
  raise exception 'El registro de administración no se puede cambiar'
    using errcode = '42501';
end $$;
revoke execute on function public.registro_admin_inmutable()
  from public, anon, authenticated;
drop trigger if exists registro_admin_inmutable on public.registro_admin;
create trigger registro_admin_inmutable
  before update or delete on public.registro_admin
  for each row execute function public.registro_admin_inmutable();

-- ------------------------------------------------------------ ayudantes

-- ¿La cuenta está suspendida o bloqueada ahora?
create or replace function public.esta_suspendida(p_usuaria uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.suspensiones s
    where s.usuaria = p_usuaria and (s.hasta is null or s.hasta > now())
  );
$$;

-- ¿p_usuaria es administradora (y no está suspendida)?
create or replace function public.es_administradora(p_usuaria uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select p_usuaria is not null
    and exists (select 1 from public.administradoras a where a.usuaria = p_usuaria)
    and not public.esta_suspendida(p_usuaria);
$$;

-- Devuelve la administradora que llama, o corta con un error de permisos.
create or replace function public.exigir_administradora()
returns uuid language plpgsql stable security definer set search_path = '' as $$
declare v_yo uuid := auth.uid();
begin
  if not public.es_administradora(v_yo) then
    raise exception 'No tienes permisos de administración' using errcode = '42501';
  end if;
  return v_yo;
end $$;

create or replace function public.anotar_accion_admin(
  p_admin uuid, p_accion text, p_objetivo text, p_detalle jsonb default null
) returns void language sql security definer set search_path = '' as $$
  insert into public.registro_admin (admin, admin_usuario, accion, objetivo, detalle)
  select p_admin, c.usuario, p_accion, p_objetivo, p_detalle
  from public.cuentas c where c.id = p_admin;
$$;

-- Nadie las llama desde la app: son internas.
revoke execute on function public.esta_suspendida(uuid) from public, anon, authenticated;
revoke execute on function public.es_administradora(uuid) from public, anon, authenticated;
revoke execute on function public.exigir_administradora() from public, anon, authenticated;
revoke execute on function public.anotar_accion_admin(uuid, text, text, jsonb)
  from public, anon, authenticated, service_role;

-- ------------------------------------------------------------ cuentas suspendidas

-- Supabase Auth deja de aceptar la cuenta en cuanto la función admin-cuentas
-- la suspende, pero un token ya emitido dura hasta 1 hora. Esto corta antes
-- lo que podría usarse para seguir molestando: escribir, pedir contacto,
-- crear chats o reportar.
create or replace function public.impedir_si_suspendida()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is not null and public.esta_suspendida(auth.uid()) then
    raise exception 'Tu cuenta está suspendida' using errcode = '42501';
  end if;
  return new;
end $$;
revoke execute on function public.impedir_si_suspendida() from public, anon, authenticated;

do $$
declare t text;
begin
  foreach t in array array['mensajes', 'solicitudes', 'conversaciones', 'reportes'] loop
    execute format('drop trigger if exists impedir_si_suspendida on public.%I', t);
    execute format(
      'create trigger impedir_si_suspendida before insert on public.%I
         for each row execute function public.impedir_si_suspendida()', t);
  end loop;
end $$;

-- ------------------------------------------------------------ para la app

-- La app la usa solo para mostrar u ocultar la sección. Responde por la
-- propia usuaria, nunca por otra. La seguridad real está en cada función.
create or replace function public.soy_administradora()
returns boolean language sql stable security definer set search_path = '' as $$
  select public.es_administradora(auth.uid());
$$;

create or replace function public.admin_resumen()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.exigir_administradora();
  return jsonb_build_object(
    'sugerencias_nuevas',
      (select count(*) from public.sugerencias where estado = 'nueva'),
    'reportes_nuevos',
      (select count(*) from public.reportes where estado = 'nuevo'),
    'cuentas_suspendidas',
      (select count(*) from public.suspensiones s
        where s.hasta is null or s.hasta > now())
  );
end $$;

-- ---- sugerencias

create or replace function public.admin_sugerencias(
  p_estado text default null, p_limite int default 100, p_antes timestamptz default null
) returns table (
  id uuid, creada_en timestamptz, categoria text, texto text, valoracion smallint,
  version_app text, dispositivo text, autora_usuario text, estado text,
  nota_interna text
) language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.exigir_administradora();
  return query
  select s.id, s.creada_en, s.categoria, s.texto, s.valoracion, s.version_app,
         s.dispositivo,
         -- Solo si la persona eligió firmarla. Las anónimas no tienen autora.
         c.usuario, s.estado, s.nota_interna
  from public.sugerencias s
  left join public.cuentas c on c.id = s.autora
  where (p_estado is null or s.estado = p_estado)
    and (p_antes is null or s.creada_en < p_antes)
  order by s.creada_en desc
  limit least(greatest(coalesce(p_limite, 100), 1), 200);
end $$;

create or replace function public.admin_cambiar_sugerencia(
  p_id uuid, p_estado text, p_nota text default null
) returns void language plpgsql security definer set search_path = '' as $$
declare
  v_admin uuid := public.exigir_administradora();
  v_antes text;
begin
  if p_estado not in ('nueva', 'leida', 'en_curso', 'hecha', 'descartada') then
    raise exception 'Estado inválido' using errcode = '22023';
  end if;
  if char_length(p_nota) > 1000 then
    raise exception 'La nota es muy larga (máximo 1000 caracteres)' using errcode = '22023';
  end if;
  select s.estado into v_antes from public.sugerencias s where s.id = p_id for update;
  if not found then
    raise exception 'No existe esa sugerencia' using errcode = '22023';
  end if;
  update public.sugerencias s
     set estado = p_estado, nota_interna = nullif(btrim(p_nota), '')
   where s.id = p_id;
  perform public.anotar_accion_admin(v_admin, 'cambiar_sugerencia', 'sugerencia:' || p_id,
    jsonb_build_object('de', v_antes, 'a', p_estado));
end $$;

-- ---- reportes

create or replace function public.admin_reportes(
  p_estado text default null, p_limite int default 100, p_antes timestamptz default null
) returns table (
  id bigint, creado_en timestamptz, motivo text, detalle text,
  mensajes_compartidos jsonb, estado text, nota_interna text,
  reportante_usuario text, reportada uuid, usuario_reportado text,
  reportes_contra bigint, reportada_suspendida boolean, revisado_por_usuario text,
  revisado_en timestamptz
) language plpgsql security definer set search_path = '' as $$
declare v_admin uuid := public.exigir_administradora();
begin
  -- Los reportes pueden traer mensajes que la víctima compartió: queda
  -- constancia de cada vez que alguien los mira.
  perform public.anotar_accion_admin(v_admin, 'ver_reportes', null,
    jsonb_build_object('estado', p_estado));
  return query
  select r.id, r.creado_en, r.motivo, r.detalle, r.mensajes_compartidos, r.estado,
         r.nota_interna, rep.usuario, r.reportada, r.usuario_reportado,
         (select count(*) from public.reportes r2 where r2.reportada = r.reportada),
         public.esta_suspendida(r.reportada),
         rev.usuario, r.revisado_en
  from public.reportes r
  left join public.cuentas rep on rep.id = r.reportante
  left join public.cuentas rev on rev.id = r.revisado_por
  where (p_estado is null or r.estado = p_estado)
    and (p_antes is null or r.creado_en < p_antes)
  order by r.creado_en desc
  limit least(greatest(coalesce(p_limite, 100), 1), 200);
end $$;

create or replace function public.admin_cambiar_reporte(
  p_id bigint, p_estado text, p_nota text default null
) returns void language plpgsql security definer set search_path = '' as $$
declare
  v_admin uuid := public.exigir_administradora();
  v_antes text;
begin
  if p_estado not in ('nuevo', 'revisado', 'cerrado') then
    raise exception 'Estado inválido' using errcode = '22023';
  end if;
  if char_length(p_nota) > 1000 then
    raise exception 'La nota es muy larga (máximo 1000 caracteres)' using errcode = '22023';
  end if;
  select r.estado into v_antes from public.reportes r where r.id = p_id for update;
  if not found then
    raise exception 'No existe ese reporte' using errcode = '22023';
  end if;
  update public.reportes r
     set estado = p_estado, nota_interna = nullif(btrim(p_nota), ''),
         revisado_por = v_admin, revisado_en = now()
   where r.id = p_id;
  perform public.anotar_accion_admin(v_admin, 'cambiar_reporte', 'reporte:' || p_id,
    jsonb_build_object('de', v_antes, 'a', p_estado));
end $$;

-- ---- cuentas

-- Busca por el comienzo del usuario. Solo datos de moderación: nada de
-- contactos, chats, trayectos ni evidencia.
create or replace function public.admin_buscar_cuentas(p_texto text)
returns table (
  id uuid, usuario text, creada_en timestamptz, reportes_recibidos bigint,
  es_admin boolean, suspension text, suspendida_hasta timestamptz,
  motivo_suspension text
) language plpgsql stable security definer set search_path = '' as $$
declare v_texto text := lower(btrim(coalesce(p_texto, '')));
begin
  perform public.exigir_administradora();
  if char_length(v_texto) < 2 then
    raise exception 'Escribe al menos 2 letras' using errcode = '22023';
  end if;
  return query
  select c.id, c.usuario, c.creada_en,
         (select count(*) from public.reportes r where r.reportada = c.id),
         exists (select 1 from public.administradoras a where a.usuaria = c.id),
         s.tipo, s.hasta, s.motivo
  from public.cuentas c
  left join public.suspensiones s
    on s.usuaria = c.id and (s.hasta is null or s.hasta > now())
  where c.usuario like replace(replace(replace(v_texto, '\', '\\'), '%', '\%'), '_', '\_') || '%'
  order by c.usuario
  limit 30;
end $$;

-- Solo la llama la función admin-cuentas (llave de servicio), que antes
-- comprueba el token de quien la pide. Hace todas las validaciones aquí
-- para que la regla viva en un solo lugar.
create or replace function public.aplicar_suspension(
  p_admin uuid, p_usuaria uuid, p_accion text, p_dias int default null,
  p_motivo text default null
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_motivo text := btrim(coalesce(p_motivo, ''));
  v_usuario text;
  v_hasta timestamptz;
begin
  if not public.es_administradora(p_admin) then
    raise exception 'No tienes permisos de administración' using errcode = '42501';
  end if;
  select c.usuario into v_usuario from public.cuentas c where c.id = p_usuaria;
  if v_usuario is null then
    raise exception 'No existe esa cuenta' using errcode = '22023';
  end if;
  if p_usuaria = p_admin then
    raise exception 'No puedes suspender tu propia cuenta' using errcode = '22023';
  end if;
  if exists (select 1 from public.administradoras a where a.usuaria = p_usuaria) then
    raise exception 'No se puede suspender a otra administradora' using errcode = '42501';
  end if;
  if p_accion in ('suspender', 'bloquear')
     and char_length(v_motivo) not between 3 and 500 then
    raise exception 'Escribe el motivo (entre 3 y 500 caracteres)' using errcode = '22023';
  end if;

  if p_accion = 'suspender' then
    if p_dias is null or p_dias not between 1 and 365 then
      raise exception 'La suspensión va de 1 a 365 días' using errcode = '22023';
    end if;
    v_hasta := now() + make_interval(days => p_dias);
    insert into public.suspensiones as s (usuaria, tipo, hasta, motivo, por)
    values (p_usuaria, 'suspendida', v_hasta, v_motivo, p_admin)
    on conflict (usuaria) do update set
      tipo = 'suspendida', hasta = v_hasta, motivo = v_motivo, por = p_admin,
      desde = now();
  elsif p_accion = 'bloquear' then
    insert into public.suspensiones as s (usuaria, tipo, hasta, motivo, por)
    values (p_usuaria, 'bloqueada', null, v_motivo, p_admin)
    on conflict (usuaria) do update set
      tipo = 'bloqueada', hasta = null, motivo = v_motivo, por = p_admin,
      desde = now();
  elsif p_accion = 'reactivar' then
    delete from public.suspensiones s where s.usuaria = p_usuaria;
  else
    raise exception 'Acción inválida' using errcode = '22023';
  end if;

  perform public.anotar_accion_admin(p_admin, p_accion, 'cuenta:' || v_usuario,
    jsonb_strip_nulls(jsonb_build_object(
      'dias', p_dias, 'motivo', nullif(v_motivo, ''))));
  return jsonb_build_object('usuario', v_usuario, 'hasta', v_hasta);
end $$;

create or replace function public.admin_registro(
  p_limite int default 100, p_antes timestamptz default null
) returns table (
  id bigint, creado_en timestamptz, admin_usuario text, accion text,
  objetivo text, detalle jsonb
) language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.exigir_administradora();
  return query
  select g.id, g.creado_en, g.admin_usuario, g.accion, g.objetivo, g.detalle
  from public.registro_admin g
  where p_antes is null or g.creado_en < p_antes
  order by g.creado_en desc, g.id desc
  limit least(greatest(coalesce(p_limite, 100), 1), 200);
end $$;

-- ------------------------------------------------------------ permisos

do $$
declare f text;
begin
  foreach f in array array[
    'soy_administradora()', 'admin_resumen()',
    'admin_sugerencias(text,integer,timestamptz)',
    'admin_cambiar_sugerencia(uuid,text,text)',
    'admin_reportes(text,integer,timestamptz)',
    'admin_cambiar_reporte(bigint,text,text)',
    'admin_buscar_cuentas(text)', 'admin_registro(integer,timestamptz)'
  ] loop
    execute format('revoke execute on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;

revoke execute on function public.aplicar_suspension(uuid, uuid, text, integer, text)
  from public, anon, authenticated;
grant execute on function public.aplicar_suspension(uuid, uuid, text, integer, text)
  to service_role;

-- Ninguna tabla nueva con TRUNCATE para la API.
revoke truncate, trigger, references on
  public.administradoras, public.suspensiones, public.registro_admin
  from public, anon, authenticated;
