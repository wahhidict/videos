-- Add a dedicated, spatially indexed node table so route endpoint snapping
-- uses a GiST KNN lookup instead of scanning both endpoints of every road edge.
CREATE TABLE IF NOT EXISTS public.map_road_nodes (
  id bigint PRIMARY KEY,
  geom geometry(Point, 4326) NOT NULL,
  imported_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS map_road_nodes_geom_gix
  ON public.map_road_nodes USING gist (geom);

ALTER TABLE public.map_road_nodes ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.map_road_nodes FROM PUBLIC, anon, authenticated;
GRANT ALL ON TABLE public.map_road_nodes TO service_role;

CREATE OR REPLACE FUNCTION public.wasel_refresh_map_road_nodes()
RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'extensions'
AS $function$
DECLARE
  v_total bigint;
BEGIN
  WITH all_nodes AS (
    SELECT source AS id, public.st_startpoint(geom) AS geom FROM public.map_road_edges
    UNION ALL
    SELECT target AS id, public.st_endpoint(geom) AS geom FROM public.map_road_edges
  ),
  unique_nodes AS (
    SELECT DISTINCT ON (id) id, geom
    FROM all_nodes
    ORDER BY id
  )
  INSERT INTO public.map_road_nodes(id, geom, imported_at)
  SELECT id, geom, now()
  FROM unique_nodes
  ON CONFLICT (id) DO UPDATE
  SET geom = EXCLUDED.geom,
      imported_at = now();

  DELETE FROM public.map_road_nodes n
  WHERE NOT EXISTS (
    SELECT 1 FROM public.map_road_edges e
    WHERE e.source = n.id OR e.target = n.id
  );

  SELECT count(*) INTO v_total FROM public.map_road_nodes;
  RETURN v_total;
END
$function$;

REVOKE ALL ON FUNCTION public.wasel_refresh_map_road_nodes() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.wasel_refresh_map_road_nodes() TO service_role;

CREATE OR REPLACE FUNCTION public.wasel_map_route(
  p_from_lat double precision,
  p_from_lng double precision,
  p_to_lat double precision,
  p_to_lng double precision,
  p_max_snap_m integer DEFAULT 100
)
RETURNS TABLE(
  route_geojson jsonb,
  distance_m double precision,
  duration_s double precision,
  snap_from_m double precision,
  snap_to_m double precision
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'extensions'
AS $function$
DECLARE
  v_from geometry(Point, 4326);
  v_to geometry(Point, 4326);
  v_from_node bigint;
  v_to_node bigint;
  v_snap_from double precision;
  v_snap_to double precision;
  v_max_snap integer := greatest(10, least(coalesce(p_max_snap_m, 100), 100));
BEGIN
  IF p_from_lat IS NULL OR p_from_lng IS NULL
     OR p_to_lat IS NULL OR p_to_lng IS NULL
     OR p_from_lat < 33.42 OR p_from_lat > 33.62
     OR p_to_lat < 33.42 OR p_to_lat > 33.62
     OR p_from_lng < 36.15 OR p_from_lng > 36.42
     OR p_to_lng < 36.15 OR p_to_lng > 36.42 THEN
    RETURN;
  END IF;

  v_from := public.st_setsrid(public.st_makepoint(p_from_lng, p_from_lat), 4326);
  v_to := public.st_setsrid(public.st_makepoint(p_to_lng, p_to_lat), 4326);

  SELECT n.id, public.st_distance(n.geom::public.geography, v_from::public.geography)
    INTO v_from_node, v_snap_from
  FROM public.map_road_nodes n
  ORDER BY n.geom <-> v_from
  LIMIT 1;

  SELECT n.id, public.st_distance(n.geom::public.geography, v_to::public.geography)
    INTO v_to_node, v_snap_to
  FROM public.map_road_nodes n
  ORDER BY n.geom <-> v_to
  LIMIT 1;

  IF v_from_node IS NULL OR v_to_node IS NULL
     OR v_snap_from > v_max_snap OR v_snap_to > v_max_snap
     OR v_from_node = v_to_node THEN
    RETURN;
  END IF;

  RETURN QUERY
  WITH path_rows AS (
    SELECT p.path_seq, p.node, p.edge, p.cost
    FROM extensions.pgr_dijkstra(
      'select id, source, target, cost, reverse_cost from public.map_road_edges',
      v_from_node, v_to_node, true
    ) p
  ),
  path_with_previous AS (
    SELECT path_seq, node, edge, cost,
           lag(node) OVER (ORDER BY path_seq) AS previous_node
    FROM path_rows
  ),
  oriented_segments AS (
    SELECT p.path_seq,
      CASE
        WHEN e.source = p.previous_node THEN e.geom
        WHEN e.target = p.previous_node THEN public.st_reverse(e.geom)
        ELSE e.geom
      END AS geom,
      p.cost
    FROM path_with_previous p
    JOIN public.map_road_edges e ON e.id = p.edge
    WHERE p.edge <> -1
  ),
  assembled AS (
    SELECT public.st_makeline(geom ORDER BY path_seq) AS geom,
           sum(cost)::double precision AS total_cost
    FROM oriented_segments
  )
  SELECT public.st_asgeojson(a.geom)::jsonb,
         public.st_length(a.geom::public.geography),
         a.total_cost, v_snap_from, v_snap_to
  FROM assembled a
  WHERE a.geom IS NOT NULL;
END
$function$;

REVOKE ALL ON FUNCTION public.wasel_map_route(double precision,double precision,double precision,double precision,integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.wasel_map_route(double precision,double precision,double precision,double precision,integer) TO service_role;
