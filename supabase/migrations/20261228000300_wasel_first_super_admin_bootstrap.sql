-- First-owner bootstrap for WASEL Supabase Auth.
-- The one-time token is stored as SHA-256 only; the raw token is never committed.
CREATE TABLE IF NOT EXISTS private.wasel_first_admin_bootstrap (
  singleton_id smallint PRIMARY KEY DEFAULT 1 CHECK (singleton_id = 1),
  token_hash text NOT NULL CHECK (token_hash ~ '^[0-9a-f]{64}$'),
  expires_at timestamptz NOT NULL,
  consumed_at timestamptz,
  consumed_by_auth_user_id uuid REFERENCES auth.users(id),
  created_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE private.wasel_first_admin_bootstrap ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE private.wasel_first_admin_bootstrap FROM PUBLIC, anon, authenticated, service_role;

INSERT INTO private.wasel_first_admin_bootstrap
  (singleton_id, token_hash, expires_at)
VALUES
  (1, '8e1e5ae756fd43abe3345b4e119ae52aba1b76a4e02763c3ede94cd68371f221',
   now() + interval '30 days')
ON CONFLICT (singleton_id) DO NOTHING;

CREATE OR REPLACE FUNCTION public.wasel_claim_first_super_admin(p_bootstrap_token text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, auth, extensions
AS $function$
DECLARE
  v_auth_id uuid := auth.uid();
  v_auth_email text;
  v_email_confirmed_at timestamptz;
  v_app_user_id uuid;
  v_roles jsonb;
  v_token_hash text;
  v_bootstrap private.wasel_first_admin_bootstrap%ROWTYPE;
BEGIN
  IF v_auth_id IS NULL THEN
    RAISE EXCEPTION 'AUTH_REQUIRED' USING ERRCODE = '28000';
  END IF;

  IF p_bootstrap_token IS NULL
     OR length(p_bootstrap_token) < 32
     OR length(p_bootstrap_token) > 512 THEN
    RAISE EXCEPTION 'INVALID_BOOTSTRAP_TOKEN' USING ERRCODE = '22023';
  END IF;

  SELECT lower(u.email), u.email_confirmed_at
    INTO v_auth_email, v_email_confirmed_at
    FROM auth.users u
   WHERE u.id = v_auth_id
   FOR UPDATE;

  IF v_auth_email IS NULL OR v_email_confirmed_at IS NULL THEN
    RAISE EXCEPTION 'VERIFIED_EMAIL_REQUIRED' USING ERRCODE = '42501';
  END IF;

  SELECT m.app_user_id
    INTO v_app_user_id
    FROM private.auth_identity_map m
   WHERE m.auth_user_id = v_auth_id;

  -- Bootstrap is limited to a brand-new self-created Auth profile. It cannot
  -- promote one of the pre-provisioned restaurant/driver profiles.
  IF v_app_user_id IS NULL OR v_app_user_id <> v_auth_id THEN
    RAISE EXCEPTION 'SELF_CREATED_PROFILE_REQUIRED' USING ERRCODE = '42501';
  END IF;

  IF NOT EXISTS (
    SELECT 1
      FROM public.users u
     WHERE u.id = v_app_user_id
       AND lower(u.email) = v_auth_email
       AND u.is_active = true
  ) THEN
    RAISE EXCEPTION 'PROFILE_NOT_ELIGIBLE' USING ERRCODE = '42501';
  END IF;

  IF NOT EXISTS (
    SELECT 1
      FROM public.user_roles ur
      JOIN public.roles r ON r.id = ur.role_id
     WHERE ur.user_id = v_app_user_id
       AND r.code = 'CUSTOMER'
  ) OR EXISTS (
    SELECT 1
      FROM public.user_roles ur
      JOIN public.roles r ON r.id = ur.role_id
     WHERE ur.user_id = v_app_user_id
       AND r.code <> 'CUSTOMER'
  ) THEN
    RAISE EXCEPTION 'CUSTOMER_ONLY_PROFILE_REQUIRED' USING ERRCODE = '42501';
  END IF;

  IF EXISTS (
    SELECT 1
      FROM public.user_roles ur
      JOIN public.roles r ON r.id = ur.role_id
     WHERE r.code IN ('ADMIN', 'SUPER_ADMIN')
  ) THEN
    RAISE EXCEPTION 'FIRST_ADMIN_ALREADY_CLAIMED' USING ERRCODE = '23505';
  END IF;

  v_token_hash := encode(extensions.digest(convert_to(p_bootstrap_token, 'UTF8'), 'sha256'), 'hex');

  SELECT *
    INTO v_bootstrap
    FROM private.wasel_first_admin_bootstrap
   WHERE singleton_id = 1
   FOR UPDATE;

  IF v_bootstrap.singleton_id IS NULL
     OR v_bootstrap.consumed_at IS NOT NULL
     OR v_bootstrap.expires_at <= now()
     OR v_bootstrap.token_hash <> v_token_hash THEN
    RAISE EXCEPTION 'INVALID_OR_EXPIRED_BOOTSTRAP_TOKEN' USING ERRCODE = '42501';
  END IF;

  INSERT INTO public.user_roles (user_id, role_id)
  SELECT v_app_user_id, r.id
    FROM public.roles r
   WHERE r.code = 'SUPER_ADMIN'
  ON CONFLICT DO NOTHING;

  IF NOT EXISTS (
    SELECT 1 FROM public.user_roles ur
    JOIN public.roles r ON r.id = ur.role_id
    WHERE ur.user_id = v_app_user_id AND r.code = 'SUPER_ADMIN'
  ) THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ROLE_NOT_CONFIGURED' USING ERRCODE = '55000';
  END IF;

  UPDATE public.users SET is_verified = true, updated_at = now()
   WHERE id = v_app_user_id;

  SELECT COALESCE(jsonb_agg(r.code ORDER BY r.code), '[]'::jsonb)
    INTO v_roles
    FROM public.user_roles ur
    JOIN public.roles r ON r.id = ur.role_id
   WHERE ur.user_id = v_app_user_id;

  UPDATE auth.users
     SET raw_app_meta_data = COALESCE(raw_app_meta_data, '{}'::jsonb)
       || jsonb_build_object('app_user_id', v_app_user_id, 'roles', v_roles),
         updated_at = now()
   WHERE id = v_auth_id;

  UPDATE private.wasel_first_admin_bootstrap
     SET consumed_at = now(),
         consumed_by_auth_user_id = v_auth_id,
         token_hash = repeat('0', 64)
   WHERE singleton_id = 1;

  RETURN jsonb_build_object(
    'claimed', true,
    'app_user_id', v_app_user_id,
    'roles', v_roles
  );
END
$function$;

REVOKE ALL ON FUNCTION public.wasel_claim_first_super_admin(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.wasel_claim_first_super_admin(text) TO authenticated;
