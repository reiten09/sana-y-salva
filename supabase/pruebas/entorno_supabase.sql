-- Imita lo mínimo de Supabase para probar las migraciones en un Postgres
-- local: roles, auth.uid(), extensions, storage y los permisos por defecto
-- que Supabase da a anon y authenticated (los que hay que revocar).
create role anon nologin;
create role authenticated nologin;
create role service_role nologin bypassrls;
create schema auth;
create schema extensions;
create extension pgcrypto schema extensions;
create table auth.users (id uuid primary key default gen_random_uuid());
create function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
grant usage on schema auth, extensions to anon, authenticated, service_role;
grant execute on function auth.uid() to anon, authenticated;
grant usage on schema public to anon, authenticated, service_role;
-- Igual que Supabase: todo lo nuevo en public queda concedido a los roles
-- de la API. Por eso cada migración debe revocar lo que no sea público.
alter default privileges in schema public grant all on tables to anon, authenticated, service_role;
alter default privileges in schema public grant all on functions to anon, authenticated, service_role;
alter default privileges in schema public grant all on sequences to anon, authenticated, service_role;

create schema storage;
grant usage on schema storage to anon, authenticated, service_role;
create table storage.buckets (
  id text primary key, name text, public boolean, file_size_limit bigint,
  allowed_mime_types text[]);
create table storage.objects (
  id uuid primary key default gen_random_uuid(),
  bucket_id text references storage.buckets (id), name text,
  owner uuid default auth.uid(), created_at timestamptz default now(),
  unique (bucket_id, name));
alter table storage.objects enable row level security;
grant select, insert, update, delete on storage.objects to anon, authenticated, service_role;
create function storage.foldername(name text) returns text[] language sql immutable as $$
  select (string_to_array(name, '/'))[1:array_length(string_to_array(name, '/'), 1) - 1] $$;
grant execute on function storage.foldername(text) to anon, authenticated;
create publication supabase_realtime;

-- pg_net y Vault (notificaciones push): guardan lo pedido en una tabla para
-- que las pruebas lo revisen.
create schema net;
create table net.pedidos (
  id bigint generated always as identity primary key,
  url text, body jsonb, headers jsonb);
create function net.http_post(
  url text, body jsonb default '{}', params jsonb default '{}',
  headers jsonb default '{}', timeout_milliseconds int default 5000)
returns bigint language sql as $$
  insert into net.pedidos (url, body, headers) values (url, body, headers)
  returning id $$;
create schema vault;
create table vault.secrets (
  id uuid primary key default gen_random_uuid(),
  name text unique, secret text, description text);
create view vault.decrypted_secrets as
  select id, name, secret as decrypted_secret, description from vault.secrets;
create function vault.create_secret(
  new_secret text, new_name text default null, new_description text default '')
returns uuid language sql as $$
  insert into vault.secrets (name, secret, description)
  values (new_name, new_secret, new_description) returning id $$;
