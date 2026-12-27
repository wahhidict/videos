-- Securely separate pre-provisioned account claiming from public sign-up.
-- Existing privileged profiles are never linked by an unverified email match.
CREATE TABLE IF NOT EXISTS private.auth_claim_invites (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  app_user_id uuid NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  email text NOT NULL,
  token_hash text NOT NULL UNIQUE CHECK (token_hash ~ '^[0-9a-f]{64}$'),
  expires_at timestamptz NOT NULL,
  claimed_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT auth_claim_invites_app_user_id_key UNIQUE (app_user_id),
  CONSTRAINT auth_claim_invites_email_lowercase CHECK (email = lower(email))
);

ALTER TABLE private.auth_claim_invites ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE private.auth_claim_invites FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE ON TABLE private.auth_claim_invites TO service_role;

CREATE OR REPLACE FUNCTION private.handle_auth_user_created()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_email text := COALESCE(lower(NEW.email), NEW.id::text || '@phone.wasel.invalid');
  v_phone text := COALESCE(NEW.phone, 'auth:' || NEW.id::text);
  v_name text := COALESCE(
    NULLIF(NEW.raw_user_meta_data->>'full_name',''),
    NULLIF(NEW.raw_user_meta_data->>'name',''),
    'مستخدم واصل'
  );
  v_app_user_id uuid;
  v_roles jsonb;
BEGIN
  -- A pre-provisioned profile may represent a restaurant owner, driver or admin.
  -- Never claim it merely because a new Auth user supplied the same email.
  IF EXISTS (
    SELECT 1 FROM public.users u WHERE lower(u.email) = v_email
  ) THEN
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
  SELECT v_app_user_id, r.id
  FROM public.roles r
  WHERE r.code = 'CUSTOMER'
  ON CONFLICT DO NOTHING;

  INSERT INTO public.customer_profiles(user_id)
  VALUES (v_app_user_id)
  ON CONFLICT (user_id) DO NOTHING;

  SELECT COALESCE(jsonb_agg(r.code ORDER BY r.code),'[]'::jsonb)
  INTO v_roles
  FROM public.user_roles ur
  JOIN public.roles r ON r.id = ur.role_id
  WHERE ur.user_id = v_app_user_id;

  UPDATE auth.users
  SET raw_app_meta_data = COALESCE(raw_app_meta_data,'{}'::jsonb)
      || jsonb_build_object('app_user_id',v_app_user_id,'roles',v_roles),
      updated_at = now()
  WHERE id = NEW.id;

  RETURN NEW;
END
$function$;

CREATE OR REPLACE FUNCTION public.claim_preprovisioned_wasel_profile(p_invite_token text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_auth_user auth.users%ROWTYPE;
  v_invite private.auth_claim_invites%ROWTYPE;
  v_existing_app_user uuid;
  v_roles jsonb;
  v_token_hash text;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'AUTH_REQUIRED' USING ERRCODE = '28000';
  END IF;

  IF p_invite_token IS NULL OR length(p_invite_token) < 32 OR length(p_invite_token) > 512 THEN
    RAISE EXCEPTION 'INVALID_INVITE' USING ERRCODE = '22023';
  END IF;

  SELECT * INTO v_auth_user
  FROM auth.users
  WHERE id = auth.uid()
  FOR UPDATE;

  IF v_auth_user.id IS NULL OR v_auth_user.email_confirmed_at IS NULL THEN
    RAISE EXCEPTION 'VERIFIED_EMAIL_REQUIRED' USING ERRCODE = '42501';
  END IF;

  v_token_hash := encode(extensions.digest(convert_to(p_invite_token, 'UTF8'), 'sha256'), 'hex');

  SELECT * INTO v_invite
  FROM private.auth_claim_invites
  WHERE token_hash = v_token_hash
    AND lower(email) = lower(v_auth_user.email)
    AND claimed_at IS NULL
    AND expires_at > now()
  FOR UPDATE;

  IF v_invite.id IS NULL THEN
    RAISE EXCEPTION 'INVALID_OR_EXPIRED_INVITE' USING ERRCODE = '42501';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.users u
    WHERE u.id = v_invite.app_user_id
      AND lower(u.email) = lower(v_auth_user.email)
      AND u.is_active = true
  ) THEN
    RAISE EXCEPTION 'PROFILE_NOT_ELIGIBLE' USING ERRCODE = '42501';
  END IF;

  SELECT app_user_id INTO v_existing_app_user
  FROM private.auth_identity_map
  WHERE auth_user_id = v_auth_user.id;

  IF v_existing_app_user IS NOT NULL AND v_existing_app_user <> v_invite.app_user_id THEN
    RAISE EXCEPTION 'AUTH_IDENTITY_ALREADY_LINKED' USING ERRCODE = '23505';
  END IF;

  IF EXISTS (
    SELECT 1 FROM private.auth_identity_map
    WHERE app_user_id = v_invite.app_user_id
      AND auth_user_id <> v_auth_user.id
  ) THEN
    RAISE EXCEPTION 'PROFILE_ALREADY_CLAIMED' USING ERRCODE = '23505';
  END IF;

  INSERT INTO private.auth_identity_map(auth_user_id, app_user_id)
  VALUES (v_auth_user.id, v_invite.app_user_id)
  ON CONFLICT (auth_user_id) DO UPDATE
    SET app_user_id = EXCLUDED.app_user_id;

  UPDATE private.auth_claim_invites
  SET claimed_at = now()
  WHERE id = v_invite.id;

  SELECT COALESCE(jsonb_agg(r.code ORDER BY r.code),'[]'::jsonb)
  INTO v_roles
  FROM public.user_roles ur
  JOIN public.roles r ON r.id = ur.role_id
  WHERE ur.user_id = v_invite.app_user_id;

  UPDATE auth.users
  SET raw_app_meta_data = COALESCE(raw_app_meta_data,'{}'::jsonb)
      || jsonb_build_object('app_user_id',v_invite.app_user_id,'roles',v_roles),
      updated_at = now()
  WHERE id = v_auth_user.id;

  RETURN jsonb_build_object(
    'app_user_id', v_invite.app_user_id,
    'roles', v_roles,
    'claimed', true
  );
END
$function$;

REVOKE ALL ON FUNCTION public.claim_preprovisioned_wasel_profile(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.claim_preprovisioned_wasel_profile(text) TO authenticated;
