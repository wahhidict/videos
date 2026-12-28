-- Test-only coverage for the five seeded Damascus demo restaurants.
-- Reuse the already stored Damascus service polygon only after verifying every
-- restaurant assigned to the demo zone is contained by it. This is not a
-- production service-area approval; it simply makes end-to-end sandbox orders
-- testable without accepting arbitrary coordinates.
DO $$
DECLARE
  v_source geography;
BEGIN
  SELECT coverage_polygon INTO v_source
    FROM public.service_zones
   WHERE id = 'e074c0b9-2f29-40fa-b5d8-e8009788ea85'
     AND is_active = true
     AND coverage_polygon IS NOT NULL;

  IF v_source IS NULL THEN
    RAISE EXCEPTION 'Verified Damascus source polygon is unavailable';
  END IF;

  IF EXISTS (
    SELECT 1
      FROM public.restaurants r
     WHERE r.zone_id = 'a8577721-f6f7-4272-92f1-e51b9f610cb6'
       AND r.deleted_at IS NULL
       AND NOT ST_Covers(v_source::geometry, r.location::geometry)
  ) THEN
    RAISE EXCEPTION 'A demo restaurant is outside the verified source polygon';
  END IF;

  UPDATE public.service_zones
     SET coverage_polygon = v_source
   WHERE id = 'a8577721-f6f7-4272-92f1-e51b9f610cb6'
     AND coverage_polygon IS NULL;
END
$$;
