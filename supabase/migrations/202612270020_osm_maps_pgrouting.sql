-- WASEL OSM-native map infrastructure.
-- Map data is public OSM-derived data; operational queries stay in Supabase.
-- The road graph is intentionally empty until the controlled OSM import is run.

create schema if not exists extensions;

create extension if not exists pgrouting with schema extensions;
create extension if not exists pg_trgm with schema extensions;

grant usage on schema extensions to service_role;

create table if not exists public.map_road_edges (
  id bigint generated always as identity primary key,
  osm_way_id bigint not null,
  segment_no integer not null default 0,
  source bigint not null,
  target bigint not null,
  cost double precision not null check (cost >= 0),
  reverse_cost double precision not null check (reverse_cost >= 0 or reverse_cost = -1),
  highway text not null,
  road_name text,
  maxspeed_kph integer check (maxspeed_kph is null or maxspeed_kph > 0),
  geom geometry(LineString, 4326) not null,
  imported_at timestamptz not null default now(),
  unique (osm_way_id, segment_no)
);

create index if not exists map_road_edges_geom_gix
  on public.map_road_edges using gist (geom);
create index if not exists map_road_edges_source_idx
  on public.map_road_edges (source);
create index if not exists map_road_edges_target_idx
  on public.map_road_edges (target);
create index if not exists map_road_edges_highway_idx
  on public.map_road_edges (highway);

create table if not exists public.map_places (
  id bigint generated always as identity primary key,
  osm_type text not null check (osm_type in ('N', 'W', 'R')),
  osm_id bigint not null,
  place_type text not null,
  name text,
  name_ar text,
  name_en text,
  address_parts jsonb not null default '{}'::jsonb,
  search_text text generated always as (
    lower(concat_ws(' ', name, name_ar, name_en,
      address_parts->>'city', address_parts->>'district',
      address_parts->>'street'))
  ) stored,
  geom geometry(Geometry, 4326) not null,
  imported_at timestamptz not null default now(),
  unique (osm_type, osm_id)
);

create index if not exists map_places_geom_gix
  on public.map_places using gist (geom);
create index if not exists map_places_search_trgm_gix
  on public.map_places using gin (search_text extensions.gin_trgm_ops);
create index if not exists map_places_type_idx
  on public.map_places (place_type);

alter table public.map_road_edges enable row level security;
alter table public.map_places enable row level security;

comment on table public.map_road_edges is
  'OSM-derived routable road graph for pgRouting. Empty until regional OSM import.';
comment on table public.map_places is
  'OSM-derived local place/address index for in-database search and reverse geocoding.';
