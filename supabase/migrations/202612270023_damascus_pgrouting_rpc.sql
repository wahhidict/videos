-- Server-only OSM road routing through pgRouting.
-- The graph remains empty until the reviewed Damascus OSM import is loaded.
-- No straight-line fallback is returned as a route.

create or replace function public.wasel_map_route(
  p_from_lat double precision,
  p_from_lng double precision,
  p_to_lat double precision,
  p_to_lng double precision,
  p_max_snap_m integer default 1500
)
returns table (
  route_geojson jsonb,
  distance_m double precision,
  duration_s double precision,
  snap_from_m double precision,
  snap_to_m double precision
)
language plpgsql
stable
security definer
set search_path = pg_catalog, public, extensions
as $$
declare
  v_from geometry(Point, 4326);
  v_to geometry(Point, 4326);
  v_from_node bigint;
  v_to_node bigint;
  v_snap_from double precision;
  v_snap_to double precision;
  v_max_snap integer := greatest(100, least(coalesce(p_max_snap_m, 1500), 3000));
begin
  if p_from_lat is null or p_from_lng is null
     or p_to_lat is null or p_to_lng is null
     or p_from_lat < 33.42 or p_from_lat > 33.62
     or p_to_lat < 33.42 or p_to_lat > 33.62
     or p_from_lng < 36.15 or p_from_lng > 36.42
     or p_to_lng < 36.15 or p_to_lng > 36.42 then
    return;
  end if;

  v_from := public.st_setsrid(public.st_makepoint(p_from_lng, p_from_lat), 4326);
  v_to := public.st_setsrid(public.st_makepoint(p_to_lng, p_to_lat), 4326);

  -- Snap only to actual graph vertices. A distant snap is not a valid route.
  select candidates.node_id,
         public.st_distance(candidates.node_geom::public.geography, v_from::public.geography)
    into v_from_node, v_snap_from
  from (
    select source as node_id, public.st_startpoint(geom) as node_geom
    from public.map_road_edges
    union all
    select target as node_id, public.st_endpoint(geom) as node_geom
    from public.map_road_edges
  ) candidates
  order by public.st_distance(candidates.node_geom::public.geography, v_from::public.geography)
  limit 1;

  select candidates.node_id,
         public.st_distance(candidates.node_geom::public.geography, v_to::public.geography)
    into v_to_node, v_snap_to
  from (
    select source as node_id, public.st_startpoint(geom) as node_geom
    from public.map_road_edges
    union all
    select target as node_id, public.st_endpoint(geom) as node_geom
    from public.map_road_edges
  ) candidates
  order by public.st_distance(candidates.node_geom::public.geography, v_to::public.geography)
  limit 1;

  if v_from_node is null or v_to_node is null
     or v_snap_from > v_max_snap or v_snap_to > v_max_snap
     or v_from_node = v_to_node then
    return;
  end if;

  return query
  with path_rows as (
    select p.path_seq, p.node, p.edge, p.cost
    from extensions.pgr_dijkstra(
      'select id, source, target, cost, reverse_cost from public.map_road_edges',
      v_from_node,
      v_to_node,
      true
    ) p
  ),
  path_with_previous as (
    select
      path_seq,
      node,
      edge,
      cost,
      lag(node) over (order by path_seq) as previous_node
    from path_rows
  ),
  oriented_segments as (
    select
      p.path_seq,
      case
        when e.source = p.previous_node then e.geom
        when e.target = p.previous_node then public.st_reverse(e.geom)
        else e.geom
      end as geom,
      p.cost
    from path_with_previous p
    join public.map_road_edges e on e.id = p.edge
    where p.edge <> -1
  ),
  assembled as (
    select
      public.st_makeline(geom order by path_seq) as geom,
      sum(cost)::double precision as total_cost
    from oriented_segments
  )
  select
    case when a.geom is null then null else public.st_asgeojson(a.geom)::jsonb end,
    case when a.geom is null then null else public.st_length(a.geom::public.geography) end,
    a.total_cost,
    v_snap_from,
    v_snap_to
  from assembled a
  where a.geom is not null;
end
$$;

revoke all on function public.wasel_map_route(double precision, double precision, double precision, double precision, integer) from public, anon, authenticated;
grant execute on function public.wasel_map_route(double precision, double precision, double precision, double precision, integer) to service_role;

comment on function public.wasel_map_route(double precision, double precision, double precision, double precision, integer) is
  'Server-only Damascus OSM road routing via pgRouting. Returns no route until a valid routable graph is imported; never substitutes straight-line distance.';
