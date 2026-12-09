-- Pruebas de seguridad de la base de datos.
--
-- Corren en un Postgres local (no en el proyecto real):
--   createdb prueba
--   psql -d prueba -f supabase/pruebas/entorno_supabase.sql
--   for f in supabase/migrations/*.sql; do psql -d prueba -f $f; done
--   psql -d prueba -v ON_ERROR_STOP=1 -f supabase/pruebas/pruebas_seguridad.sql
-- Si algo falla, termina con un error que dice qué.

\set ON_ERROR_STOP 1
set client_min_messages = warning;

create or replace function pg_temp.como(p uuid) returns void language sql as $$
  select set_config('request.jwt.claim.sub', p::text, false); $$;

-- Espera que la sentencia falle por permisos.
create or replace function pg_temp.debe_fallar(p_sql text, p_que text) returns void
language plpgsql as $$
begin
  begin
    execute p_sql;
  exception when insufficient_privilege or raise_exception or others then
    return;
  end;
  raise exception 'FALLO: % se permitió', p_que;
end $$;

create or replace function pg_temp.verificar(p_ok boolean, p_que text) returns void
language plpgsql as $$
begin
  if p_ok is not true then raise exception 'FALLO: %', p_que; end if;
end $$;
grant execute on all functions in schema pg_temp to authenticated, anon;

-- ana y bea son contactos; eva es ajena.
insert into auth.users (id) values
  ('00000000-0000-0000-0000-00000000000a'),
  ('00000000-0000-0000-0000-00000000000b'),
  ('00000000-0000-0000-0000-00000000000e');
insert into public.cuentas (id, usuario, clave_envuelta_contrasena, clave_envuelta_palabras, hash_verificador_palabras)
values ('00000000-0000-0000-0000-00000000000a', 'ana', 'x', 'x', 'x'),
       ('00000000-0000-0000-0000-00000000000b', 'bea', 'x', 'x', 'x'),
       ('00000000-0000-0000-0000-00000000000e', 'eva', 'x', 'x', 'x');
insert into public.contactos values
  ('00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-00000000000b'),
  ('00000000-0000-0000-0000-00000000000b', '00000000-0000-0000-0000-00000000000a');

set role authenticated;

-- ---------------------------------------------------- uso normal sigue andando
select pg_temp.como('00000000-0000-0000-0000-00000000000a');
select public.crear_conversacion('11111111-1111-1111-1111-111111111111', 'grupo',
  array['00000000-0000-0000-0000-00000000000b']::uuid[],
  '{"00000000-0000-0000-0000-00000000000a":"k1","00000000-0000-0000-0000-00000000000b":"k1"}',
  'nombre');
insert into public.mensajes (conversacion, epoca, cifrado)
  values ('11111111-1111-1111-1111-111111111111', 1, 'hola');
select public.rotar_clave('11111111-1111-1111-1111-111111111111', 2,
  '{"00000000-0000-0000-0000-00000000000a":"k2","00000000-0000-0000-0000-00000000000b":"k2"}',
  'nombre2');
select public.marcar_leido('11111111-1111-1111-1111-111111111111', 1);
select pg_temp.verificar(
  (select count(*) from public.mensajes) = 1, 'ana lee los mensajes de su grupo');
select pg_temp.verificar(
  jsonb_array_length(public.estado_mensajeria() -> 'conversaciones') = 1,
  'estado_mensajeria trae el grupo');
select pg_temp.verificar(
  (select count(*) from public.lecturas) = 1, 'ana ve las lecturas de su grupo');

-- ---------------------------------------------------- ataques de una ajena
select pg_temp.como('00000000-0000-0000-0000-00000000000e');
select pg_temp.debe_fallar($$select public.terminar_rotacion(
  '11111111-1111-1111-1111-111111111111', 3,
  '{"00000000-0000-0000-0000-00000000000a":"EVA","00000000-0000-0000-0000-00000000000b":"EVA"}', 'x')$$,
  'que una ajena elija la clave del grupo (terminar_rotacion)');
select pg_temp.debe_fallar($$select public.guardar_claves(
  '11111111-1111-1111-1111-111111111111', 9,
  '{"00000000-0000-0000-0000-00000000000a":"EVA","00000000-0000-0000-0000-00000000000b":"EVA"}')$$,
  'que una ajena meta claves de una época futura (guardar_claves)');
select pg_temp.debe_fallar($$select public.preparar_rotacion('11111111-1111-1111-1111-111111111111', 3)$$,
  'llamar preparar_rotacion directo');
select pg_temp.debe_fallar($$select public.son_contactos(
  '00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-00000000000b')$$,
  'averiguar si otras dos personas son contactos');
select pg_temp.debe_fallar($$select public.hay_bloqueo(
  '00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-00000000000b')$$,
  'averiguar bloqueos ajenos');
select pg_temp.debe_fallar($$select public.rotar_clave('11111111-1111-1111-1111-111111111111', 3,
  '{"00000000-0000-0000-0000-00000000000a":"EVA","00000000-0000-0000-0000-00000000000b":"EVA"}', 'x')$$,
  'que una ajena rote la clave');
select pg_temp.debe_fallar($$insert into public.mensajes (conversacion, epoca, cifrado)
  values ('11111111-1111-1111-1111-111111111111', 2, 'intrusa')$$,
  'que una ajena escriba en el grupo');
select pg_temp.debe_fallar($$truncate public.mensajes$$, 'TRUNCATE de mensajes');
select pg_temp.debe_fallar($$truncate public.cuentas$$, 'TRUNCATE de cuentas');
select pg_temp.verificar(
  public.es_miembro('11111111-1111-1111-1111-111111111111', '00000000-0000-0000-0000-00000000000a') = false,
  'es_miembro no responde por otra persona');
select pg_temp.verificar((select count(*) from public.mensajes) = 0, 'eva no lee mensajes');
select pg_temp.verificar((select count(*) from public.claves_conversacion) = 0, 'eva no ve claves');
select pg_temp.verificar((select count(*) from public.cuentas) = 1, 'eva solo ve su cuenta');
select pg_temp.verificar((select count(*) from public.lecturas) = 0, 'eva no ve lecturas');
select pg_temp.verificar(
  jsonb_array_length(public.estado_mensajeria() -> 'conversaciones') = 0,
  'estado_mensajeria de eva no trae el grupo');
select pg_temp.debe_fallar($$select * from public.limites_ip$$, 'leer limites_ip');
select pg_temp.debe_fallar($$select public.consumir_limite_ip('x', 1, 1)$$, 'usar consumir_limite_ip');
select pg_temp.debe_fallar($$select * from public.intentos_recuperacion$$, 'leer intentos_recuperacion');
select pg_temp.debe_fallar($$select * from public.trayecto_puntos$$, 'leer posiciones directo');

-- La época no cambió con los ataques.
reset role;
select pg_temp.verificar(
  (select epoca from public.conversaciones) = 2, 'la época sigue en 2 tras los ataques');
select pg_temp.verificar(
  not exists (select 1 from public.claves_conversacion where clave_envuelta = 'EVA'),
  'no quedó ninguna clave de eva');
set role authenticated;

-- ---------------------------------------------------- sin sesión (anon)
set role anon;
select pg_temp.como(null);
select pg_temp.debe_fallar($$select public.estado_mensajeria()$$, 'anon usa estado_mensajeria');
select pg_temp.debe_fallar($$select public.iniciar_trayecto('x', 1)$$, 'anon inicia trayecto');
select pg_temp.verificar((select count(*) from public.cuentas) = 0, 'anon no ve cuentas');
select pg_temp.verificar(public.ver_trayecto('zz') ->> 'estado' = 'no_existe', 'anon usa ver_trayecto');

-- ---------------------------------------------------- trayectos
set role authenticated;
select pg_temp.como('00000000-0000-0000-0000-00000000000a');
create temp table t_tray as select * from public.iniciar_trayecto('Ana', 2);
grant select on t_tray to anon, authenticated;
select public.publicar_posicion((select id from t_tray), -33.45, -70.66);
select pg_temp.verificar(
  json_array_length(public.ver_trayecto((select token from t_tray)) -> 'puntos') = 1,
  'el enlace muestra la posición');
select pg_temp.como('00000000-0000-0000-0000-00000000000e');
select pg_temp.debe_fallar($$select public.publicar_posicion((select id from t_tray), 0, 0)$$,
  'publicar en el trayecto de otra');
select public.terminar_trayecto((select id from t_tray));
select pg_temp.verificar(
  public.ver_trayecto((select token from t_tray)) ->> 'estado' = 'activo',
  'eva no puede terminar el trayecto de ana');
select pg_temp.como('00000000-0000-0000-0000-00000000000a');
select public.terminar_trayecto((select id from t_tray));
reset role;
select pg_temp.verificar(
  (select count(*) from public.trayecto_puntos) = 0, 'Llegué bien borra las posiciones');
set role authenticated;

-- ---------------------------------------------------- evidencia
select pg_temp.como('00000000-0000-0000-0000-00000000000a');
insert into storage.objects (bucket_id, name)
  values ('evidencia', '00000000-0000-0000-0000-00000000000a/abc.m4a');
select pg_temp.debe_fallar($$insert into storage.objects (bucket_id, name)
  values ('evidencia', '00000000-0000-0000-0000-00000000000b/abc.m4a')$$,
  'subir a la carpeta de otra');
update storage.objects set name = name || '.x' where bucket_id = 'evidencia';
delete from storage.objects where bucket_id = 'evidencia';
reset role;
select pg_temp.verificar(
  (select count(*) from storage.objects where name = '00000000-0000-0000-0000-00000000000a/abc.m4a') = 1,
  'la evidencia no se puede reemplazar ni borrar');
insert into storage.objects (bucket_id, name, owner)
  select 'evidencia', '00000000-0000-0000-0000-00000000000a/' || g || '.m4a',
         '00000000-0000-0000-0000-00000000000a'
  from generate_series(1, 199) g;
set role authenticated;
select pg_temp.debe_fallar($$insert into storage.objects (bucket_id, name)
  values ('evidencia', '00000000-0000-0000-0000-00000000000a/extra.m4a')$$,
  'pasar el tope de 200 audios');

-- ---------------------------------------------------- límite por IP
reset role;
select pg_temp.verificar(public.consumir_limite_ip('t:1', 2, 3600), 'primer uso');
select pg_temp.verificar(public.consumir_limite_ip('t:1', 2, 3600), 'segundo uso');
select pg_temp.verificar(not public.consumir_limite_ip('t:1', 2, 3600), 'el tercero se bloquea');

-- ---------------------------------------------------- inventario de permisos
-- Funciones que anon puede ejecutar: solo las públicas a propósito.
select pg_temp.verificar(
  (select array_agg(p.proname::text order by p.proname) from pg_proc p
   where p.pronamespace = 'public'::regnamespace
     and has_function_privilege('anon', p.oid, 'execute'))
    = array['enviar_sugerencia', 'ver_trayecto'],
  'anon solo puede ejecutar enviar_sugerencia y ver_trayecto');
-- Ninguna tabla con TRUNCATE para la API.
select pg_temp.verificar(not exists (
  select 1 from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind = 'r'
    and (has_table_privilege('anon', c.oid, 'truncate')
         or has_table_privilege('authenticated', c.oid, 'truncate'))),
  'ninguna tabla con TRUNCATE');
-- Toda tabla de public tiene RLS.
select pg_temp.verificar(not exists (
  select 1 from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind = 'r'
    and not c.relrowsecurity), 'todas las tablas con RLS');

select 'OK: todas las pruebas de seguridad pasaron' as resultado;
