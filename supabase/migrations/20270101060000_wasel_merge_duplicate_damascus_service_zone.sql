-- Merge the duplicate Damascus test zone into the canonical Damascus zone.
-- The two polygons and delivery fee were verified equal before this migration.
-- Keep the duplicate row inactive for audit/history; preserve all dependent records.
DO $$
DECLARE
  v_canonical CONSTANT uuid := 'e074c0b9-2f29-40fa-b5d8-e8009788ea85';
  v_duplicate CONSTANT uuid := 'a8577721-f6f7-4272-92f1-e51b9f610cb6';
  v_same_polygon boolean;
  v_same_fee boolean;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.service_zones
    WHERE id = v_canonical AND city_name = 'دمشق' AND is_active = true
  ) THEN
    RAISE EXCEPTION 'CANONICAL_DAMASCUS_ZONE_NOT_ACTIVE';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.service_zones
    WHERE id = v_duplicate AND city_name = 'دمشق'
  ) THEN
    RETURN;
  END IF;

  SELECT ST_Equals(a.coverage_polygon::geometry, b.coverage_polygon::geometry),
         a.base_delivery_fee = b.base_delivery_fee
    INTO v_same_polygon, v_same_fee
    FROM public.service_zones a
    JOIN public.service_zones b ON b.id = v_duplicate
   WHERE a.id = v_canonical;

  IF v_same_polygon IS DISTINCT FROM true OR v_same_fee IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'DAMASCUS_ZONE_GEOMETRY_OR_FEE_MISMATCH';
  END IF;

  UPDATE public.addresses
     SET zone_id = v_canonical
   WHERE zone_id = v_duplicate;

  UPDATE public.customer_profiles
     SET default_zone_id = v_canonical
   WHERE default_zone_id = v_duplicate;

  UPDATE public.driver_profiles
     SET zone_id = v_canonical,
         is_available_for_dispatch = false,
         is_online = false
   WHERE zone_id = v_duplicate;

  UPDATE public.restaurants
     SET zone_id = v_canonical
   WHERE zone_id = v_duplicate;

  UPDATE public.orders
     SET zone_id = v_canonical
   WHERE zone_id = v_duplicate;

  UPDATE public.service_zones
     SET is_active = false,
         name_ar = 'دمشق - منطقة اختبار مدمجة'
   WHERE id = v_duplicate;
END
$$;