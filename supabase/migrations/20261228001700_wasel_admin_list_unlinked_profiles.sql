
CREATE OR REPLACE FUNCTION public.wasel_admin_list_unlinked_profiles()
RETURNS TABLE(
  app_user_id uuid,
  full_name varchar,
  email varchar,
  phone varchar,
  roles jsonb
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, auth
AS $function$
BEGIN
  IF auth.uid() IS NULL OR private.current_app_user_id() IS NULL
     OR NOT (private.has_role('ADMIN') OR private.has_role('SUPER_ADMIN')) THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED' USING ERRCODE = '42501';
  END IF;

  RETURN QUERY
  SELECT u.id, u.full_name, u.email, u.phone,
         COALESCE(
           jsonb_agg(DISTINCT r.code) FILTER (WHERE r.code IS NOT NULL),
           '[]'::jsonb
         )
    FROM public.users u
    JOIN public.user_roles ur ON ur.user_id=u.id
    JOIN public.roles r ON r.id=ur.role_id
   WHERE u.is_active=true
     AND NOT EXISTS (
       SELECT 1 FROM private.auth_identity_map m WHERE m.app_user_id=u.id
     )
     AND r.code IN ('CUSTOMER','DRIVER','RESTAURANT_OWNER','RESTAURANT_STAFF')
   GROUP BY u.id,u.full_name,u.email,u.phone
   ORDER BY u.full_name;
END
$function$;

REVOKE ALL ON FUNCTION public.wasel_admin_list_unlinked_profiles() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.wasel_admin_list_unlinked_profiles() TO authenticated;
