-- Static OSM map assets are public reference data; writes remain service-role only.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'wasel-map-assets',
  'wasel-map-assets',
  true,
  104857600,
  array['application/vnd.pmtiles','application/octet-stream','application/json','application/x-protobuf']
)
on conflict (id) do update
set public = excluded.public,
    file_size_limit = excluded.file_size_limit,
    allowed_mime_types = excluded.allowed_mime_types;
