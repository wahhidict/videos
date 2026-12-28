CREATE OR REPLACE FUNCTION public.wasel_admin_upsert_service_zone(p_zone_id uuid, p_city_name text, p_name_ar text, p_base_delivery_fee numeric, p_center_lat double precision, p_center_lng double precision, p_polygon_geojson text, p_is_active boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private', 'auth', 'extensions'
AS $function$
DECLARE
  v_actor_id uuid := private.current_app_user_id();
  v_polygon public.geometry;
  v_center public.geography;
  v_zone_id uuid;
  v_previous jsonb;
  v_request_ref text := gen_random_uuid()::text;
BEGIN
  IF auth.uid() IS NULL OR v_actor_id IS NULL
     OR NOT (private.has_role('ADMIN') OR private.has_role('SUPER_ADMIN')) THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED' USING ERRCODE = '42501';
  END IF;
  IF p_city_name IS NULL OR length(btrim(p_city_name)) < 2 OR length(p_city_name) > 120
     OR p_name_ar IS NULL OR length(btrim(p_name_ar)) < 2 OR length(p_name_ar) > 160
     OR p_base_delivery_fee IS NULL OR p_base_delivery_fee < 0 OR p_base_delivery_fee > 1000000000
     OR p_center_lat IS NULL OR p_center_lng IS NULL
     OR p_center_lat NOT BETWEEN -90 AND 90 OR p_center_lng NOT BETWEEN -180 AND 180
     OR p_center_lat::text IN ('NaN','Infinity','-Infinity')
     OR p_center_lng::text IN ('NaN','Infinity','-Infinity')
     OR p_polygon_geojson IS NULL OR length(p_polygon_geojson) > 200000
     OR p_is_active IS NULL THEN
    RAISE EXCEPTION 'INVALID_SERVICE_ZONE_INPUT' USING ERRCODE = '22023';
  END IF;

  BEGIN
    v_polygon := ST_SetSRID(ST_GeomFromGeoJSON(p_polygon_geojson), 4326);
  EXCEPTION WHEN OTHERS THEN
    RAISE EXCEPTION 'INVALID_SERVICE_ZONE_GEOJSON' USING ERRCODE = '22023';
  END;

  IF ST_GeometryType(v_polygon) <> 'ST_Polygon'
     OR NOT ST_IsValid(v_polygon)
     OR ST_Area(ST_Multi(v_polygon)::public.geography) <= 0 THEN
    RAISE EXCEPTION 'SERVICE_ZONE_MUST_BE_VALID_POLYGON' USING ERRCODE = '22023';
  END IF;

  v_center := ST_SetSRID(ST_MakePoint(p_center_lng,p_center_lat),4326)::public.geography;
  IF NOT ST_Covers(v_polygon, v_center::public.geometry) THEN
    RAISE EXCEPTION 'SERVICE_ZONE_CENTER_MUST_BE_INSIDE_POLYGON' USING ERRCODE = '22023';
  END IF;

  IF p_is_active AND EXISTS (
    SELECT 1 FROM public.restaurants r
     WHERE r.zone_id = p_zone_id
       AND r.status = 'ACTIVE'
       AND r.deleted_at IS NULL
       AND NOT ST_Covers(v_polygon, r.location::public.geometry)
  ) THEN
    RAISE EXCEPTION 'ACTIVE_RESTAURANT_OUTSIDE_PROPOSED_ZONE' USING ERRCODE = '22023';
  END IF;

  IF p_zone_id IS NULL THEN
    INSERT INTO public.service_zones
      (city_name,name_ar,coverage_polygon,center_point,base_delivery_fee,is_active)
    VALUES
      (btrim(p_city_name),btrim(p_name_ar),ST_Multi(v_polygon)::public.geography,
       v_center,p_base_delivery_fee,p_is_active)
    RETURNING id INTO v_zone_id;
    v_previous := NULL;
  ELSE
    SELECT jsonb_build_object(
      'city_name',city_name,'name_ar',name_ar,
      'base_delivery_fee',base_delivery_fee,'is_active',is_active
    ) INTO v_previous
    FROM public.service_zones WHERE id = p_zone_id FOR UPDATE;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'SERVICE_ZONE_NOT_FOUND' USING ERRCODE = 'P0002';
    END IF;

    UPDATE public.service_zones
       SET city_name = btrim(p_city_name),
           name_ar = btrim(p_name_ar),
           coverage_polygon = ST_Multi(v_polygon)::public.geography,
           center_point = v_center,
           base_delivery_fee = p_base_delivery_fee,
           is_active = p_is_active
     WHERE id = p_zone_id;
    v_zone_id := p_zone_id;
  END IF;

  INSERT INTO public.audit_logs
    (actor_user_id,action_type,entity_type,entity_id,previous_value,new_value,reason,request_reference)
  VALUES
    (v_actor_id,'SERVICE_ZONE_UPSERTED','service_zones',v_zone_id::text,
     v_previous::text,
     jsonb_build_object('city_name',p_city_name,'name_ar',p_name_ar,
       'base_delivery_fee',p_base_delivery_fee,'is_active',p_is_active)::text,
     'تم إنشاء/تعديل نطاق الخدمة مع التحقق من المضلع ونقطة المركز.',
     v_request_ref);

  RETURN jsonb_build_object('id',v_zone_id,'isActive',p_is_active,'coverageConfigured',true);
END
$function$
