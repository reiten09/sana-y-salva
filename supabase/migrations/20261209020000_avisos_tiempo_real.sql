-- Avisos en tiempo real sin filtrar metadatos.
--
-- Supabase Realtime aplica RLS a INSERT y UPDATE, pero los DELETE se
-- envían a todo el que escuche la tabla (con la clave primaria). En
-- solicitudes, contactos y miembros la clave primaria son pares de ids:
-- cualquiera podría ver quién deja de ser contacto de quién.
--
-- Por eso esas tablas salen de la publicación y, en su lugar, cada cambio
-- toca la fila de `avisos` de las usuarias afectadas (siempre UPDATE o
-- INSERT, que sí respetan RLS). La app escucha su propia fila y recarga.

create table public.avisos (
  usuaria uuid primary key references public.cuentas (id) on delete cascade,
  cambio bigint not null default 0,
  actualizado timestamptz not null default now()
);
alter table public.avisos enable row level security;
revoke all on public.avisos from anon, authenticated;
create policy "ver sus avisos" on public.avisos
  for select to authenticated using ((select auth.uid()) = usuaria);
grant select on public.avisos to authenticated;

create function public.avisar (p_ids uuid[])
returns void language sql security definer set search_path = '' as $$
  insert into public.avisos as a (usuaria, cambio)
  select distinct x, 1 from unnest(p_ids) x
  where x is not null and exists (select 1 from public.cuentas c where c.id = x)
  on conflict (usuaria) do update set cambio = a.cambio + 1, actualizado = now();
$$;

create function public.avisar_par ()
returns trigger language plpgsql security definer set search_path = '' as $$
declare f record;
begin
  f := coalesce(new, old);
  if tg_table_name = 'solicitudes' then
    perform public.avisar(array[f.de, f.para]);
  elsif tg_table_name = 'contactos' then
    perform public.avisar(array[f.usuaria, f.contacto]);
  elsif tg_table_name = 'bloqueos' then
    perform public.avisar(array[f.usuaria]);
  end if;
  return null;
end;
$$;

create function public.avisar_miembros ()
returns trigger language plpgsql security definer set search_path = '' as $$
declare conv uuid;
begin
  if tg_table_name = 'miembros' then
    conv := coalesce(new.conversacion, old.conversacion);
    perform public.avisar(array[coalesce(new.usuaria, old.usuaria)]);
  else
    conv := new.id;
  end if;
  perform public.avisar(array(
    select usuaria from public.miembros where conversacion = conv));
  return null;
end;
$$;

create trigger aviso_solicitudes after insert or delete on public.solicitudes
  for each row execute function public.avisar_par();
create trigger aviso_contactos after insert or delete on public.contactos
  for each row execute function public.avisar_par();
create trigger aviso_bloqueos after insert or delete on public.bloqueos
  for each row execute function public.avisar_par();
create trigger aviso_miembros after insert or update or delete on public.miembros
  for each row execute function public.avisar_miembros();
-- Solo cambios de clave, nombre o rotación (no cada mensaje nuevo).
create trigger aviso_conversaciones after update on public.conversaciones
  for each row
  when (old.epoca is distinct from new.epoca
        or old.nombre_cifrado is distinct from new.nombre_cifrado
        or old.requiere_rotacion is distinct from new.requiere_rotacion)
  execute function public.avisar_miembros();

revoke execute on function public.avisar(uuid[]) from public, anon, authenticated;
revoke execute on function public.avisar_par() from public, anon, authenticated;
revoke execute on function public.avisar_miembros() from public, anon, authenticated;

alter publication supabase_realtime drop table
  public.solicitudes, public.contactos, public.conversaciones, public.miembros;
alter publication supabase_realtime add table public.avisos;
