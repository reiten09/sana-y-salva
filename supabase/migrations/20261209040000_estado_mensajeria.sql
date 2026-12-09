-- Todo lo que la app necesita para la mensajería en una sola llamada.
--
-- Antes la app hacía 5 consultas en paralelo y luego otra para los
-- perfiles: dos viajes de ida y vuelta (unos 250 ms cada uno desde Chile
-- hasta el servidor en Ohio) cada vez que algo cambiaba. Ahora es uno.
-- Solo devuelve filas que la usuaria ya podía leer, y los perfiles de las
-- personas con las que tiene relación (las mismas reglas que perfiles()).
create function public.estado_mensajeria ()
returns jsonb language sql stable security definer set search_path = '' as $$
  with
  yo as (select auth.uid() as id),
  convs as (
    select c.* from public.conversaciones c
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
      select jsonb_agg(to_jsonb(c) || jsonb_build_object('miembros', (
        select jsonb_agg(jsonb_build_object(
          'usuaria', m.usuaria, 'rol', m.rol, 'desde_epoca', m.desde_epoca))
        from public.miembros m where m.conversacion = c.id)))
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

revoke execute on function public.estado_mensajeria() from public, anon;
grant execute on function public.estado_mensajeria() to authenticated;
