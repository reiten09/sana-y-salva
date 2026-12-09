-- Pruebas de los roles de administración.
--
-- Igual que pruebas_seguridad.sql, en un Postgres local:
--   psql -d prueba -v ON_ERROR_STOP=1 -f supabase/pruebas/pruebas_administracion.sql
-- (después de pruebas_seguridad.sql, que crea a ana, bea y eva).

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
grant execute on all functions in schema pg_temp to authenticated, anon, service_role;

-- ana será administradora; bea y eva son usuarias normales. ana y bea
-- tienen el grupo 1111… de pruebas_seguridad.sql, con mensajes.
-- Datos de partida: una sugerencia firmada por eva, una anónima y un
-- reporte de bea contra eva.
reset role;
insert into public.sugerencias (categoria, texto, autora)
  values ('idea', 'Una idea firmada por eva', '00000000-0000-0000-0000-00000000000e'),
         ('problema', 'Un problema anónimo de alguien', null);
set role authenticated;
select pg_temp.como('00000000-0000-0000-0000-00000000000b');
select public.reportar('00000000-0000-0000-0000-00000000000e', 'acoso', 'me escribe sin parar',
  null, '[{"de":"eva","texto":"mensaje compartido"}]', false);

-- ---------------------------------------------------- una usuaria normal no puede nada
select pg_temp.como('00000000-0000-0000-0000-00000000000b');
select pg_temp.verificar(public.soy_administradora() = false, 'bea no es administradora');
select pg_temp.debe_fallar($$select public.admin_resumen()$$, 'admin_resumen sin rol');
select pg_temp.debe_fallar($$select * from public.admin_sugerencias()$$, 'ver sugerencias sin rol');
select pg_temp.debe_fallar($$select * from public.admin_reportes()$$, 'ver reportes sin rol');
select pg_temp.debe_fallar($$select * from public.admin_buscar_cuentas('ev')$$, 'buscar cuentas sin rol');
select pg_temp.debe_fallar($$select * from public.admin_registro()$$, 'ver registro sin rol');
select pg_temp.debe_fallar(
  $$select public.admin_cambiar_reporte((select max(id) from public.reportes), 'cerrado')$$,
  'cambiar reporte sin rol');
-- No puede nombrarse administradora ni tocar las tablas.
select pg_temp.debe_fallar($$insert into public.administradoras (usuaria)
  values ('00000000-0000-0000-0000-00000000000b')$$, 'nombrarse administradora');
select pg_temp.debe_fallar($$select * from public.administradoras$$, 'leer administradoras');
select pg_temp.debe_fallar($$select * from public.suspensiones$$, 'leer suspensiones');
select pg_temp.debe_fallar($$select * from public.registro_admin$$, 'leer el registro');
select pg_temp.debe_fallar($$delete from public.suspensiones$$, 'borrar suspensiones');
-- Ni llamar las funciones internas.
select pg_temp.debe_fallar($$select public.aplicar_suspension('00000000-0000-0000-0000-00000000000b',
  '00000000-0000-0000-0000-00000000000e', 'bloquear', null, 'xxx')$$, 'aplicar_suspension desde la app');
select pg_temp.debe_fallar($$select public.es_administradora('00000000-0000-0000-0000-00000000000a')$$,
  'es_administradora desde la app');
select pg_temp.debe_fallar($$select public.anotar_accion_admin('00000000-0000-0000-0000-00000000000b',
  'bloquear', 'x')$$, 'escribir en el registro');

-- anon tampoco.
set role anon;
select pg_temp.como('00000000-0000-0000-0000-00000000000b');
select pg_temp.debe_fallar($$select public.soy_administradora()$$, 'anon llama soy_administradora');
select pg_temp.debe_fallar($$select * from public.admin_sugerencias()$$, 'anon ve sugerencias');

-- ---------------------------------------------------- la dueña nombra a ana (editor SQL)
reset role;
insert into public.administradoras (usuaria, nota)
  select id, 'dueña' from public.cuentas where usuario = 'ana'
  on conflict do nothing;

set role authenticated;
select pg_temp.como('00000000-0000-0000-0000-00000000000a');
select pg_temp.verificar(public.soy_administradora(), 'ana es administradora');
select pg_temp.verificar((public.admin_resumen() ->> 'reportes_nuevos')::int = 1, 'resumen');

-- Sugerencias: la firmada muestra a eva; la anónima, nada.
select pg_temp.verificar(
  (select count(*) from public.admin_sugerencias() where autora_usuario = 'eva') = 1
  and (select count(*) from public.admin_sugerencias() where autora_usuario is null) = 1,
  'sugerencias con autora solo si la firmó');
select public.admin_cambiar_sugerencia(
  (select id from public.admin_sugerencias() where autora_usuario = 'eva'), 'en_curso', 'la vemos');
select pg_temp.verificar(
  (select count(*) from public.admin_sugerencias('en_curso')) = 1, 'sugerencia en curso');
select pg_temp.debe_fallar($$select public.admin_cambiar_sugerencia(
  (select id from public.admin_sugerencias() limit 1), 'inventado')$$, 'estado inventado');

-- Reportes: ve lo que bea eligió compartir y cuántos reportes tiene eva.
select pg_temp.verificar(
  (select mensajes_compartidos -> 0 ->> 'texto' = 'mensaje compartido'
          and reportes_contra = 1 and reportante_usuario = 'bea'
   from public.admin_reportes() limit 1), 've el reporte');
select public.admin_cambiar_reporte(
  (select id from public.admin_reportes() limit 1), 'revisado', 'suspendida 7 días');

-- Cuentas.
select pg_temp.verificar(
  (select usuario from public.admin_buscar_cuentas('ev')) = 'eva', 'busca por usuario');
select pg_temp.verificar(
  (select count(*) from public.admin_buscar_cuentas('__')) = 0, 'el _ no es comodín');

-- ---------------------------------------------------- lo que NO puede ver
-- Mensajes cifrados de un chat ajeno: ana está en el grupo, así que se
-- prueba con eva como administradora de un grupo donde no está.
reset role;
insert into public.administradoras (usuaria) values ('00000000-0000-0000-0000-00000000000e');
set role authenticated;
select pg_temp.como('00000000-0000-0000-0000-00000000000e');
select pg_temp.verificar(public.soy_administradora(), 'eva es administradora');
select pg_temp.verificar((select count(*) from public.mensajes) = 0,
  'una administradora no ve mensajes de chats ajenos');
select pg_temp.verificar((select count(*) from public.claves_conversacion) = 0,
  'una administradora no ve claves ajenas');
select pg_temp.verificar((select count(*) from public.conversaciones) = 0,
  'una administradora no ve conversaciones ajenas');
select pg_temp.verificar((select count(*) from public.identidades) = 0,
  'una administradora no ve identidades ajenas');
select pg_temp.verificar((select count(*) from public.contactos) = 0,
  'una administradora no ve contactos ajenos');
select pg_temp.verificar(
  (select count(*) from storage.objects where bucket_id = 'evidencia') = 0,
  'una administradora no ve evidencia ajena');
reset role;
delete from public.administradoras where usuaria = '00000000-0000-0000-0000-00000000000e';
set role authenticated;
select pg_temp.verificar(public.soy_administradora() = false, 'quitar el rol tiene efecto inmediato');
select pg_temp.debe_fallar($$select public.admin_resumen()$$, 'admin_resumen tras quitar el rol');

-- ---------------------------------------------------- suspensiones (función admin-cuentas)
set role service_role;
-- Una usuaria normal no puede, aunque la función la llame.
select pg_temp.debe_fallar($$select public.aplicar_suspension(
  '00000000-0000-0000-0000-00000000000b', '00000000-0000-0000-0000-00000000000e', 'bloquear', null, 'xxx')$$,
  'suspender sin ser administradora');
select pg_temp.debe_fallar($$select public.aplicar_suspension(
  '00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-00000000000a', 'bloquear', null, 'xxx')$$,
  'suspenderse a sí misma');
select pg_temp.debe_fallar($$select public.aplicar_suspension(
  '00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-00000000000e', 'suspender', 0, 'xxx')$$,
  'suspender 0 días');
select pg_temp.debe_fallar($$select public.aplicar_suspension(
  '00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-00000000000e', 'suspender', 7, '')$$,
  'suspender sin motivo');
select public.aplicar_suspension('00000000-0000-0000-0000-00000000000a',
  '00000000-0000-0000-0000-00000000000e', 'suspender', 7, 'acoso reiterado');
-- La llave de servicio tampoco puede tocar las tablas ni el registro directo.
select pg_temp.debe_fallar($$delete from public.suspensiones$$, 'service_role borra suspensiones');
select pg_temp.debe_fallar($$select * from public.registro_admin$$, 'service_role lee el registro');

-- eva suspendida: no puede escribir, pedir contacto ni reportar.
set role authenticated;
select pg_temp.como('00000000-0000-0000-0000-00000000000e');
select pg_temp.debe_fallar($$select public.enviar_solicitud('bea')$$, 'suspendida pide contacto');
select pg_temp.debe_fallar($$select public.reportar('00000000-0000-0000-0000-00000000000b', 'spam')$$,
  'suspendida reporta');
select pg_temp.como('00000000-0000-0000-0000-00000000000a');
select pg_temp.verificar(
  (select suspension = 'suspendida' and suspendida_hasta > now() + interval '6 days'
   from public.admin_buscar_cuentas('eva')), 'se ve la suspensión');

-- Una administradora suspendida pierde el rol.
reset role;
insert into public.suspensiones (usuaria, tipo, hasta, motivo)
  values ('00000000-0000-0000-0000-00000000000a', 'suspendida', now() + interval '1 day', 'prueba');
set role authenticated;
select pg_temp.verificar(public.soy_administradora() = false, 'administradora suspendida pierde el rol');
reset role;
delete from public.suspensiones where usuaria = '00000000-0000-0000-0000-00000000000a';

-- Bloquear y reactivar.
set role service_role;
select public.aplicar_suspension('00000000-0000-0000-0000-00000000000a',
  '00000000-0000-0000-0000-00000000000e', 'bloquear', null, 'amenazas');
select public.aplicar_suspension('00000000-0000-0000-0000-00000000000a',
  '00000000-0000-0000-0000-00000000000e', 'reactivar');
set role authenticated;
select pg_temp.como('00000000-0000-0000-0000-00000000000e');
select public.reportar('00000000-0000-0000-0000-00000000000b', 'spam', null, null, null, false);
select public.enviar_solicitud('bea');

-- ---------------------------------------------------- registro
select pg_temp.como('00000000-0000-0000-0000-00000000000a');
select pg_temp.verificar(
  (select array_agg(accion order by id) from public.admin_registro())
    = array['cambiar_sugerencia', 'ver_reportes', 'ver_reportes', 'cambiar_reporte',
            'suspender', 'bloquear', 'reactivar'],
  'el registro tiene cada acción en orden');
reset role;
select pg_temp.debe_fallar($$update public.registro_admin set accion = 'reactivar'$$,
  'editar el registro');
select pg_temp.debe_fallar($$delete from public.registro_admin$$, 'borrar el registro');

-- ---------------------------------------------------- inventario
select pg_temp.verificar(
  (select array_agg(p.proname::text order by p.proname) from pg_proc p
   where p.pronamespace = 'public'::regnamespace
     and has_function_privilege('anon', p.oid, 'execute'))
    = array['enviar_sugerencia', 'ver_trayecto'],
  'anon solo puede ejecutar enviar_sugerencia y ver_trayecto');
select pg_temp.verificar(not exists (
  select 1 from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind = 'r'
    and not c.relrowsecurity), 'todas las tablas con RLS');

select 'OK: todas las pruebas de administración pasaron' as resultado;
