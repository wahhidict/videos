-- Restaurant profile fields are owner/admin controlled; staff may still manage menu data.
CREATE OR REPLACE FUNCTION private.is_restaurant_owner(p_restaurant_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
  SELECT EXISTS (
    SELECT 1
    FROM public.restaurants r
    WHERE r.id = p_restaurant_id
      AND r.owner_user_id = private.current_app_user_id()
  )
$function$;

REVOKE ALL ON FUNCTION private.is_restaurant_owner(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.is_restaurant_owner(uuid) TO authenticated;

DROP POLICY IF EXISTS restaurants_owner_update ON public.restaurants;
CREATE POLICY restaurants_owner_update
ON public.restaurants
FOR UPDATE
TO authenticated
USING (private.is_restaurant_owner(id) OR (SELECT private.is_admin()))
WITH CHECK (private.is_restaurant_owner(id) OR (SELECT private.is_admin()));
