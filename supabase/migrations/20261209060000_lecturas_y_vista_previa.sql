-- Leído / no leído y vista previa del último mensaje.
--
-- Las reacciones con emojis NO necesitan tablas: viajan como mensajes
-- cifrados más (el servidor no distingue una reacción de un mensaje corto,
-- ver lib/funciones/mensajes/contenido.dart).
--
-- lecturas guarda hasta qué mensaje leyó cada integrante. La clave primaria
-- es un número sin significado: Realtime envía los DELETE sin aplicar RLS
-- y así no revela quién está en qué conversación.

create table public.lecturas (
  id bigint generated always as identity primary key,
  conversacion uuid not null references public.conversaciones (id) on delete cascade,
  usuaria uuid not null references public.cuentas (id) on delete cascade,
  hasta bigint not null default 0,
  actualizado timestamptz not null default now(),
  unique (conversacion, usuaria)
);

alter table public.lecturas enable row level security;
revoke all on public.lecturas from anon, authenticated;
create policy "ver lecturas de sus chats" on public.lecturas
  for select to authenticated
  using (public.es_miembro(conversacion, (select auth.uid())));
grant select on public.lecturas to authenticated;

-- Marca como leídos los mensajes hasta p_hasta (nunca retrocede).
create function public.marcar_leido (p_conversacion uuid, p_hasta bigint)
returns void language plpgsql security definer set search_path = '' as $$
declare yo uuid := auth.uid();
begin
  if not public.es_miembro(p_conversacion, yo) then
    raise exception 'No perteneces a esta conversación' using errcode = '42501';
  end if;
  insert into public.lecturas as l (conversacion, usuaria, hasta)
  values (p_conversacion, yo, p_hasta)
  on conflict (conversacion, usuaria) do update
    set hasta = greatest(l.hasta, excluded.hasta), actualizado = now()
    where excluded.hasta > l.hasta;
end;
$$;
revoke execute on function public.marcar_leido(uuid, bigint) from public, anon;
grant execute on function public.marcar_leido(uuid, bigint) to authenticated;

-- Al salir de un grupo se borra su lectura.
create function public.borrar_lectura ()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  delete from public.lecturas
  where conversacion = old.conversacion and usuaria = old.usuaria;
  return null;
end;
$$;
revoke execute on function public.borrar_lectura() from public, anon, authenticated;
create trigger lectura_al_salir after delete on public.miembros
  for each row execute function public.borrar_lectura();

alter publication supabase_realtime add table public.lecturas;

-- estado_mensajeria() ahora trae, por conversación, el último mensaje
-- (cifrado) y hasta dónde leyó cada integrante.
create or replace function public.estado_mensajeria ()
returns jsonb language sql stable security definer set search_path = '' as $$
  with
  yo as (select auth.uid() as id),
  convs as (
    select c.*, m.desde_epoca as mi_desde from public.conversaciones c
    join public.miembros m on m.conversacion = c.id
    where m.usuaria = (select id from yo)
  ),
  relacionadas as (
    select contacto as id from public.contactos where usuaria = (select id from yo)
    union
    select case when de = (select id from yo) then para else de end
      from public.solicitudes where (select id from yo) in (de, para)
    union
    select bloqueada from public.bloqueos where usuaria = (select id from yo)
    union
    select m.usuaria from public.miembros m join convs on convs.id = m.conversacion
  )
  select jsonb_build_object(
    'yo', (select id from yo),
    'identidad', (
      select jsonb_build_object(
        'clave_publica', i.clave_publica,
        'clave_privada_envuelta', i.clave_privada_envuelta)
      from public.identidades i where i.id = (select id from yo)),
    'contactos', coalesce((
      select jsonb_agg(contacto) from public.contactos
      where usuaria = (select id from yo)), '[]'),
    'solicitudes', coalesce((
      select jsonb_agg(jsonb_build_object('de', de, 'para', para, 'creada_en', creada_en))
      from public.solicitudes where (select id from yo) in (de, para)), '[]'),
    'bloqueos', coalesce((
      select jsonb_agg(bloqueada) from public.bloqueos
      where usuaria = (select id from yo)), '[]'),
    'conversaciones', coalesce((
      select jsonb_agg((to_jsonb(c) - 'mi_desde') || jsonb_build_object(
        'miembros', (
          select jsonb_agg(jsonb_build_object(
            'usuaria', m.usuaria, 'rol', m.rol, 'desde_epoca', m.desde_epoca))
          from public.miembros m where m.conversacion = c.id),
        'lecturas', coalesce((
          select jsonb_agg(jsonb_build_object('usuaria', l.usuaria, 'hasta', l.hasta))
          from public.lecturas l where l.conversacion = c.id), '[]'),
        'ultimos', coalesce((
          select jsonb_agg(to_jsonb(u) order by u.id)
          from (
            select x.id, x.conversacion, x.epoca, x.de, x.cifrado, x.creado_en
            from public.mensajes x
            where x.conversacion = c.id and x.epoca >= c.mi_desde
            order by x.id desc limit 5
          ) u), '[]')))
      from convs c), '[]'),
    'claves', coalesce((
      select jsonb_agg(jsonb_build_object(
        'conversacion', k.conversacion, 'epoca', k.epoca, 'clave_envuelta', k.clave_envuelta))
      from public.claves_conversacion k where k.usuaria = (select id from yo)), '[]'),
    'perfiles', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', c.id, 'usuario', c.usuario, 'clave_publica', i.clave_publica))
      from public.cuentas c
      left join public.identidades i on i.id = c.id
      where c.id in (select id from relacionadas)), '[]')
  )
  where (select id from yo) is not null;
$$;
