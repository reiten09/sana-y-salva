-- Si se borra una cuenta, sus filas en miembros se borran en cascada. Un
-- grupo que queda sin integrantes se borra también (con sus mensajes).
create function public.borrar_conversacion_vacia ()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  delete from public.conversaciones c
  where c.id = old.conversacion
    and not exists (select 1 from public.miembros m where m.conversacion = c.id);
  return null;
end;
$$;
revoke execute on function public.borrar_conversacion_vacia() from public, anon, authenticated;

create trigger conversacion_vacia after delete on public.miembros
  for each row execute function public.borrar_conversacion_vacia();

delete from public.conversaciones c
where not exists (select 1 from public.miembros m where m.conversacion = c.id);
