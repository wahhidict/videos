-- Enrich Supabase Auth app_metadata from server-controlled WASEL role rows.
-- Never trust user_metadata for roles; this trigger reads only the protected DB mapping.
CREATE OR REPLACE FUNCTION private.handle_auth_user_created()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_email text := COALESCE(lower(new.email), new.id::text || '@phone.wasel.invalid');
  v_phone text := COALESCE(new.phone, 'auth:' || new.id::text);
  v_name text := COALESCE(NULLIF(new.raw_user_meta_data->>'full_name',''),
                          NULLIF(new.raw_user_meta_data->>'name',''),
                          'مستخدم واصل');
  v_app_user_id uuid;
  v_roles jsonb;
BEGIN
  SELECT u.id INTO v_app_user_id
  FROM public.users u WHERE lower(u.email) = v_email LIMIT 1;

  IF v_app_user_id IS NULL THEN
    v_app_user_id := new.id;
    INSERT INTO public.users
      (id, full_name, email, phone, password_hash, is_active, is_verified,
       two_factor_enabled, two_factor_secret_enc, created_at, updated_at)
    VALUES
      (v_app_user_id, v_name, v_email, v_phone, NULL, true,
       (new.email_confirmed_at IS NOT NULL OR new.phone_confirmed_at IS NOT NULL),
       false, NULL, now(), now())
    ON CONFLICT (id) DO NOTHING;
  END IF;

  INSERT INTO private.auth_identity_map(auth_user_id, app_user_id)
  VALUES (new.id, v_app_user_id)
  ON CONFLICT (auth_user_id) DO NOTHING;

  IF NOT EXISTS (SELECT 1 FROM public.user_roles ur WHERE ur.user_id = v_app_user_id) THEN
    INSERT INTO public.user_roles(user_id, role_id)
    SELECT v_app_user_id, r.id FROM public.roles r WHERE r.code = 'CUSTOMER'
    ON CONFLICT DO NOTHING;
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.user_roles ur JOIN public.roles r ON r.id=ur.role_id
    WHERE ur.user_id=v_app_user_id AND r.code='CUSTOMER'
  ) THEN
    INSERT INTO public.customer_profiles(user_id)
    VALUES (v_app_user_id)
    ON CONFLICT (user_id) DO NOTHING;
  END IF;

  SELECT COALESCE(jsonb_agg(r.code ORDER BY r.code),'[]'::jsonb)
  INTO v_roles
  FROM public.user_roles ur JOIN public.roles r ON r.id=ur.role_id
  WHERE ur.user_id=v_app_user_id;

  UPDATE auth.users
  SET raw_app_meta_data = COALESCE(raw_app_meta_data,'{}'::jsonb)
      || jsonb_build_object('app_user_id',v_app_user_id,'roles',v_roles),
      updated_at = now()
  WHERE id = new.id;

  RETURN new;
END
$$;
