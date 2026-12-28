-- Authenticated, order-scoped route adapter.
-- The Edge Function verifies the Supabase JWT, then passes the verified auth.users.id.
-- This RPC is callable only by service_role and never accepts client-supplied coordinates.

CREATE OR REPLACE FUNCTION public.wasel_order_route(
  p_auth_user_id uuid,
  p_order_id uuid
)
RETURNS TABLE (
  route_geojson jsonb,
  distance_m double precision,
  duration_s double precision,
  snap_from_m double precision,
  snap_to_m double precision
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, private, extensions
AS $function$
DECLARE
  v_app_user_id uuid;
  v_from_lat double precision;
  v_from_lng double precision;
  v_to_lat double precision;
  v_to_lng double precision;
BEGIN
  IF p_auth_user_id IS NULL OR p_order_id IS NULL THEN
    RETURN;
  END IF;

  SELECT m.app_user_id
    INTO v_app_user_id
  FROM private.auth_identity_map AS m
  JOIN public.users AS u ON u.id = m.app_user_id
  WHERE m.auth_user_id = p_auth_user_id
    AND u.is_active = TRUE;

  IF v_app_user_id IS NULL THEN
    RETURN;
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM public.orders AS o
    WHERE o.id = p_order_id
      AND (
        o.customer_id = v_app_user_id
        OR o.driver_id = v_app_user_id
        OR EXISTS (
          SELECT 1 FROM public.restaurants AS r
          WHERE r.id = o.restaurant_id AND r.owner_user_id = v_app_user_id
        )
        OR EXISTS (
          SELECT 1 FROM public.restaurant_staff AS rs
          WHERE rs.restaurant_id = o.restaurant_id
            AND rs.user_id = v_app_user_id
            AND rs.is_active = TRUE
        )
        OR EXISTS (
          SELECT 1
          FROM public.user_roles AS ur
          JOIN public.roles AS role ON role.id = ur.role_id
          WHERE ur.user_id = v_app_user_id
            AND role.code IN ('ADMIN', 'SUPER_ADMIN')
        )
      )
  ) THEN
    RETURN;
  END IF;

  SELECT
    public.st_y(r.location::public.geometry)::double precision,
    public.st_x(r.location::public.geometry)::double precision,
    public.st_y(o.delivery_location::public.geometry)::double precision,
    public.st_x(o.delivery_location::public.geometry)::double precision
  INTO v_from_lat, v_from_lng, v_to_lat, v_to_lng
  FROM public.orders AS o
  JOIN public.restaurants AS r ON r.id = o.restaurant_id
  WHERE o.id = p_order_id;

  IF v_from_lat IS NULL OR v_from_lng IS NULL
     OR v_to_lat IS NULL OR v_to_lng IS NULL THEN
    RETURN;
  END IF;

  RETURN QUERY
  SELECT *
  FROM public.wasel_map_route(v_from_lat, v_from_lng, v_to_lat, v_to_lng, 100);
END
$function$;

REVOKE ALL ON FUNCTION public.wasel_order_route(uuid, uuid)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.wasel_order_route(uuid, uuid) TO service_role;

COMMENT ON FUNCTION public.wasel_order_route(uuid, uuid) IS
  'Service-role-only order-scoped route adapter. Caller identity must be verified by the Edge Function; coordinates are read only from the authorized order and restaurant.';
