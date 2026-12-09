-- Trayectos compartidos en vivo (enlace para WhatsApp).
--
-- Al empezar un trayecto, la app crea una fila con un token secreto y
-- largo (192 bits). El enlace https://…/#<token> se manda por WhatsApp; la
-- página del mapa consulta ver_trayecto(token) sin iniciar sesión.
--
-- Privacidad:
--   * Las tablas no se leen directo: RLS activado y sin políticas de select.
--   * Sin el token no se puede ver nada; con el token solo se ve ese
--     trayecto, y solo mientras esté activo y no haya vencido. Al tocar
--     "Llegué bien" o al vencer, la página deja de mostrar posiciones.
--   * Cada usuaria solo puede escribir en sus propios trayectos.

create table public.trayectos_compartidos (
  id uuid primary key default gen_random_uuid(),
  duena uuid not null references public.cuentas (id) on delete cascade,
  token text not null unique check (token ~ '^[0-9a-f]{48}$'),
  nombre text not null check (length(nombre) between 1 and 60),
  creado_en timestamptz not null default now(),
  vence_en timestamptz not null,
  terminado_en timestamptz
);
create index on public.trayectos_compartidos (duena);

create table public.trayecto_puntos (
  trayecto uuid not null references public.trayectos_compartidos (id) on delete cascade,
  latitud double precision not null check (latitud between -90 and 90),
  longitud double precision not null check (longitud between -180 and 180),
  registrado_en timestamptz not null default now()
);
create index on public.trayecto_puntos (trayecto, registrado_en);

alter table public.trayectos_compartidos enable row level security;
alter table public.trayecto_puntos enable row level security;
revoke all on public.trayectos_compartidos from anon, authenticated;
revoke all on public.trayecto_puntos from anon, authenticated;

-- Crea un trayecto y devuelve su id y token. Vence en p_horas (1 a 24).
create or replace function public.iniciar_trayecto(p_nombre text, p_horas int default 8)
returns table (id uuid, token text, vence_en timestamptz)
language plpgsql security definer set search_path = '' as $$
declare
  v_yo uuid := auth.uid();
begin
  if v_yo is null then
    raise exception 'Debes iniciar sesión' using errcode = '28000';
  end if;
  -- Limpieza: borra los trayectos propios que vencieron hace más de un día.
  delete from public.trayectos_compartidos t
   where t.duena = v_yo and t.vence_en < now() - interval '1 day';
  -- Termina cualquier trayecto propio que siguiera activo.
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

-- Agrega una posición a un trayecto propio y activo.
create or replace function public.publicar_posicion(
  p_trayecto uuid, p_latitud double precision, p_longitud double precision
) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not exists (
    select 1 from public.trayectos_compartidos t
     where t.id = p_trayecto and t.duena = auth.uid()
       and t.terminado_en is null and t.vence_en > now()
  ) then
    raise exception 'Trayecto no activo' using errcode = '42501';
  end if;
  -- Tope por trayecto para que nadie llene la base de datos.
  if (select count(*) from public.trayecto_puntos p where p.trayecto = p_trayecto) >= 5000 then
    return;
  end if;
  insert into public.trayecto_puntos (trayecto, latitud, longitud)
  values (p_trayecto, p_latitud, p_longitud);
end $$;

-- Termina un trayecto propio ("Llegué bien").
create or replace function public.terminar_trayecto(p_trayecto uuid)
returns void
language sql security definer set search_path = '' as $$
  update public.trayectos_compartidos t
     set terminado_en = coalesce(t.terminado_en, now())
   where t.id = p_trayecto and t.duena = auth.uid();
$$;

-- Lo que ve quien abre el enlace. Sin sesión: solo con el token.
create or replace function public.ver_trayecto(p_token text)
returns json
language plpgsql stable security definer set search_path = '' as $$
declare
  t public.trayectos_compartidos;
  v_estado text;
begin
  if p_token is null or p_token !~ '^[0-9a-f]{48}$' then
    return json_build_object('estado', 'no_existe');
  end if;
  select * into t from public.trayectos_compartidos x where x.token = p_token;
  if not found then
    return json_build_object('estado', 'no_existe');
  end if;
  v_estado := case
    when t.terminado_en is not null then 'terminado'
    when t.vence_en <= now() then 'vencido'
    else 'activo'
  end;
  if v_estado <> 'activo' then
    return json_build_object(
      'estado', v_estado, 'nombre', t.nombre,
      'terminado_en', coalesce(t.terminado_en, t.vence_en)
    );
  end if;
  return json_build_object(
    'estado', 'activo',
    'nombre', t.nombre,
    'vence_en', t.vence_en,
    'puntos', coalesce((
      select json_agg(json_build_array(p.latitud, p.longitud,
                       extract(epoch from p.registrado_en)::bigint)
                      order by p.registrado_en)
        from (select * from public.trayecto_puntos q
               where q.trayecto = t.id
               order by q.registrado_en desc limit 500) p
    ), '[]'::json)
  );
end $$;

revoke all on function public.iniciar_trayecto(text, int) from public, anon;
revoke all on function public.publicar_posicion(uuid, double precision, double precision) from public, anon;
revoke all on function public.terminar_trayecto(uuid) from public, anon;
grant execute on function public.iniciar_trayecto(text, int) to authenticated;
grant execute on function public.publicar_posicion(uuid, double precision, double precision) to authenticated;
grant execute on function public.terminar_trayecto(uuid) to authenticated;
revoke all on function public.ver_trayecto(text) from public;
grant execute on function public.ver_trayecto(text) to anon, authenticated;
