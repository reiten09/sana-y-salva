-- Mensajería cifrada de extremo a extremo: contactos por nombre de usuario,
-- solicitudes, chats 1:1, grupos, bloqueos y reportes.
--
-- El servidor solo guarda texto cifrado (base64). Las claves se crean y se
-- abren en el teléfono (núcleo Rust, rust/src/api/mensajeria.rs):
--   * identidades: clave pública X25519 de cada usuaria y su clave privada
--     cifrada con la clave de cuenta (el servidor no la puede abrir).
--   * claves_conversacion: la clave de cada conversación y época, cifrada
--     para cada integrante con su clave pública.
--   * mensajes: cifrados con la clave de la época.
-- Cuando alguien entra o sale de un grupo se crea una época nueva con una
-- clave nueva que solo reciben quienes están en el grupo.
--
-- Todo cambio de contactos o integrantes pasa por funciones (security
-- definer) que validan los permisos; las tablas solo se leen con RLS.

-- ------------------------------------------------------------ usuario único
-- cuentas.usuario ya es único y el check solo admite minúsculas, así que
-- "Ana" y "ana" no pueden coexistir. Este índice lo deja explícito aunque
-- el check cambie algún día.
create unique index if not exists cuentas_usuario_sin_mayusculas
  on public.cuentas (lower(usuario));

-- ------------------------------------------------------------ tablas

create table public.identidades (
  id uuid primary key references public.cuentas (id) on delete cascade,
  clave_publica text not null check (clave_publica ~ '^[A-Za-z0-9+/]{43}=$'),
  clave_privada_envuelta text not null check (length(clave_privada_envuelta) <= 200),
  creada_en timestamptz not null default now()
);

create table public.solicitudes (
  de uuid not null references public.cuentas (id) on delete cascade,
  para uuid not null references public.cuentas (id) on delete cascade,
  creada_en timestamptz not null default now(),
  primary key (de, para),
  check (de <> para)
);
create index on public.solicitudes (para);

-- Simétrica: cada amistad tiene dos filas (una por cada lado).
create table public.contactos (
  usuaria uuid not null references public.cuentas (id) on delete cascade,
  contacto uuid not null references public.cuentas (id) on delete cascade,
  desde timestamptz not null default now(),
  primary key (usuaria, contacto),
  check (usuaria <> contacto)
);

create table public.bloqueos (
  usuaria uuid not null references public.cuentas (id) on delete cascade,
  bloqueada uuid not null references public.cuentas (id) on delete cascade,
  creado_en timestamptz not null default now(),
  primary key (usuaria, bloqueada),
  check (usuaria <> bloqueada)
);
create index on public.bloqueos (bloqueada);

create table public.reportes (
  id bigint generated always as identity primary key,
  reportante uuid references public.cuentas (id) on delete set null,
  reportada uuid references public.cuentas (id) on delete set null,
  usuario_reportado text not null,
  conversacion uuid,
  motivo text not null check (motivo in
    ('acoso', 'amenazas', 'contenido_sexual', 'suplantacion', 'spam', 'otro')),
  detalle text check (length(detalle) <= 2000),
  -- Mensajes que la reportante decide compartir, ya descifrados en su
  -- teléfono (el servidor no puede leer los originales).
  mensajes_compartidos jsonb check (pg_column_size(mensajes_compartidos) <= 65536),
  estado text not null default 'nuevo' check (estado in ('nuevo', 'revisado', 'cerrado')),
  creado_en timestamptz not null default now()
);

create table public.conversaciones (
  id uuid primary key,
  tipo text not null check (tipo in ('directa', 'grupo')),
  epoca integer not null default 1 check (epoca >= 1),
  -- Solo grupos: nombre cifrado con la clave de la época actual.
  nombre_cifrado text check (length(nombre_cifrado) <= 400),
  -- Alguien salió del grupo: hay que rotar la clave antes de escribir.
  requiere_rotacion boolean not null default false,
  -- Solo chats directos: el par ordenado, para que haya uno por pareja.
  par_menor uuid references public.cuentas (id) on delete cascade,
  par_mayor uuid references public.cuentas (id) on delete cascade,
  creada_por uuid references public.cuentas (id) on delete set null,
  creada_en timestamptz not null default now(),
  actualizada_en timestamptz not null default now(),
  check (
    (tipo = 'directa' and par_menor < par_mayor and nombre_cifrado is null)
    or (tipo = 'grupo' and par_menor is null and par_mayor is null and nombre_cifrado is not null)
  )
);
create unique index on public.conversaciones (par_menor, par_mayor)
  where tipo = 'directa';

create table public.miembros (
  conversacion uuid not null references public.conversaciones (id) on delete cascade,
  usuaria uuid not null references public.cuentas (id) on delete cascade,
  rol text not null default 'miembro' check (rol in ('admin', 'miembro')),
  -- Primera época que puede leer (no ve lo anterior a su entrada).
  desde_epoca integer not null default 1,
  unida_en timestamptz not null default now(),
  primary key (conversacion, usuaria)
);
create index on public.miembros (usuaria);

create table public.claves_conversacion (
  conversacion uuid not null references public.conversaciones (id) on delete cascade,
  epoca integer not null,
  usuaria uuid not null references public.cuentas (id) on delete cascade,
  clave_envuelta text not null check (length(clave_envuelta) <= 200),
  primary key (conversacion, epoca, usuaria)
);
create index on public.claves_conversacion (usuaria);

create table public.mensajes (
  id bigint generated always as identity primary key,
  conversacion uuid not null references public.conversaciones (id) on delete cascade,
  epoca integer not null,
  de uuid not null default auth.uid() references public.cuentas (id) on delete cascade,
  cifrado text not null check (length(cifrado) <= 12000),
  creado_en timestamptz not null default now()
);
create index on public.mensajes (conversacion, id desc);

-- ------------------------------------------------------------ ayudantes

create function public.es_miembro (p_conversacion uuid, p_usuaria uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.miembros
    where conversacion = p_conversacion and usuaria = p_usuaria
  );
$$;

create function public.hay_bloqueo (a uuid, b uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.bloqueos
    where (usuaria = a and bloqueada = b) or (usuaria = b and bloqueada = a)
  );
$$;

create function public.son_contactos (a uuid, b uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.contactos where usuaria = a and contacto = b);
$$;

create function public.puede_leer (p_conversacion uuid, p_epoca integer)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.miembros
    where conversacion = p_conversacion
      and usuaria = (select auth.uid())
      and desde_epoca <= p_epoca
  );
$$;

-- Se puede escribir si es integrante, usa la época actual, no hay rotación
-- pendiente y, en un chat directo, nadie bloqueó a nadie.
create function public.puede_escribir (p_conversacion uuid, p_epoca integer)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1
    from public.conversaciones c
    join public.miembros m on m.conversacion = c.id and m.usuaria = (select auth.uid())
    where c.id = p_conversacion
      and c.epoca = p_epoca
      and not c.requiere_rotacion
      and (c.tipo = 'grupo' or not public.hay_bloqueo(c.par_menor, c.par_mayor))
  );
$$;

-- Comprueba que p_claves ({usuaria: clave_envuelta}) trae exactamente una
-- clave por integrante, y las guarda para la época.
create function public.guardar_claves (
  p_conversacion uuid, p_epoca integer, p_claves jsonb
) returns void language plpgsql security definer set search_path = '' as $$
declare
  integrantes uuid[];
  recibidas uuid[];
begin
  if jsonb_typeof(p_claves) is distinct from 'object' then
    raise exception 'Faltan las claves' using errcode = '22023';
  end if;
  select coalesce(array_agg(usuaria order by usuaria), '{}') into integrantes
    from public.miembros where conversacion = p_conversacion;
  select coalesce(array_agg(k::uuid order by k::uuid), '{}') into recibidas
    from jsonb_object_keys(p_claves) k;
  if integrantes is distinct from recibidas then
    raise exception 'Las claves no coinciden con las integrantes' using errcode = '22023';
  end if;
  insert into public.claves_conversacion (conversacion, epoca, usuaria, clave_envuelta)
  select p_conversacion, p_epoca, k::uuid, p_claves ->> k
  from jsonb_object_keys(p_claves) k;
end;
$$;

-- ------------------------------------------------------------ RLS

alter table public.identidades enable row level security;
alter table public.solicitudes enable row level security;
alter table public.contactos enable row level security;
alter table public.bloqueos enable row level security;
alter table public.reportes enable row level security;
alter table public.conversaciones enable row level security;
alter table public.miembros enable row level security;
alter table public.claves_conversacion enable row level security;
alter table public.mensajes enable row level security;

revoke all on public.identidades, public.solicitudes, public.contactos,
  public.bloqueos, public.reportes, public.conversaciones, public.miembros,
  public.claves_conversacion, public.mensajes
  from anon, authenticated;

-- Identidad: cada una lee y crea la suya. No se puede cambiar: la clave
-- privada vive envuelta con la clave de cuenta, que sobrevive a la
-- recuperación. Así una sesión robada no puede reemplazar la clave pública.
create policy "leer su identidad" on public.identidades
  for select to authenticated using ((select auth.uid()) = id);
create policy "crear su identidad" on public.identidades
  for insert to authenticated with check ((select auth.uid()) = id);
grant select, insert on public.identidades to authenticated;

create policy "ver sus solicitudes" on public.solicitudes
  for select to authenticated
  using ((select auth.uid()) in (de, para));
create policy "cancelar o rechazar" on public.solicitudes
  for delete to authenticated
  using ((select auth.uid()) in (de, para));
grant select, delete on public.solicitudes to authenticated;

create policy "ver sus contactos" on public.contactos
  for select to authenticated using ((select auth.uid()) = usuaria);
grant select on public.contactos to authenticated;

create policy "ver sus bloqueos" on public.bloqueos
  for select to authenticated using ((select auth.uid()) = usuaria);
grant select on public.bloqueos to authenticated;

-- reportes: sin políticas. Solo se crean con reportar() y solo los ve el
-- equipo desde el panel.

create policy "ver sus conversaciones" on public.conversaciones
  for select to authenticated
  using (public.es_miembro(id, (select auth.uid())));
grant select on public.conversaciones to authenticated;

create policy "ver integrantes" on public.miembros
  for select to authenticated
  using (public.es_miembro(conversacion, (select auth.uid())));
grant select on public.miembros to authenticated;

create policy "ver sus claves" on public.claves_conversacion
  for select to authenticated using ((select auth.uid()) = usuaria);
grant select on public.claves_conversacion to authenticated;

create policy "leer mensajes" on public.mensajes
  for select to authenticated
  using (public.puede_leer(conversacion, epoca));
create policy "enviar mensajes" on public.mensajes
  for insert to authenticated
  with check (de = (select auth.uid()) and public.puede_escribir(conversacion, epoca));
create policy "borrar sus mensajes" on public.mensajes
  for delete to authenticated using (de = (select auth.uid()));
grant select, delete on public.mensajes to authenticated;
grant insert (conversacion, epoca, cifrado) on public.mensajes to authenticated;

-- ------------------------------------------------------------ perfiles

-- Busca a una usuaria por su nombre exacto (no hay listado ni búsqueda
-- parcial). Si te bloqueó, no aparece.
create function public.buscar_usuaria (p_usuario text)
returns table (id uuid, usuario text, clave_publica text)
language sql stable security definer set search_path = '' as $$
  select c.id, c.usuario, i.clave_publica
  from public.cuentas c
  left join public.identidades i on i.id = c.id
  where c.usuario = lower(trim(p_usuario))
    and c.id <> (select auth.uid())
    and not exists (
      select 1 from public.bloqueos b
      where b.usuaria = c.id and b.bloqueada = (select auth.uid())
    );
$$;

-- Usuario y clave pública de quienes tienen relación conmigo: contactos,
-- solicitudes en cualquier sentido, bloqueadas o compañeras de chat.
create function public.perfiles (p_ids uuid[])
returns table (id uuid, usuario text, clave_publica text)
language sql stable security definer set search_path = '' as $$
  select c.id, c.usuario, i.clave_publica
  from public.cuentas c
  left join public.identidades i on i.id = c.id
  where c.id = any (p_ids)
    and (
      c.id = (select auth.uid())
      or exists (select 1 from public.contactos x
                 where x.usuaria = (select auth.uid()) and x.contacto = c.id)
      or exists (select 1 from public.solicitudes s
                 where (s.de = (select auth.uid()) and s.para = c.id)
                    or (s.para = (select auth.uid()) and s.de = c.id))
      or exists (select 1 from public.bloqueos b
                 where b.usuaria = (select auth.uid()) and b.bloqueada = c.id)
      or exists (select 1 from public.miembros m1
                 join public.miembros m2 on m2.conversacion = m1.conversacion
                 where m1.usuaria = (select auth.uid()) and m2.usuaria = c.id)
    );
$$;

-- ------------------------------------------------------------ contactos

-- Devuelve 'enviada', 'aceptada' (ella ya te había enviado una) o
-- 'ya_contactos'. Si la otra persona te bloqueó, responde 'enviada' sin
-- guardar nada, para no revelar el bloqueo.
create function public.enviar_solicitud (p_usuario text)
returns text language plpgsql security definer set search_path = '' as $$
declare
  yo uuid := auth.uid();
  otra uuid;
begin
  if yo is null then raise exception 'Inicia sesión' using errcode = '42501'; end if;
  select id into otra from public.cuentas where usuario = lower(trim(p_usuario));
  if otra is null or otra = yo then
    raise exception 'No existe ese usuario' using errcode = 'P0002';
  end if;
  if exists (select 1 from public.bloqueos where usuaria = yo and bloqueada = otra) then
    raise exception 'Tienes bloqueado a ese usuario' using errcode = '42501';
  end if;
  if exists (select 1 from public.bloqueos where usuaria = otra and bloqueada = yo) then
    return 'enviada';
  end if;
  if public.son_contactos(yo, otra) then return 'ya_contactos'; end if;
  if exists (select 1 from public.solicitudes where de = otra and para = yo) then
    delete from public.solicitudes where de = otra and para = yo;
    insert into public.contactos (usuaria, contacto) values (yo, otra), (otra, yo)
      on conflict do nothing;
    return 'aceptada';
  end if;
  if (select count(*) from public.solicitudes where de = yo) >= 100 then
    raise exception 'Tienes demasiadas solicitudes pendientes' using errcode = '54000';
  end if;
  insert into public.solicitudes (de, para) values (yo, otra) on conflict do nothing;
  return 'enviada';
end;
$$;

create function public.responder_solicitud (p_de uuid, p_aceptar boolean)
returns void language plpgsql security definer set search_path = '' as $$
declare yo uuid := auth.uid();
begin
  delete from public.solicitudes where de = p_de and para = yo;
  if not found then
    raise exception 'La solicitud ya no existe' using errcode = 'P0002';
  end if;
  if p_aceptar and not public.hay_bloqueo(yo, p_de) then
    insert into public.contactos (usuaria, contacto) values (yo, p_de), (p_de, yo)
      on conflict do nothing;
  end if;
end;
$$;

create function public.eliminar_contacto (p_contacto uuid)
returns void language sql security definer set search_path = '' as $$
  delete from public.contactos
  where (usuaria = (select auth.uid()) and contacto = p_contacto)
     or (usuaria = p_contacto and contacto = (select auth.uid()));
$$;

-- Bloquear quita el contacto y las solicitudes. El chat directo queda, pero
-- nadie puede escribir en él mientras dure el bloqueo.
create function public.bloquear (p_usuaria uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare yo uuid := auth.uid();
begin
  if p_usuaria = yo or not exists (select 1 from public.cuentas where id = p_usuaria) then
    raise exception 'Usuario inválido' using errcode = '22023';
  end if;
  insert into public.bloqueos (usuaria, bloqueada) values (yo, p_usuaria)
    on conflict do nothing;
  perform public.eliminar_contacto(p_usuaria);
  delete from public.solicitudes
  where (de = yo and para = p_usuaria) or (de = p_usuaria and para = yo);
end;
$$;

create function public.desbloquear (p_usuaria uuid)
returns void language sql security definer set search_path = '' as $$
  delete from public.bloqueos
  where usuaria = (select auth.uid()) and bloqueada = p_usuaria;
$$;

create function public.reportar (
  p_usuaria uuid,
  p_motivo text,
  p_detalle text default null,
  p_conversacion uuid default null,
  p_mensajes jsonb default null,
  p_bloquear boolean default true
) returns void language plpgsql security definer set search_path = '' as $$
declare
  yo uuid := auth.uid();
  nombre text;
begin
  select usuario into nombre from public.cuentas where id = p_usuaria;
  if nombre is null or p_usuaria = yo then
    raise exception 'Usuario inválido' using errcode = '22023';
  end if;
  if (select count(*) from public.reportes
      where reportante = yo and creado_en > now() - interval '1 day') >= 20 then
    raise exception 'Demasiados reportes hoy' using errcode = '54000';
  end if;
  if p_conversacion is not null and not public.es_miembro(p_conversacion, yo) then
    p_conversacion := null;
  end if;
  insert into public.reportes
    (reportante, reportada, usuario_reportado, conversacion, motivo, detalle, mensajes_compartidos)
  values (yo, p_usuaria, nombre, p_conversacion, p_motivo, p_detalle, p_mensajes);
  if p_bloquear then perform public.bloquear(p_usuaria); end if;
end;
$$;

-- ------------------------------------------------------------ conversaciones

-- Chat directo con un contacto, si ya existe.
create function public.chat_directo (p_otra uuid)
returns uuid language sql stable security definer set search_path = '' as $$
  select id from public.conversaciones
  where tipo = 'directa'
    and par_menor = least((select auth.uid()), p_otra)
    and par_mayor = greatest((select auth.uid()), p_otra);
$$;

-- Crea un chat directo o un grupo. El teléfono genera el id, la clave de la
-- época 1 y la envuelve para cada integrante (incluida ella misma).
-- Solo se puede incluir a contactos que no estén bloqueados.
create function public.crear_conversacion (
  p_id uuid,
  p_tipo text,
  p_integrantes uuid[],
  p_claves jsonb,
  p_nombre_cifrado text default null
) returns uuid language plpgsql security definer set search_path = '' as $$
declare
  yo uuid := auth.uid();
  otras uuid[];
  u uuid;
begin
  if yo is null then raise exception 'Inicia sesión' using errcode = '42501'; end if;
  select coalesce(array_agg(distinct x), '{}') into otras
    from unnest(p_integrantes) x where x <> yo;
  if p_tipo = 'directa' and cardinality(otras) <> 1 then
    raise exception 'Un chat directo es entre dos personas' using errcode = '22023';
  end if;
  if p_tipo = 'grupo' and (cardinality(otras) < 1 or cardinality(otras) > 49) then
    raise exception 'Un grupo tiene entre 2 y 50 personas' using errcode = '22023';
  end if;
  foreach u in array otras loop
    if not public.son_contactos(yo, u) or public.hay_bloqueo(yo, u) then
      raise exception 'Solo puedes agregar a tus contactos' using errcode = '42501';
    end if;
  end loop;

  insert into public.conversaciones
    (id, tipo, nombre_cifrado, par_menor, par_mayor, creada_por)
  values (
    p_id, p_tipo,
    case when p_tipo = 'grupo' then p_nombre_cifrado end,
    case when p_tipo = 'directa' then least(yo, otras[1]) end,
    case when p_tipo = 'directa' then greatest(yo, otras[1]) end,
    yo
  );
  insert into public.miembros (conversacion, usuaria, rol)
  select p_id, x, case when x = yo or p_tipo = 'directa' then 'admin' else 'miembro' end
  from unnest(otras || yo) x;
  perform public.guardar_claves(p_id, 1, p_claves);
  return p_id;
end;
$$;

-- Bloquea la fila de la conversación y comprueba la época nueva.
create function public.preparar_rotacion (p_conversacion uuid, p_epoca integer)
returns public.conversaciones language plpgsql security definer set search_path = '' as $$
declare c public.conversaciones;
begin
  select * into c from public.conversaciones where id = p_conversacion for update;
  if c.id is null or not public.es_miembro(p_conversacion, auth.uid()) then
    raise exception 'No perteneces a esta conversación' using errcode = '42501';
  end if;
  if p_epoca <> c.epoca + 1 then
    raise exception 'La conversación cambió; vuelve a intentarlo' using errcode = '40001';
  end if;
  return c;
end;
$$;

create function public.terminar_rotacion (
  p_conversacion uuid, p_epoca integer, p_claves jsonb, p_nombre_cifrado text
) returns void language plpgsql security definer set search_path = '' as $$
begin
  perform public.guardar_claves(p_conversacion, p_epoca, p_claves);
  update public.conversaciones set
    epoca = p_epoca,
    nombre_cifrado = case when tipo = 'grupo' then p_nombre_cifrado end,
    requiere_rotacion = false,
    actualizada_en = now()
  where id = p_conversacion;
end;
$$;

-- Nueva clave para las integrantes actuales (después de que alguien sale,
-- o cuando se quiera). Cualquier integrante puede hacerlo.
create function public.rotar_clave (
  p_conversacion uuid, p_epoca integer, p_claves jsonb, p_nombre_cifrado text default null
) returns void language plpgsql security definer set search_path = '' as $$
begin
  perform public.preparar_rotacion(p_conversacion, p_epoca);
  perform public.terminar_rotacion(p_conversacion, p_epoca, p_claves, p_nombre_cifrado);
end;
$$;

create function public.es_admin (p_conversacion uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.miembros
    where conversacion = p_conversacion and usuaria = (select auth.uid()) and rol = 'admin');
$$;

-- Agrega contactos a un grupo (solo administradoras). Entran en una época
-- nueva: no pueden leer los mensajes anteriores.
create function public.agregar_integrantes (
  p_conversacion uuid, p_nuevas uuid[], p_epoca integer, p_claves jsonb, p_nombre_cifrado text
) returns void language plpgsql security definer set search_path = '' as $$
declare
  c public.conversaciones;
  u uuid;
  yo uuid := auth.uid();
begin
  c := public.preparar_rotacion(p_conversacion, p_epoca);
  if c.tipo <> 'grupo' or not public.es_admin(p_conversacion) then
    raise exception 'Solo una administradora puede agregar personas' using errcode = '42501';
  end if;
  foreach u in array p_nuevas loop
    if not public.son_contactos(yo, u) or public.hay_bloqueo(yo, u) then
      raise exception 'Solo puedes agregar a tus contactos' using errcode = '42501';
    end if;
  end loop;
  insert into public.miembros (conversacion, usuaria, desde_epoca)
  select p_conversacion, x, p_epoca from unnest(p_nuevas) x
  on conflict do nothing;
  if (select count(*) from public.miembros where conversacion = p_conversacion) > 50 then
    raise exception 'Un grupo tiene hasta 50 personas' using errcode = '22023';
  end if;
  perform public.terminar_rotacion(p_conversacion, p_epoca, p_claves, p_nombre_cifrado);
end;
$$;

-- Saca a alguien del grupo (solo administradoras) y rota la clave en la
-- misma operación.
create function public.quitar_integrante (
  p_conversacion uuid, p_usuaria uuid, p_epoca integer, p_claves jsonb, p_nombre_cifrado text
) returns void language plpgsql security definer set search_path = '' as $$
declare c public.conversaciones;
begin
  c := public.preparar_rotacion(p_conversacion, p_epoca);
  if c.tipo <> 'grupo' or not public.es_admin(p_conversacion) then
    raise exception 'Solo una administradora puede quitar personas' using errcode = '42501';
  end if;
  if p_usuaria = auth.uid() then
    raise exception 'Para irte usa "Salir del grupo"' using errcode = '22023';
  end if;
  delete from public.miembros where conversacion = p_conversacion and usuaria = p_usuaria;
  perform public.terminar_rotacion(p_conversacion, p_epoca, p_claves, p_nombre_cifrado);
end;
$$;

-- Salir de un grupo. Quien sale no debe elegir la clave siguiente, así que
-- se marca la conversación y la próxima integrante que escriba la rota.
create function public.salir_de_grupo (p_conversacion uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare yo uuid := auth.uid();
begin
  perform 1 from public.conversaciones
    where id = p_conversacion and tipo = 'grupo' for update;
  if not found then raise exception 'No es un grupo' using errcode = '22023'; end if;
  delete from public.miembros where conversacion = p_conversacion and usuaria = yo;
  if not found then return; end if;
  if not exists (select 1 from public.miembros where conversacion = p_conversacion) then
    delete from public.conversaciones where id = p_conversacion;
    return;
  end if;
  if not exists (select 1 from public.miembros
                 where conversacion = p_conversacion and rol = 'admin') then
    update public.miembros set rol = 'admin'
    where conversacion = p_conversacion and usuaria = (
      select usuaria from public.miembros where conversacion = p_conversacion
      order by unida_en limit 1);
  end if;
  update public.conversaciones
    set requiere_rotacion = true, actualizada_en = now()
    where id = p_conversacion;
end;
$$;

create function public.hacer_admin (p_conversacion uuid, p_usuaria uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not public.es_admin(p_conversacion) then
    raise exception 'Solo una administradora puede hacerlo' using errcode = '42501';
  end if;
  update public.miembros set rol = 'admin'
  where conversacion = p_conversacion and usuaria = p_usuaria;
end;
$$;

create function public.renombrar_grupo (p_conversacion uuid, p_epoca integer, p_nombre_cifrado text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not public.es_admin(p_conversacion) then
    raise exception 'Solo una administradora puede hacerlo' using errcode = '42501';
  end if;
  update public.conversaciones
    set nombre_cifrado = p_nombre_cifrado, actualizada_en = now()
    where id = p_conversacion and tipo = 'grupo' and epoca = p_epoca;
  if not found then
    raise exception 'La conversación cambió; vuelve a intentarlo' using errcode = '40001';
  end if;
end;
$$;

-- Actualiza el orden de la lista de chats con cada mensaje.
create function public.tocar_conversacion ()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  update public.conversaciones set actualizada_en = new.creado_en
  where id = new.conversacion;
  return new;
end;
$$;
create trigger mensaje_nuevo after insert on public.mensajes
  for each row execute function public.tocar_conversacion();

-- ------------------------------------------------------------ permisos de funciones

do $$
declare f text;
begin
  foreach f in array array[
    'es_miembro(uuid,uuid)', 'hay_bloqueo(uuid,uuid)', 'son_contactos(uuid,uuid)',
    'puede_leer(uuid,integer)', 'puede_escribir(uuid,integer)', 'es_admin(uuid)',
    'guardar_claves(uuid,integer,jsonb)', 'preparar_rotacion(uuid,integer)',
    'terminar_rotacion(uuid,integer,jsonb,text)', 'tocar_conversacion()',
    'buscar_usuaria(text)', 'perfiles(uuid[])', 'enviar_solicitud(text)',
    'responder_solicitud(uuid,boolean)', 'eliminar_contacto(uuid)', 'bloquear(uuid)',
    'desbloquear(uuid)', 'reportar(uuid,text,text,uuid,jsonb,boolean)',
    'chat_directo(uuid)', 'crear_conversacion(uuid,text,uuid[],jsonb,text)',
    'rotar_clave(uuid,integer,jsonb,text)',
    'agregar_integrantes(uuid,uuid[],integer,jsonb,text)',
    'quitar_integrante(uuid,uuid,integer,jsonb,text)', 'salir_de_grupo(uuid)',
    'hacer_admin(uuid,uuid)', 'renombrar_grupo(uuid,integer,text)'
  ] loop
    execute format('revoke execute on function public.%s from public, anon', f);
  end loop;
  -- Las que llama la app:
  foreach f in array array[
    'buscar_usuaria(text)', 'perfiles(uuid[])', 'enviar_solicitud(text)',
    'responder_solicitud(uuid,boolean)', 'eliminar_contacto(uuid)', 'bloquear(uuid)',
    'desbloquear(uuid)', 'reportar(uuid,text,text,uuid,jsonb,boolean)',
    'chat_directo(uuid)', 'crear_conversacion(uuid,text,uuid[],jsonb,text)',
    'rotar_clave(uuid,integer,jsonb,text)',
    'agregar_integrantes(uuid,uuid[],integer,jsonb,text)',
    'quitar_integrante(uuid,uuid,integer,jsonb,text)', 'salir_de_grupo(uuid)',
    'hacer_admin(uuid,uuid)', 'renombrar_grupo(uuid,integer,text)',
    -- usadas dentro de las políticas RLS:
    'es_miembro(uuid,uuid)', 'puede_leer(uuid,integer)', 'puede_escribir(uuid,integer)'
  ] loop
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;

-- ------------------------------------------------------------ tiempo real

-- Realtime respeta RLS: cada usuaria solo recibe filas que puede leer.
do $$
begin
  if not exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    create publication supabase_realtime;
  end if;
end $$;
alter publication supabase_realtime add table
  public.mensajes, public.solicitudes, public.contactos,
  public.conversaciones, public.miembros;
