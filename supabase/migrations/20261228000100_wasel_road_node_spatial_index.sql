-- Persist the routable graph's distinct vertices and spatially index them.
-- Keep raw road data and vertices inaccessible to client roles.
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
    SELECT source AS id, public.st_startpoint(geom) AS geom
    FROM public.map_road_edges
    UNION ALL
    SELECT target AS id, public.st_endpoint(geom) AS geom
    FROM public.map_road_edges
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

-- Replace per-request full graph endpoint scans with an indexed nearest-node KNN query.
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

-- Maintain the node index whenever a future OSM graph batch is imported.
CREATE OR REPLACE FUNCTION public.wasel_import_map_road_edge_batch(p_edges jsonb)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'extensions'
AS $function$
DECLARE
  v_rows integer := 0;
  v_expected integer;
  v_claims jsonb;
BEGIN
  BEGIN
    v_claims := NULLIF(current_setting('request.jwt.claims', true), '')::jsonb;
  EXCEPTION WHEN others THEN
    v_claims := '{}'::jsonb;
  END;
  IF NOT (
    current_setting('request.jwt.claim.role', true) = 'service_role'
    OR v_claims->>'role' = 'service_role'
  ) THEN
    RAISE EXCEPTION 'service_role is required for OSM road graph import' USING ERRCODE = '42501';
  END IF;
  IF p_edges IS NULL OR jsonb_typeof(p_edges) <> 'array' THEN
    RAISE EXCEPTION 'p_edges must be a JSON array' USING ERRCODE = '22023';
  END IF;
  v_expected := jsonb_array_length(p_edges);
  IF v_expected = 0 OR v_expected > 500 THEN
    RAISE EXCEPTION 'OSM road import batches must contain between 1 and 500 edges' USING ERRCODE = '22023';
  END IF;

  WITH parsed AS (
    SELECT
      NULLIF(e.feature->'properties'->>'osm_way_id','')::bigint AS osm_way_id,
      NULLIF(e.feature->'properties'->>'segment_no','')::integer AS segment_no,
      NULLIF(e.feature->'properties'->>'source','')::bigint AS source,
      NULLIF(e.feature->'properties'->>'target','')::bigint AS target,
      NULLIF(e.feature->'properties'->>'cost','')::double precision AS cost,
      NULLIF(e.feature->'properties'->>'reverse_cost','')::double precision AS reverse_cost,
      NULLIF(e.feature->'properties'->>'highway','') AS highway,
      NULLIF(e.feature->'properties'->>'road_name','') AS road_name,
      NULLIF(e.feature->'properties'->>'maxspeed_kph','')::numeric AS maxspeed_kph,
      ST_SetSRID(ST_GeomFromGeoJSON((e.feature->'geometry')::text),4326) AS geom
    FROM jsonb_array_elements(p_edges) AS e(feature)
  ),
  valid AS (
    SELECT *
    FROM parsed
    WHERE osm_way_id > 0
      AND segment_no >= 0
      AND source > 0 AND target > 0 AND source <> target
      AND (cost > 0 OR cost = -1)
      AND (reverse_cost > 0 OR reverse_cost = -1)
      AND (cost > 0 OR reverse_cost > 0)
      AND highway = ANY(ARRAY[
        'motorway','motorway_link','trunk','trunk_link','primary','primary_link',
        'secondary','secondary_link','tertiary','tertiary_link','unclassified',
        'residential','living_street','service','road','track'
      ])
      AND (maxspeed_kph IS NULL OR maxspeed_kph BETWEEN 5 AND 130)
      AND GeometryType(geom) = 'LINESTRING'
      AND ST_NPoints(geom) = 2
      AND ST_Length(geom::geography) BETWEEN 0.9 AND 1000
      AND ST_X(ST_StartPoint(geom)) BETWEEN 36.15 AND 36.42
      AND ST_Y(ST_StartPoint(geom)) BETWEEN 33.42 AND 33.62
      AND ST_X(ST_EndPoint(geom)) BETWEEN 36.15 AND 36.42
      AND ST_Y(ST_EndPoint(geom)) BETWEEN 33.42 AND 33.62
  )
  INSERT INTO public.map_road_edges
    (osm_way_id,segment_no,source,target,cost,reverse_cost,highway,road_name,maxspeed_kph,geom,imported_at)
  SELECT osm_way_id,segment_no,source,target,cost,reverse_cost,highway,road_name,maxspeed_kph,geom,now()
  FROM valid
  ON CONFLICT (osm_way_id,segment_no) DO UPDATE
  SET source=EXCLUDED.source,
      target=EXCLUDED.target,
      cost=EXCLUDED.cost,
      reverse_cost=EXCLUDED.reverse_cost,
      highway=EXCLUDED.highway,
      road_name=EXCLUDED.road_name,
      maxspeed_kph=EXCLUDED.maxspeed_kph,
      geom=EXCLUDED.geom,
      imported_at=now();

  GET DIAGNOSTICS v_rows = ROW_COUNT;
  IF v_rows <> v_expected THEN
    RAISE EXCEPTION 'OSM road batch rejected: imported % of % edges', v_rows, v_expected
      USING ERRCODE = '22023';
  END IF;

  WITH batch_edges AS (
    SELECT e.source,e.target,e.geom
    FROM public.map_road_edges e
    JOIN jsonb_array_elements(p_edges) AS input(feature)
      ON e.osm_way_id = NULLIF(input.feature->'properties'->>'osm_way_id','')::bigint
     AND e.segment_no = NULLIF(input.feature->'properties'->>'segment_no','')::integer
  ),
  nodes AS (
    SELECT source AS id, public.st_startpoint(geom) AS geom FROM batch_edges
    UNION ALL
    SELECT target AS id, public.st_endpoint(geom) AS geom FROM batch_edges
  ),
  unique_nodes AS (
    SELECT DISTINCT ON (id) id,geom FROM nodes ORDER BY id
  )
  INSERT INTO public.map_road_nodes(id,geom,imported_at)
  SELECT id,geom,now() FROM unique_nodes
  ON CONFLICT (id) DO UPDATE
  SET geom=EXCLUDED.geom, imported_at=now();

  RETURN v_rows;
END
$function$;

REVOKE ALL ON FUNCTION public.wasel_import_map_road_edge_batch(jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.wasel_import_map_road_edge_batch(jsonb) TO service_role;
