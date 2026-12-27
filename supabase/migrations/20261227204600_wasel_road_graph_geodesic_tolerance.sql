-- Relax the lower geodesic edge-length bound to 0.9m.
-- One OSM segment is 0.999081m on the WGS84 spheroid but its haversine
-- distance rounds above 1.0m; rejecting it causes an otherwise valid batch
-- to fail and rollback. Upper bound and all other graph validations remain.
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
  RETURN v_rows;
END
$function$;
REVOKE ALL ON FUNCTION public.wasel_import_map_road_edge_batch(jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.wasel_import_map_road_edge_batch(jsonb) TO service_role;
