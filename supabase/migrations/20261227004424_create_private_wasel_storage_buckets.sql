-- WASEL Supabase Storage buckets
-- Private by default. Upload/download must be mediated by the NestJS backend.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values
  ('wasel-menu-images', 'wasel-menu-images', false, 8388608, array['image/jpeg','image/png','image/webp']),
  ('wasel-restaurant-assets', 'wasel-restaurant-assets', false, 8388608, array['image/jpeg','image/png','image/webp']),
  ('wasel-user-attachments', 'wasel-user-attachments', false, 10485760, array['image/jpeg','image/png','image/webp','application/pdf'])
on conflict (id) do update
set public = excluded.public,
    file_size_limit = excluded.file_size_limit,
    allowed_mime_types = excluded.allowed_mime_types;
