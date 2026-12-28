CREATE OR REPLACE FUNCTION private.handle_auth_user_created()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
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

  -- Never silently leave an Auth identity unlinked or attach it to a legacy
  -- profile solely because an unverified email happens to match.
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

    INSERT INTO public.driver_wallets (driver_id)
    VALUES (v_app_user_id)
    ON CONFLICT (driver_id) DO NOTHING;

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
$function$
;
