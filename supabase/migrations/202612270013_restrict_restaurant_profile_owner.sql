-- Restrict restaurant profile changes to the restaurant owner (staff retain
-- scoped menu management only). Keep admin override for support operations.
CREATE OR REPLACE FUNCTION private.is_restaurant_owner(p_restaurant_id uuid)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.restaurants r
    WHERE r.id = p_restaurant_id
      AND r.owner_user_id = private.current_app_user_id()
  )
$$;

REVOKE ALL ON FUNCTION private.is_restaurant_owner(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.is_restaurant_owner(uuid) TO authenticated;

DROP POLICY IF EXISTS restaurants_owner_update ON public.restaurants;
CREATE POLICY restaurants_owner_update ON public.restaurants
FOR UPDATE TO authenticated
USING (private.is_restaurant_owner(id) OR (SELECT private.is_admin()))
WITH CHECK (private.is_restaurant_owner(id) OR (SELECT private.is_admin()));
