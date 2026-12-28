-- Public test onboarding without email OTP/document uploads.
-- Test accounts remain explicitly marked and drivers still require admin approval.
ALTER TABLE public.users
  ALTER COLUMN email TYPE varchar(254);

ALTER TABLE public.users
  ADD COLUMN IF NOT EXISTS is_test_account boolean NOT NULL DEFAULT false;

CREATE OR REPLACE FUNCTION private.handle_auth_user_created()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_email text := COALESCE(lower(NEW.email), NEW.id::text || '@phone.wasel.invalid');
  v_phone text := COALESCE(NULLIF(NEW.phone,''), NULLIF(NEW.raw_user_meta_data->>'phone',''), 'auth:' || NEW.id::text);
  v_name text := COALESCE(NULLIF(NEW.raw_user_meta_data->>'full_name',''), NULLIF(NEW.raw_user_meta_data->>'name',''), 'مستخدم واصل');
  v_role text := COALESCE(NEW.raw_user_meta_data->>'wasel_role', 'CUSTOMER');
  v_app_user_id uuid := NEW.id;
  v_roles jsonb;
  v_zone_id uuid;
  v_restaurant_name text;
  v_address text;
BEGIN
  IF v_role NOT IN ('CUSTOMER', 'DRIVER', 'RESTAURANT_OWNER') THEN
    RAISE EXCEPTION 'INVALID_PUBLIC_WASEL_ROLE';
  END IF;

  IF EXISTS (SELECT 1 FROM public.users u WHERE lower(u.email) = v_email) THEN
    RAISE EXCEPTION 'EMAIL_PROFILE_EXISTS_USE_ADMIN_LINK';
  END IF;
  IF EXISTS (SELECT 1 FROM public.users u WHERE u.phone = v_phone) THEN
    RAISE EXCEPTION 'PHONE_ALREADY_REGISTERED';
  END IF;

  INSERT INTO public.users
    (id, full_name, email, phone, password_hash, is_active, is_verified,
     is_test_account, two_factor_enabled, two_factor_secret_enc, created_at, updated_at)
  VALUES
    (v_app_user_id, v_name, v_email, v_phone, NULL, true, false,
     true, false, NULL, now(), now())
  ON CONFLICT (id) DO NOTHING;

  INSERT INTO private.auth_identity_map(auth_user_id, app_user_id)
  VALUES (NEW.id, v_app_user_id) ON CONFLICT (auth_user_id) DO NOTHING;

  INSERT INTO public.user_roles(user_id, role_id)
  SELECT v_app_user_id, r.id FROM public.roles r WHERE r.code = v_role
  ON CONFLICT DO NOTHING;

  IF v_role = 'CUSTOMER' THEN
    INSERT INTO public.customer_profiles(user_id)
    VALUES (v_app_user_id) ON CONFLICT (user_id) DO NOTHING;
  ELSIF v_role = 'DRIVER' THEN
    SELECT z.id INTO v_zone_id
    FROM public.service_zones z
    WHERE z.is_active = true AND z.city_name = 'دمشق'
    ORDER BY (z.name_ar = 'دمشق - نطاق اختبار تجريبي') DESC, z.created_at
    LIMIT 1;

    INSERT INTO public.driver_profiles
      (user_id, zone_id, national_id_hash, is_online, is_available_for_dispatch)
    VALUES (v_app_user_id, v_zone_id, NULL, false, false)
    ON CONFLICT (user_id) DO NOTHING;
  ELSIF v_role = 'RESTAURANT_OWNER' THEN
    SELECT z.id INTO v_zone_id
    FROM public.service_zones z
    WHERE z.is_active = true AND z.city_name = 'دمشق'
    ORDER BY (z.name_ar = 'دمشق - نطاق اختبار تجريبي') DESC, z.created_at
    LIMIT 1;

    v_restaurant_name := COALESCE(
      NULLIF(NEW.raw_user_meta_data->>'restaurant_name',''),
      v_name || ' - مطعم'
    );
    v_address := COALESCE(
      NULLIF(NEW.raw_user_meta_data->>'restaurant_address',''),
      'دمشق - يحدد الموقع لاحقاً'
    );

    INSERT INTO public.restaurants
      (owner_user_id, zone_id, name_ar, description_ar, address_text, location,
       status, min_order_amount, delivery_fee, delivery_fee_paid_by)
    SELECT v_app_user_id, z.id, v_restaurant_name,
           'حساب تجريبي جديد - بانتظار مراجعة الإدارة',
           v_address, z.center_point,
           'PENDING_REVIEW', 0, 0, 'CUSTOMER'
    FROM public.service_zones z
    WHERE z.id = v_zone_id;
  END IF;

  SELECT COALESCE(jsonb_agg(r.code ORDER BY r.code),'[]'::jsonb) INTO v_roles
  FROM public.user_roles ur JOIN public.roles r ON r.id=ur.role_id
  WHERE ur.user_id=v_app_user_id;

  UPDATE auth.users
  SET raw_app_meta_data=COALESCE(raw_app_meta_data,'{}'::jsonb)
      || jsonb_build_object('app_user_id',v_app_user_id,'roles',v_roles),
      updated_at=now()
  WHERE id=NEW.id;

  RETURN NEW;
END
$function$;

CREATE OR REPLACE FUNCTION public.wasel_admin_review_driver(
  p_driver_id uuid,
  p_approve boolean,
  p_zone_id uuid,
  p_reason text
)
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

  SELECT dp.user_id, dp.zone_id, dp.national_id_hash, u.is_active, u.is_verified,
         COALESCE(u.is_test_account, false) AS is_test_account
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
    IF NOT v_driver.is_test_account
       AND (v_driver.national_id_hash IS NULL OR length(v_driver.national_id_hash) < 32) THEN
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
    'testAccount', v_driver.is_test_account,
    'zoneId', CASE WHEN p_approve THEN p_zone_id ELSE v_driver.zone_id END
  );
END
$function$;
