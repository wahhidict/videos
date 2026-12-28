CREATE OR REPLACE FUNCTION public.wasel_admin_review_driver(p_driver_id uuid, p_approve boolean, p_zone_id uuid, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private', 'auth', 'extensions'
AS $function$
DECLARE
  v_actor_id uuid := private.current_app_user_id();
  v_driver record;
  v_request_ref text := gen_random_uuid()::text;
BEGIN
  IF auth.uid() IS NULL OR v_actor_id IS NULL
     OR NOT (private.has_role('ADMIN') OR private.has_role('SUPER_ADMIN')) THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED' USING ERRCODE = '42501';
  END IF;
  IF p_driver_id IS NULL OR p_approve IS NULL
     OR p_reason IS NULL OR length(btrim(p_reason)) < 3 OR length(p_reason) > 500 THEN
    RAISE EXCEPTION 'INVALID_DRIVER_REVIEW' USING ERRCODE = '22023';
  END IF;

  SELECT dp.user_id, dp.zone_id, dp.national_id_hash, u.is_active, u.is_verified
    INTO v_driver
    FROM public.driver_profiles dp
    JOIN public.users u ON u.id = dp.user_id
   WHERE dp.user_id = p_driver_id
   FOR UPDATE OF dp, u;

  IF v_driver.user_id IS NULL THEN
    RAISE EXCEPTION 'DRIVER_PROFILE_NOT_FOUND' USING ERRCODE = 'P0002';
  END IF;

  IF p_approve THEN
    IF p_zone_id IS NULL OR NOT EXISTS (
      SELECT 1 FROM public.service_zones z
       WHERE z.id = p_zone_id AND z.is_active = true
         AND z.coverage_polygon IS NOT NULL
    ) THEN
      RAISE EXCEPTION 'ACTIVE_ZONE_WITH_APPROVED_COVERAGE_REQUIRED' USING ERRCODE = '22023';
    END IF;
    IF v_driver.national_id_hash IS NULL OR length(v_driver.national_id_hash) < 32 THEN
      RAISE EXCEPTION 'DRIVER_IDENTITY_VERIFICATION_INCOMPLETE' USING ERRCODE = '22023';
    END IF;

    UPDATE public.users
       SET is_active = true, is_verified = true, updated_at = now()
     WHERE id = p_driver_id;
    UPDATE public.driver_profiles
       SET zone_id = p_zone_id, is_online = false,
           is_available_for_dispatch = false
     WHERE user_id = p_driver_id;
  ELSE
    UPDATE public.users
       SET is_verified = false, updated_at = now()
     WHERE id = p_driver_id;
    UPDATE public.driver_profiles
       SET is_online = false, is_available_for_dispatch = false
     WHERE user_id = p_driver_id;
  END IF;

  INSERT INTO public.audit_logs
    (actor_user_id, action_type, entity_type, entity_id, previous_value,
     new_value, reason, request_reference)
  VALUES
    (v_actor_id,
     CASE WHEN p_approve THEN 'DRIVER_VERIFIED' ELSE 'DRIVER_REVIEW_REJECTED' END,
     'driver_profiles', p_driver_id::text,
     jsonb_build_object('is_verified', v_driver.is_verified, 'zone_id', v_driver.zone_id)::text,
     jsonb_build_object('is_verified', p_approve, 'zone_id', CASE WHEN p_approve THEN p_zone_id ELSE v_driver.zone_id END)::text,
     btrim(p_reason), v_request_ref);

  RETURN jsonb_build_object(
    'driverId', p_driver_id,
    'verified', p_approve,
    'zoneId', CASE WHEN p_approve THEN p_zone_id ELSE v_driver.zone_id END
  );
END
$function$
;
REVOKE ALL ON FUNCTION public.wasel_admin_review_driver(p_driver_id uuid, p_approve boolean, p_zone_id uuid, p_reason text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.wasel_admin_review_driver(p_driver_id uuid, p_approve boolean, p_zone_id uuid, p_reason text) TO authenticated;

CREATE OR REPLACE FUNCTION public.wasel_admin_review_restaurant(p_restaurant_id uuid, p_decision text, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private', 'auth', 'extensions'
AS $function$
DECLARE
  v_actor_id uuid := private.current_app_user_id();
  v_restaurant public.restaurants%ROWTYPE;
  v_next_status text;
  v_zone_polygon public.geometry;
  v_request_ref text := gen_random_uuid()::text;
BEGIN
  IF auth.uid() IS NULL OR v_actor_id IS NULL
     OR NOT (private.has_role('ADMIN') OR private.has_role('SUPER_ADMIN')) THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED' USING ERRCODE = '42501';
  END IF;
  IF p_restaurant_id IS NULL
     OR p_decision NOT IN ('APPROVE','REJECT','SUSPEND')
     OR p_reason IS NULL OR length(btrim(p_reason)) < 3 OR length(p_reason) > 500 THEN
    RAISE EXCEPTION 'INVALID_RESTAURANT_REVIEW' USING ERRCODE = '22023';
  END IF;

  SELECT * INTO v_restaurant
    FROM public.restaurants
   WHERE id = p_restaurant_id
   FOR UPDATE;
  IF v_restaurant.id IS NULL THEN
    RAISE EXCEPTION 'RESTAURANT_NOT_FOUND' USING ERRCODE = 'P0002';
  END IF;

  v_next_status := CASE WHEN p_decision = 'APPROVE' THEN 'ACTIVE' ELSE 'SUSPENDED' END;

  IF p_decision = 'APPROVE' THEN
    SELECT z.coverage_polygon::public.geometry INTO v_zone_polygon
      FROM public.service_zones z
     WHERE z.id = v_restaurant.zone_id
       AND z.is_active = true
       AND z.coverage_polygon IS NOT NULL
     FOR SHARE;
    IF v_zone_polygon IS NULL THEN
      RAISE EXCEPTION 'RESTAURANT_ZONE_COVERAGE_NOT_CONFIGURED' USING ERRCODE = '22023';
    END IF;
    IF NOT ST_Covers(v_zone_polygon, v_restaurant.location::public.geometry) THEN
      RAISE EXCEPTION 'RESTAURANT_OUTSIDE_SERVICE_ZONE' USING ERRCODE = '22023';
    END IF;
  END IF;

  UPDATE public.restaurants
     SET status = v_next_status,
         is_temporarily_closed = CASE WHEN p_decision = 'APPROVE' THEN is_temporarily_closed ELSE true END
   WHERE id = p_restaurant_id;

  INSERT INTO public.audit_logs
    (actor_user_id, action_type, entity_type, entity_id, previous_value,
     new_value, reason, request_reference)
  VALUES
    (v_actor_id, 'RESTAURANT_' || p_decision, 'restaurants', p_restaurant_id::text,
     v_restaurant.status, v_next_status, btrim(p_reason), v_request_ref);

  RETURN jsonb_build_object(
    'restaurantId', p_restaurant_id,
    'status', v_next_status,
    'temporarilyClosed', CASE WHEN p_decision = 'APPROVE' THEN v_restaurant.is_temporarily_closed ELSE true END
  );
END
$function$
;
REVOKE ALL ON FUNCTION public.wasel_admin_review_restaurant(p_restaurant_id uuid, p_decision text, p_reason text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.wasel_admin_review_restaurant(p_restaurant_id uuid, p_decision text, p_reason text) TO authenticated;

CREATE OR REPLACE FUNCTION public.wasel_set_restaurant_availability(p_restaurant_id uuid, p_is_temporarily_closed boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private', 'auth', 'extensions'
AS $function$
DECLARE
  v_actor_id uuid := private.current_app_user_id();
  v_previous boolean;
BEGIN
  IF auth.uid() IS NULL OR v_actor_id IS NULL
     OR p_restaurant_id IS NULL OR p_is_temporarily_closed IS NULL THEN
    RAISE EXCEPTION 'INVALID_RESTAURANT_AVAILABILITY_REQUEST' USING ERRCODE = '22023';
  END IF;

  IF NOT (private.is_restaurant_owner(p_restaurant_id)
          OR private.has_role('ADMIN') OR private.has_role('SUPER_ADMIN')) THEN
    RAISE EXCEPTION 'RESTAURANT_OWNER_OR_ADMIN_REQUIRED' USING ERRCODE = '42501';
  END IF;

  SELECT is_temporarily_closed INTO v_previous
    FROM public.restaurants
   WHERE id = p_restaurant_id
   FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'RESTAURANT_NOT_FOUND' USING ERRCODE = 'P0002';
  END IF;

  UPDATE public.restaurants
     SET is_temporarily_closed = p_is_temporarily_closed
   WHERE id = p_restaurant_id;

  RETURN jsonb_build_object(
    'restaurantId', p_restaurant_id,
    'previous', v_previous,
    'isTemporarilyClosed', p_is_temporarily_closed
  );
END
$function$
;
REVOKE ALL ON FUNCTION public.wasel_set_restaurant_availability(p_restaurant_id uuid, p_is_temporarily_closed boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.wasel_set_restaurant_availability(p_restaurant_id uuid, p_is_temporarily_closed boolean) TO authenticated;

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
     OR ST_Area(v_polygon::public.geography) <= 0 THEN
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
      (btrim(p_city_name),btrim(p_name_ar),v_polygon::public.geography,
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
           coverage_polygon = v_polygon::public.geography,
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
;
REVOKE ALL ON FUNCTION public.wasel_admin_upsert_service_zone(p_zone_id uuid, p_city_name text, p_name_ar text, p_base_delivery_fee numeric, p_center_lat double precision, p_center_lng double precision, p_polygon_geojson text, p_is_active boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.wasel_admin_upsert_service_zone(p_zone_id uuid, p_city_name text, p_name_ar text, p_base_delivery_fee numeric, p_center_lat double precision, p_center_lng double precision, p_polygon_geojson text, p_is_active boolean) TO authenticated;

CREATE OR REPLACE FUNCTION public.wasel_submit_restaurant_application(p_zone_id uuid, p_name_ar text, p_description_ar text, p_address_text text, p_lat double precision, p_lng double precision, p_min_order_amount numeric, p_delivery_fee numeric, p_delivery_fee_paid_by text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private', 'auth', 'extensions'
AS $function$
DECLARE
  v_actor_id uuid := private.current_app_user_id();
  v_location public.geography;
  v_restaurant_id uuid;
BEGIN
  IF auth.uid() IS NULL OR v_actor_id IS NULL OR NOT private.has_role('RESTAURANT_OWNER') THEN
    RAISE EXCEPTION 'RESTAURANT_OWNER_REQUIRED' USING ERRCODE = '42501';
  END IF;
  IF p_zone_id IS NULL
     OR p_name_ar IS NULL OR length(btrim(p_name_ar)) < 2 OR length(p_name_ar) > 160
     OR p_description_ar IS NULL OR length(p_description_ar) > 2000
     OR p_address_text IS NULL OR length(btrim(p_address_text)) < 3 OR length(p_address_text) > 500
     OR p_lat IS NULL OR p_lng IS NULL
     OR p_lat NOT BETWEEN -90 AND 90 OR p_lng NOT BETWEEN -180 AND 180
     OR p_lat::text IN ('NaN','Infinity','-Infinity')
     OR p_lng::text IN ('NaN','Infinity','-Infinity')
     OR p_min_order_amount IS NULL OR p_min_order_amount < 0
     OR p_delivery_fee IS NULL OR p_delivery_fee < 0
     OR p_delivery_fee_paid_by IS NULL
     OR p_delivery_fee_paid_by NOT IN ('CUSTOMER','RESTAURANT') THEN
    RAISE EXCEPTION 'INVALID_RESTAURANT_APPLICATION' USING ERRCODE = '22023';
  END IF;

  v_location := ST_SetSRID(ST_MakePoint(p_lng,p_lat),4326)::public.geography;
  IF NOT EXISTS (
    SELECT 1 FROM public.service_zones z
     WHERE z.id = p_zone_id AND z.is_active = true
       AND z.coverage_polygon IS NOT NULL
       AND ST_Covers(z.coverage_polygon::public.geometry,v_location::public.geometry)
  ) THEN
    RAISE EXCEPTION 'RESTAURANT_LOCATION_OUTSIDE_SERVICE_ZONE' USING ERRCODE = '22023';
  END IF;

  INSERT INTO public.restaurants
    (owner_user_id,zone_id,name_ar,description_ar,address_text,location,
     status,is_temporarily_closed,working_hours_json,min_order_amount,
     delivery_fee,delivery_fee_paid_by)
  VALUES
    (v_actor_id,p_zone_id,btrim(p_name_ar),btrim(p_description_ar),btrim(p_address_text),
     v_location,'PENDING_REVIEW',true,'{}'::jsonb,p_min_order_amount,
     p_delivery_fee,p_delivery_fee_paid_by)
  RETURNING id INTO v_restaurant_id;

  RETURN jsonb_build_object(
    'restaurantId',v_restaurant_id,
    'status','PENDING_REVIEW'
  );
END
$function$
;
REVOKE ALL ON FUNCTION public.wasel_submit_restaurant_application(p_zone_id uuid, p_name_ar text, p_description_ar text, p_address_text text, p_lat double precision, p_lng double precision, p_min_order_amount numeric, p_delivery_fee numeric, p_delivery_fee_paid_by text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.wasel_submit_restaurant_application(p_zone_id uuid, p_name_ar text, p_description_ar text, p_address_text text, p_lat double precision, p_lng double precision, p_min_order_amount numeric, p_delivery_fee numeric, p_delivery_fee_paid_by text) TO authenticated;

CREATE OR REPLACE FUNCTION public.wasel_create_complaint(p_order_id uuid, p_category text, p_priority text, p_description text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private', 'auth', 'extensions'
AS $function$
DECLARE
  v_actor_id uuid := private.current_app_user_id();
  v_complaint_id uuid;
BEGIN
  IF auth.uid() IS NULL OR v_actor_id IS NULL OR NOT private.has_role('CUSTOMER') THEN
    RAISE EXCEPTION 'CUSTOMER_REQUIRED' USING ERRCODE = '42501';
  END IF;
  IF p_category IS NULL OR p_category NOT IN
      ('ORDER','DELIVERY','RESTAURANT','PAYMENT','ACCOUNT','OTHER')
     OR p_priority IS NULL OR p_priority NOT IN ('LOW','MEDIUM','HIGH','CRITICAL')
     OR p_description IS NULL OR length(btrim(p_description)) < 8 OR length(p_description) > 3000 THEN
    RAISE EXCEPTION 'INVALID_COMPLAINT' USING ERRCODE = '22023';
  END IF;
  IF p_order_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.orders o
     WHERE o.id = p_order_id AND o.customer_id = v_actor_id
  ) THEN
    RAISE EXCEPTION 'ORDER_ACCESS_DENIED' USING ERRCODE = '42501';
  END IF;

  INSERT INTO public.complaints
    (order_id,customer_id,category,priority,description,status)
  VALUES
    (p_order_id,v_actor_id,p_category,p_priority,btrim(p_description),'OPEN')
  RETURNING id INTO v_complaint_id;

  RETURN jsonb_build_object('id',v_complaint_id,'status','OPEN');
END
$function$
;
REVOKE ALL ON FUNCTION public.wasel_create_complaint(p_order_id uuid, p_category text, p_priority text, p_description text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.wasel_create_complaint(p_order_id uuid, p_category text, p_priority text, p_description text) TO authenticated;

CREATE OR REPLACE FUNCTION public.wasel_admin_resolve_complaint(p_complaint_id uuid, p_status text, p_resolution_note text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private', 'auth', 'extensions'
AS $function$
DECLARE
  v_actor_id uuid := private.current_app_user_id();
  v_previous_status text;
  v_request_ref text := gen_random_uuid()::text;
BEGIN
  IF auth.uid() IS NULL OR v_actor_id IS NULL
     OR NOT (private.has_role('ADMIN') OR private.has_role('SUPER_ADMIN')) THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED' USING ERRCODE = '42501';
  END IF;
  IF p_complaint_id IS NULL OR p_status NOT IN ('IN_REVIEW','RESOLVED','CLOSED')
     OR p_resolution_note IS NULL OR length(btrim(p_resolution_note)) < 3
     OR length(p_resolution_note) > 2000 THEN
    RAISE EXCEPTION 'INVALID_COMPLAINT_RESOLUTION' USING ERRCODE = '22023';
  END IF;

  SELECT status INTO v_previous_status
    FROM public.complaints
   WHERE id = p_complaint_id
   FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'COMPLAINT_NOT_FOUND' USING ERRCODE = 'P0002';
  END IF;

  UPDATE public.complaints
     SET status = p_status,
         assigned_admin_id = v_actor_id,
         resolution_note = btrim(p_resolution_note),
         updated_at = now()
   WHERE id = p_complaint_id;

  INSERT INTO public.audit_logs
    (actor_user_id,action_type,entity_type,entity_id,previous_value,new_value,reason,request_reference)
  VALUES
    (v_actor_id,'COMPLAINT_STATUS_UPDATED','complaints',p_complaint_id::text,
     v_previous_status,p_status,btrim(p_resolution_note),v_request_ref);

  RETURN jsonb_build_object('id',p_complaint_id,'status',p_status);
END
$function$
;
REVOKE ALL ON FUNCTION public.wasel_admin_resolve_complaint(p_complaint_id uuid, p_status text, p_resolution_note text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.wasel_admin_resolve_complaint(p_complaint_id uuid, p_status text, p_resolution_note text) TO authenticated;
