-- Bounded, read-only OSM place lookup for the Damascus launch area.
-- map_places remains inaccessible directly to anon/authenticated; these RPCs
-- expose only a small, bounded projection of imported OSM-derived data.

create or replace function public.wasel_map_search_places(
  p_query text,
  p_center_lat double precision default 33.5138,
  p_center_lng double precision default 36.2765,
  p_limit integer default 6
)
returns table (
  id bigint,
  place_type text,
  name text,
  name_ar text,
  name_en text,
  address_parts jsonb,
  latitude double precision,
  longitude double precision
)
language plpgsql
stable
security definer
set search_path = pg_catalog, public, extensions
as $$
declare
  v_query text := btrim(coalesce(p_query, ''));
  v_point geometry(Point, 4326);
  v_limit integer := greatest(1, least(coalesce(p_limit, 6), 10));
begin
  if char_length(v_query) < 2 or char_length(v_query) > 100 then
    return;
  end if;

  if p_center_lat is null or p_center_lng is null
     or p_center_lat < 33.42 or p_center_lat > 33.62
     or p_center_lng < 36.15 or p_center_lng > 36.42 then
    return;
  end if;

  v_point := public.st_setsrid(public.st_makepoint(p_center_lng, p_center_lat), 4326);

  return query
  select
    mp.id,
    mp.place_type,
    mp.name,
    mp.name_ar,
    mp.name_en,
    mp.address_parts,
    public.st_y(public.st_pointonsurface(mp.geom)) as latitude,
    public.st_x(public.st_pointonsurface(mp.geom)) as longitude
  from public.map_places mp
  where mp.search_text ilike ('%' || v_query || '%')
    and public.st_dwithin(
      mp.geom::public.geography,
      v_point::public.geography,
      20000
    )
  order by
    case
      when lower(coalesce(mp.name_ar, '')) = lower(v_query) then 0
      when lower(coalesce(mp.name, '')) = lower(v_query) then 1
      when lower(coalesce(mp.name_en, '')) = lower(v_query) then 2
      else 3
    end,
    public.st_distance(mp.geom::public.geography, v_point::public.geography)
  limit v_limit;
end;
$$;

create or replace function public.wasel_map_reverse_lookup(
  p_lat double precision,
  p_lng double precision,
  p_radius_m integer default 800
)
returns table (
  id bigint,
  place_type text,
  name text,
  name_ar text,
  name_en text,
  address_parts jsonb,
  distance_m double precision
)
language plpgsql
stable
security definer
set search_path = pg_catalog, public, extensions
as $$
declare
  v_point geometry(Point, 4326);
  v_radius integer := greatest(50, least(coalesce(p_radius_m, 800), 1000));
begin
  if p_lat is null or p_lng is null
     or p_lat < 33.42 or p_lat > 33.62
     or p_lng < 36.15 or p_lng > 36.42 then
    return;
  end if;

  v_point := public.st_setsrid(public.st_makepoint(p_lng, p_lat), 4326);

  return query
  select
    mp.id,
    mp.place_type,
    mp.name,
    mp.name_ar,
    mp.name_en,
    mp.address_parts,
    public.st_distance(mp.geom::public.geography, v_point::public.geography)
  from public.map_places mp
  where public.st_dwithin(
    mp.geom::public.geography,
    v_point::public.geography,
    v_radius
  )
  order by public.st_distance(mp.geom::public.geography, v_point::public.geography)
  limit 1;
end;
$$;

revoke all on function public.wasel_map_search_places(text, double precision, double precision, integer) from public;
revoke all on function public.wasel_map_reverse_lookup(double precision, double precision, integer) from public;
grant execute on function public.wasel_map_search_places(text, double precision, double precision, integer) to anon, authenticated;
grant execute on function public.wasel_map_reverse_lookup(double precision, double precision, integer) to anon, authenticated;

comment on function public.wasel_map_search_places(text, double precision, double precision, integer) is
  'Bounded Damascus-only read-only OSM place search. Returns at most 10 records; requires imported map_places data.';
comment on function public.wasel_map_reverse_lookup(double precision, double precision, integer) is
  'Bounded Damascus-only nearest OSM feature lookup within at most 1 km; requires imported map_places data.';
