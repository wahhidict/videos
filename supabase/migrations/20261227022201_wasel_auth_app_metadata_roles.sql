-- Store server-controlled role claims in app_metadata, never user_metadata.
CREATE OR REPLACE FUNCTION private.handle_auth_user_created()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_email text := COALESCE(lower(NEW.email), NEW.id::text || '@phone.wasel.invalid');
  v_phone text := COALESCE(NEW.phone, 'auth:' || NEW.id::text);
  v_name text := COALESCE(NULLIF(NEW.raw_user_meta_data->>'full_name',''), NULLIF(NEW.raw_user_meta_data->>'name',''), 'مستخدم واصل');
  v_app_user_id uuid;
  v_roles jsonb;
BEGIN
  IF EXISTS (SELECT 1 FROM public.users u WHERE lower(u.email) = v_email) THEN
    RETURN NEW;
  END IF;

  v_app_user_id := NEW.id;
  INSERT INTO public.users
    (id, full_name, email, phone, password_hash, is_active, is_verified,
     two_factor_enabled, two_factor_secret_enc, created_at, updated_at)
  VALUES
    (v_app_user_id, v_name, v_email, v_phone, NULL, true,
     (NEW.email_confirmed_at IS NOT NULL OR NEW.phone_confirmed_at IS NOT NULL),
     false, NULL, now(), now())
  ON CONFLICT (id) DO NOTHING;

  INSERT INTO private.auth_identity_map(auth_user_id, app_user_id)
  VALUES (NEW.id, v_app_user_id)
  ON CONFLICT (auth_user_id) DO NOTHING;

  INSERT INTO public.user_roles(user_id, role_id)
  SELECT v_app_user_id, r.id FROM public.roles r WHERE r.code = 'CUSTOMER'
  ON CONFLICT DO NOTHING;

  INSERT INTO public.customer_profiles(user_id)
  VALUES (v_app_user_id)
  ON CONFLICT (user_id) DO NOTHING;

  SELECT COALESCE(jsonb_agg(r.code ORDER BY r.code), '[]'::jsonb)
  INTO v_roles
  FROM public.user_roles ur
  JOIN public.roles r ON r.id = ur.role_id
  WHERE ur.user_id = v_app_user_id;

  UPDATE auth.users
  SET raw_app_meta_data = COALESCE(raw_app_meta_data, '{}'::jsonb)
      || jsonb_build_object('app_user_id', v_app_user_id, 'roles', v_roles),
      updated_at = now()
  WHERE id = NEW.id;

  RETURN NEW;
END
$function$;
REVOKE ALL ON FUNCTION private.handle_auth_user_created() FROM PUBLIC, anon, authenticated;
