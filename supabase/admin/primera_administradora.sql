-- Nombrar administradora a una cuenta (la primera: la dueña del proyecto).
--
-- Se ejecuta en Supabase → SQL Editor, DESPUÉS de
-- migrations/20261209110000_administracion.sql. La app no puede hacer esto:
-- solo el editor SQL (rol postgres) escribe en la tabla administradoras.
--
-- 1. Cambia TU_USUARIO por tu nombre de usuario de la app (en minúsculas,
--    sin @). Si no lo recuerdas, en la app: ícono de la cuenta → "Usuario".
-- 2. Ejecuta todo. La última consulta debe mostrar tu usuario.
-- 3. En la app, abre el menú de la cuenta: aparece "Administración".

insert into public.administradoras (usuaria, nota)
select c.id, 'dueña del proyecto'
from public.cuentas c
where c.usuario = lower('TU_USUARIO')
on conflict (usuaria) do nothing;

select c.usuario, a.otorgada_en, a.nota
from public.administradoras a
join public.cuentas c on c.id = a.usuaria
order by a.otorgada_en;

-- Para nombrar a otra persona más adelante, repite el insert con su usuario.
-- Para quitarle el rol (tiene efecto inmediato):
--   delete from public.administradoras
--   where usuaria = (select id from public.cuentas where usuario = 'su_usuario');
