-- Support Supabase's current JWT claims GUC as well as the legacy role GUC.
-- Keep import elevated only for a request authenticated as service_role.
CREATE OR REPLACE FUNCTION public.wasel_import_map_places(p_features jsonb)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'extensions'
AS $function$
DECLARE
  v_rows integer := 0;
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
    RAISE EXCEPTION 'service_role is required for OSM map import' USING ERRCODE = '42501';
  END IF;
  IF p_features IS NULL OR jsonb_typeof(p_features) <> 'array' THEN
    RAISE EXCEPTION 'p_features must be a JSON array' USING ERRCODE = '22023';
  END IF;
  IF jsonb_array_length(p_features) > 500 THEN
    RAISE EXCEPTION 'OSM import batches are limited to 500 features' USING ERRCODE = '22023';
  END IF;
  WITH parsed AS (
    SELECT e.feature, e.feature->'properties' AS props,
      ST_SetSRID(ST_GeomFromGeoJSON((e.feature->'geometry')::text), 4326) AS raw_geom
    FROM jsonb_array_elements(p_features) AS e(feature)
  ),
  normalized AS (
    SELECT
      CASE lower(NULLIF(props->>'osm_type',''))
        WHEN 'node' THEN 'N' WHEN 'way' THEN 'W' WHEN 'relation' THEN 'R'
        WHEN 'n' THEN 'N' WHEN 'w' THEN 'W' WHEN 'r' THEN 'R'
        ELSE NULL END AS osm_type,
      NULLIF(props->>'osm_id','')::bigint AS osm_id,
      COALESCE(NULLIF(props->>'place_type',''),NULLIF(props->>'amenity',''),
        NULLIF(props->>'shop',''),NULLIF(props->>'tourism',''),
        NULLIF(props->>'leisure',''),CASE WHEN props ? 'house_number' THEN 'address' END,
        'feature') AS place_type,
      NULLIF(props->>'name','') AS name,
      NULLIF(props->>'name_ar','') AS name_ar,
      NULLIF(props->>'name_en','') AS name_en,
      jsonb_strip_nulls(jsonb_build_object(
        'house_number',NULLIF(props->>'house_number',''),
        'street',NULLIF(props->>'street',''),'suburb',NULLIF(props->>'suburb',''),
        'district',NULLIF(props->>'district',''),'city',NULLIF(props->>'city',''),
        'postcode',NULLIF(props->>'postcode',''))) AS address_parts,
      lower(trim(concat_ws(' ',props->>'name',props->>'name_ar',props->>'name_en',
        props->>'ref',props->>'house_number',props->>'street',props->>'suburb',
        props->>'district',props->>'city',props->>'postcode',props->>'amenity',
        props->>'shop',props->>'tourism',props->>'leisure',props->>'office',
        props->>'healthcare'))) AS search_text,
      CASE WHEN GeometryType(raw_geom)='POINT' THEN raw_geom
           ELSE ST_PointOnSurface(raw_geom) END AS geom
    FROM parsed
    WHERE raw_geom IS NOT NULL AND NOT ST_IsEmpty(raw_geom)
  )
  INSERT INTO public.map_places
    (osm_type,osm_id,place_type,name,name_ar,name_en,address_parts,search_text,geom,imported_at)
  SELECT osm_type,osm_id,place_type,name,name_ar,name_en,address_parts,
    COALESCE(search_text,''),geom,now()
  FROM normalized
  WHERE osm_type IN ('N','W','R') AND osm_id IS NOT NULL
    AND geom IS NOT NULL AND NOT ST_IsEmpty(geom)
  ON CONFLICT (osm_type,osm_id) DO UPDATE
  SET place_type = CASE
        WHEN public.map_places.place_type IN ('address','feature')
          AND EXCLUDED.place_type NOT IN ('address','feature')
        THEN EXCLUDED.place_type ELSE public.map_places.place_type END,
      name = COALESCE(EXCLUDED.name,public.map_places.name),
      name_ar = COALESCE(EXCLUDED.name_ar,public.map_places.name_ar),
      name_en = COALESCE(EXCLUDED.name_en,public.map_places.name_en),
      address_parts = public.map_places.address_parts || EXCLUDED.address_parts,
      search_text = CASE
        WHEN NULLIF(EXCLUDED.search_text,'') IS NULL
          OR position(lower(EXCLUDED.search_text) in lower(COALESCE(public.map_places.search_text,''))) > 0
        THEN public.map_places.search_text
        ELSE trim(concat_ws(' ',NULLIF(public.map_places.search_text,''),EXCLUDED.search_text))
      END,
      geom = EXCLUDED.geom,
      imported_at = now();
  GET DIAGNOSTICS v_rows = ROW_COUNT;
  RETURN v_rows;
END
$function$;
REVOKE ALL ON FUNCTION public.wasel_import_map_places(jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.wasel_import_map_places(jsonb) TO service_role;