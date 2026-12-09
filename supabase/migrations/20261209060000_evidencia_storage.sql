-- Audios de evidencia para enviar a los contactos de confianza.
--
-- La app sube el audio a un bucket PRIVADO, en la carpeta <id de la usuaria>,
-- y crea un enlace firmado que vence a los 7 días. Ese enlace se manda por
-- SMS o WhatsApp junto con la huella SHA-256 del archivo, para que se pueda
-- comprobar que nadie lo modificó.
--
-- Privacidad:
--   * Nadie puede listar ni leer el bucket sin sesión; solo con el enlace
--     firmado se oye ese único audio, y solo hasta que vence.
--   * Cada usuaria solo sube, lee y reemplaza archivos de su propia carpeta.
--   * Límite de 50 MB por archivo y solo formatos de audio.

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'evidencia', 'evidencia', false, 52428800,
  array['audio/mp4', 'audio/m4a', 'audio/x-m4a', 'audio/aac', 'audio/mpeg']
)
on conflict (id) do update
  set public = false,
      file_size_limit = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "evidencia: subir en carpeta propia" on storage.objects;
create policy "evidencia: subir en carpeta propia"
  on storage.objects for insert to authenticated
  with check (
    bucket_id = 'evidencia'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );

-- Necesaria para crear el enlace firmado y para reemplazar (upsert).
drop policy if exists "evidencia: leer carpeta propia" on storage.objects;
create policy "evidencia: leer carpeta propia"
  on storage.objects for select to authenticated
  using (
    bucket_id = 'evidencia'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );

drop policy if exists "evidencia: reemplazar en carpeta propia" on storage.objects;
create policy "evidencia: reemplazar en carpeta propia"
  on storage.objects for update to authenticated
  using (
    bucket_id = 'evidencia'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  )
  with check (
    bucket_id = 'evidencia'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );
