-- Device token registry for later server-side FCM delivery.
-- This migration is intentionally unapplied in production.
CREATE TABLE IF NOT EXISTS public.device_push_tokens (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL DEFAULT private.current_app_user_id()
    REFERENCES public.users(id) ON DELETE CASCADE,
  token text NOT NULL,
  provider text NOT NULL DEFAULT 'FCM' CHECK (provider IN ('FCM')),
  platform text NOT NULL CHECK (platform IN ('ANDROID', 'IOS')),
  device_id text NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  last_seen_at timestamptz NOT NULL DEFAULT now(),
  revoked_at timestamptz NULL,
  CONSTRAINT device_push_tokens_token_unique UNIQUE (token)
);

CREATE INDEX IF NOT EXISTS idx_device_push_tokens_user_active
  ON public.device_push_tokens(user_id, last_seen_at DESC)
  WHERE revoked_at IS NULL;

ALTER TABLE public.device_push_tokens ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS device_push_tokens_select_own ON public.device_push_tokens;
CREATE POLICY device_push_tokens_select_own
  ON public.device_push_tokens FOR SELECT TO authenticated
  USING (user_id = (SELECT private.current_app_user_id()));

DROP POLICY IF EXISTS device_push_tokens_insert_own ON public.device_push_tokens;
CREATE POLICY device_push_tokens_insert_own
  ON public.device_push_tokens FOR INSERT TO authenticated
  WITH CHECK (user_id = (SELECT private.current_app_user_id()));

DROP POLICY IF EXISTS device_push_tokens_update_own ON public.device_push_tokens;
CREATE POLICY device_push_tokens_update_own
  ON public.device_push_tokens FOR UPDATE TO authenticated
  USING (user_id = (SELECT private.current_app_user_id()))
  WITH CHECK (user_id = (SELECT private.current_app_user_id()));

DROP POLICY IF EXISTS device_push_tokens_delete_own ON public.device_push_tokens;
CREATE POLICY device_push_tokens_delete_own
  ON public.device_push_tokens FOR DELETE TO authenticated
  USING (user_id = (SELECT private.current_app_user_id()));

REVOKE ALL ON TABLE public.device_push_tokens FROM PUBLIC, anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.device_push_tokens TO authenticated;
GRANT USAGE, SELECT ON SEQUENCE public.device_push_tokens_id_seq TO authenticated;
