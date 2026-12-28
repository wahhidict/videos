-- Require real owner contact details before a restaurant can be approved.
-- Keep incomplete demo/test restaurants archived from customer discovery, not deleted.
CREATE OR REPLACE FUNCTION public.wasel_admin_review_restaurant(
  p_restaurant_id uuid,
  p_decision text,
  p_reason text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'private', 'auth', 'extensions'
AS $function$
DECLARE
  v_actor_id uuid := private.current_app_user_id();
  v_restaurant public.restaurants%ROWTYPE;
  v_owner_phone text;
  v_phone_digits text;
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

  IF p_decision = 'APPROVE' THEN
    IF v_restaurant.status <> 'PENDING_REVIEW' THEN
      RAISE EXCEPTION 'RESTAURANT_NOT_PENDING_REVIEW' USING ERRCODE = '22023';
    END IF;

    SELECT u.phone INTO v_owner_phone
      FROM public.users u
     WHERE u.id = v_restaurant.owner_user_id;
    v_phone_digits := regexp_replace(coalesce(v_owner_phone, ''), '[^0-9]', '', 'g');

    IF length(v_phone_digits) < 7 OR length(v_phone_digits) > 15
       OR coalesce(v_owner_phone, '') ~* '(demo|test|placeholder|غير متوفر|تجريبي)' THEN
      RAISE EXCEPTION 'RESTAURANT_OWNER_PHONE_REQUIRED' USING ERRCODE = '22023';
    END IF;

    IF v_restaurant.address_text IS NULL
       OR length(btrim(v_restaurant.address_text)) < 8
       OR btrim(v_restaurant.address_text) ~* '(demo|test|placeholder|موقع تجريبي|غير محدد|عنوان تجريبي)' THEN
      RAISE EXCEPTION 'RESTAURANT_REAL_ADDRESS_REQUIRED' USING ERRCODE = '22023';
    END IF;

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

  v_next_status := CASE WHEN p_decision = 'APPROVE' THEN 'ACTIVE' ELSE 'SUSPENDED' END;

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
$function$;
