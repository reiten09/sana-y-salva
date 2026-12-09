-- Pruebas de las notificaciones push (20261209120000_notificaciones_push.sql).
--
-- Corren en un Postgres local, igual que pruebas_seguridad.sql:
--   createdb prueba
--   psql -d prueba -f supabase/pruebas/entorno_supabase.sql
--   for f in supabase/migrations/*.sql; do psql -d prueba -f $f; done
--   psql -d prueba -v ON_ERROR_STOP=1 -f supabase/pruebas/pruebas_push.sql
-- net.http_post está imitado: lo que se pediría a la función queda en
-- net.pedidos.

\set ON_ERROR_STOP 1
set client_min_messages = warning;

create or replace function pg_temp.como(p uuid) returns void language sql as $$
  select set_config('request.jwt.claim.sub', p::text, false); $$;
create or replace function pg_temp.debe_fallar(p_sql text, p_que text) returns void
language plpgsql as $$
begin
  begin
    execute p_sql;
  exception when others then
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

-- ana, bea y caro (grupo); eva es ajena.
insert into auth.users (id) values
  ('00000000-0000-0000-0000-0000000000a1'),
  ('00000000-0000-0000-0000-0000000000b1'),
  ('00000000-0000-0000-0000-0000000000c1'),
  ('00000000-0000-0000-0000-0000000000e1');
insert into public.cuentas (id, usuario, clave_envuelta_contrasena, clave_envuelta_palabras, hash_verificador_palabras)
values ('00000000-0000-0000-0000-0000000000a1', 'ana_p', 'x', 'x', 'x'),
       ('00000000-0000-0000-0000-0000000000b1', 'bea_p', 'x', 'x', 'x'),
       ('00000000-0000-0000-0000-0000000000c1', 'caro_p', 'x', 'x', 'x'),
       ('00000000-0000-0000-0000-0000000000e1', 'eva_p', 'x', 'x', 'x');
insert into public.contactos values
  ('00000000-0000-0000-0000-0000000000a1', '00000000-0000-0000-0000-0000000000b1'),
  ('00000000-0000-0000-0000-0000000000b1', '00000000-0000-0000-0000-0000000000a1'),
  ('00000000-0000-0000-0000-0000000000a1', '00000000-0000-0000-0000-0000000000c1'),
  ('00000000-0000-0000-0000-0000000000c1', '00000000-0000-0000-0000-0000000000a1');

select pg_temp.verificar(
  (select count(*) from vault.decrypted_secrets where name = 'push_secreto'
     and length(decrypted_secret) = 64) = 1,
  'la migración crea el secreto compartido');

set role authenticated;

-- ---------------------------------------------------- registrar teléfonos
select pg_temp.como('00000000-0000-0000-0000-0000000000b1');
select public.registrar_dispositivo('token_de_bea_1234567890abcdef', 'android');
select public.registrar_dispositivo('token_de_bea_1234567890abcdef', 'android'); -- otra vez: no duplica
select pg_temp.verificar((select count(*) from public.dispositivos) = 1, 'bea ve su teléfono');
select pg_temp.debe_fallar($$select public.registrar_dispositivo('corto', 'android')$$,
  'registrar un token inválido');
select pg_temp.debe_fallar($$select public.registrar_dispositivo('token_valido_1234567890abc', 'windows')$$,
  'registrar una plataforma inválida');
select pg_temp.debe_fallar($$insert into public.dispositivos (token, usuaria, plataforma)
  values ('token_directo_1234567890abc', '00000000-0000-0000-0000-0000000000a1', 'android')$$,
  'insertar tokens directo en la tabla (a nombre de otra)');
select pg_temp.debe_fallar($$select public.pedir_push('sos', array['00000000-0000-0000-0000-0000000000a1']::uuid[], null)$$,
  'que una usuaria llame a pedir_push');
select pg_temp.debe_fallar($$select * from net.pedidos$$,
  'que una usuaria lea las llamadas a la función');
select pg_temp.debe_fallar($$select * from vault.decrypted_secrets$$,
  'que una usuaria lea el secreto');

select pg_temp.como('00000000-0000-0000-0000-0000000000c1');
select public.registrar_dispositivo('token_de_caro_1234567890abcdef', 'ios');

select pg_temp.como('00000000-0000-0000-0000-0000000000e1');
select pg_temp.verificar((select count(*) from public.dispositivos) = 0,
  'eva no ve los teléfonos de otras');
select public.quitar_dispositivo('token_de_bea_1234567890abcdef'); -- no es suyo: no hace nada

-- ---------------------------------------------------- mensajes
select pg_temp.como('00000000-0000-0000-0000-0000000000a1');
select public.crear_conversacion('22222222-2222-2222-2222-222222222222', 'grupo',
  array['00000000-0000-0000-0000-0000000000b1', '00000000-0000-0000-0000-0000000000c1']::uuid[],
  '{"00000000-0000-0000-0000-0000000000a1":"k","00000000-0000-0000-0000-0000000000b1":"k","00000000-0000-0000-0000-0000000000c1":"k"}',
  'nombre');
insert into public.mensajes (conversacion, epoca, cifrado)
  values ('22222222-2222-2222-2222-222222222222', 1, 'cifrado1');
insert into public.mensajes (conversacion, epoca, cifrado, aviso)
  values ('22222222-2222-2222-2222-222222222222', 1, 'reaccion', 'silencioso');
insert into public.mensajes (conversacion, epoca, cifrado, aviso)
  values ('22222222-2222-2222-2222-222222222222', 1, 'alerta', 'sos');
select pg_temp.debe_fallar($$insert into public.mensajes (conversacion, epoca, cifrado, aviso)
  values ('22222222-2222-2222-2222-222222222222', 1, 'x', 'gritar')$$, 'un aviso inventado');

reset role;
select pg_temp.verificar((select count(*) from public.dispositivos) = 2,
  'eva no pudo borrar el teléfono de bea');
select pg_temp.verificar((select count(*) from net.pedidos) = 2,
  'mensaje normal y SOS piden push; la reacción no');
select pg_temp.verificar(
  (select body ->> 'tipo' from net.pedidos order by id limit 1) = 'mensaje'
  and (select body ->> 'tipo' from net.pedidos order by id desc limit 1) = 'sos',
  'tipos mensaje y sos');
select pg_temp.verificar(
  (select body -> 'usuarias' from net.pedidos order by id limit 1)
    @> '["00000000-0000-0000-0000-0000000000b1","00000000-0000-0000-0000-0000000000c1"]'
  and not (select body -> 'usuarias' from net.pedidos order by id limit 1)
    @> '["00000000-0000-0000-0000-0000000000a1"]',
  'avisa a las demás integrantes, no a quien escribe');
select pg_temp.verificar(
  (select headers ->> 'x-push-secreto' from net.pedidos limit 1) =
  (select decrypted_secret from vault.decrypted_secrets where name = 'push_secreto'),
  'manda el secreto compartido');
select pg_temp.verificar(
  not exists (select 1 from net.pedidos where body::text like '%cifrado1%'
              or body::text like '%alerta%' or body::text like '%ana_p%'),
  'el pedido no lleva contenido ni nombres');

-- Caro bloquea a ana: deja de recibir sus avisos del grupo.
insert into public.bloqueos values
  ('00000000-0000-0000-0000-0000000000c1', '00000000-0000-0000-0000-0000000000a1');
delete from net.pedidos;
set role authenticated;
select pg_temp.como('00000000-0000-0000-0000-0000000000a1');
insert into public.mensajes (conversacion, epoca, cifrado)
  values ('22222222-2222-2222-2222-222222222222', 1, 'cifrado2');
reset role;
select pg_temp.verificar(
  (select body -> 'usuarias' from net.pedidos)
    = '["00000000-0000-0000-0000-0000000000b1"]',
  'quien bloqueó no recibe avisos de la bloqueada');

-- Tope de SOS: pasadas 60 en 10 minutos se notifican como normales.
insert into public.mensajes (conversacion, epoca, de, cifrado, aviso)
  select '22222222-2222-2222-2222-222222222222', 1,
         '00000000-0000-0000-0000-0000000000a1', 'x', 'sos'
  from generate_series(1, 70);
select pg_temp.verificar(
  (select count(*) from public.mensajes where aviso = 'sos') = 60,
  'tope de alertas SOS');

-- ---------------------------------------------------- solicitudes
delete from net.pedidos;
set role authenticated;
select pg_temp.como('00000000-0000-0000-0000-0000000000e1');
select public.enviar_solicitud('bea_p');
select public.enviar_solicitud('ana_p'); -- ana no tiene teléfono: no se pide nada
reset role;
select pg_temp.verificar(
  (select count(*) from net.pedidos) = 1
  and (select body ->> 'tipo' from net.pedidos) = 'solicitud'
  and (select body -> 'usuarias' from net.pedidos) = '["00000000-0000-0000-0000-0000000000b1"]',
  'solicitud nueva avisa a quien la recibe');

-- Sin secreto en Vault no se pide nada y el mensaje se guarda igual.
delete from vault.secrets where name = 'push_secreto';
delete from net.pedidos;
set role authenticated;
select pg_temp.como('00000000-0000-0000-0000-0000000000a1');
insert into public.mensajes (conversacion, epoca, cifrado)
  values ('22222222-2222-2222-2222-222222222222', 1, 'cifrado3');
reset role;
select pg_temp.verificar((select count(*) from net.pedidos) = 0,
  'sin secreto no se llama a la función');

-- ---------------------------------------------------- cerrar sesión
set role authenticated;
select pg_temp.como('00000000-0000-0000-0000-0000000000b1');
select public.quitar_dispositivo('token_de_bea_1234567890abcdef');
select pg_temp.verificar((select count(*) from public.dispositivos) = 0,
  'al cerrar sesión se quita el teléfono');

-- El mismo teléfono con otra cuenta: el token cambia de dueña.
select pg_temp.como('00000000-0000-0000-0000-0000000000a1');
select public.registrar_dispositivo('token_de_caro_1234567890abcdef', 'ios');
reset role;
select pg_temp.verificar(
  (select usuaria from public.dispositivos where token = 'token_de_caro_1234567890abcdef')
    = '00000000-0000-0000-0000-0000000000a1',
  'un teléfono que cambia de cuenta deja de avisar a la anterior');

select 'pruebas_push: todo bien' as resultado;
