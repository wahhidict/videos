-- Rotate the one-time WASEL first SUPER_ADMIN bootstrap token.
-- Only the SHA-256 digest is stored; the raw token is delivered privately once.
UPDATE private.wasel_first_admin_bootstrap
SET token_hash='259f16013724edc56090893da9a4a38ec1205b3c831206aba9c83fb74864d73c',
    expires_at=now()+interval '7 days',
    consumed_at=NULL,
    consumed_by_auth_user_id=NULL
WHERE singleton_id=1
  AND NOT EXISTS (
    SELECT 1 FROM public.user_roles ur
    JOIN public.roles r ON r.id=ur.role_id
    WHERE r.code IN ('ADMIN','SUPER_ADMIN')
  );
