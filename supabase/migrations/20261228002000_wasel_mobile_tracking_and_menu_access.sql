
CREATE OR REPLACE FUNCTION public.wasel_order_driver_location(p_order_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, private, auth, extensions
AS $function$
DECLARE
  v_app_user uuid := private.current_app_user_id();
  v_driver_id uuid;
  v_lat double precision;
  v_lng double precision;
  v_recorded_at timestamptz;
BEGIN
  IF auth.uid() IS NULL OR v_app_user IS NULL OR p_order_id IS NULL THEN
    RAISE EXCEPTION 'AUTH_REQUIRED' USING ERRCODE='28000';
  END IF;
  IF NOT private.can_access_order(p_order_id) THEN
    RAISE EXCEPTION 'ORDER_ACCESS_DENIED' USING ERRCODE='42501';
  END IF;

  SELECT driver_id INTO v_driver_id
    FROM public.orders WHERE id=p_order_id;
  IF v_driver_id IS NULL THEN
    RETURN jsonb_build_object('available',false);
  END IF;

  SELECT public.st_y(location::public.geometry),
         public.st_x(location::public.geometry),
         recorded_at
    INTO v_lat,v_lng,v_recorded_at
    FROM public.driver_locations
   WHERE driver_id=v_driver_id
   ORDER BY recorded_at DESC
   LIMIT 1;

  IF v_recorded_at IS NULL THEN
    RETURN jsonb_build_object('available',false,'driverId',v_driver_id);
  END IF;

  RETURN jsonb_build_object(
    'available',true,
    'driverId',v_driver_id,
    'lat',v_lat,
    'lng',v_lng,
    'recordedAt',v_recorded_at
  );
END
$function$;

CREATE OR REPLACE FUNCTION public.wasel_client_map_route(
  p_from_lat double precision,
  p_from_lng double precision,
  p_to_lat double precision,
  p_to_lng double precision
)
RETURNS TABLE(
  route_geojson jsonb,
  distance_m double precision,
  duration_s double precision,
  snap_from_m double precision,
  snap_to_m double precision
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, private, auth, extensions
AS $function$
BEGIN
  IF auth.uid() IS NULL OR private.current_app_user_id() IS NULL THEN
    RAISE EXCEPTION 'AUTH_REQUIRED' USING ERRCODE='28000';
  END IF;
  IF NOT (
    private.has_role('CUSTOMER')
    OR private.has_role('DRIVER')
    OR private.is_admin()
  ) THEN
    RAISE EXCEPTION 'MAP_ROUTE_ROLE_REQUIRED' USING ERRCODE='42501';
  END IF;

  IF p_from_lat IS NULL OR p_from_lng IS NULL
     OR p_to_lat IS NULL OR p_to_lng IS NULL
     OR p_from_lat NOT BETWEEN -90 AND 90
     OR p_to_lat NOT BETWEEN -90 AND 90
     OR p_from_lng NOT BETWEEN -180 AND 180
     OR p_to_lng NOT BETWEEN -180 AND 180
     OR p_from_lat::text IN ('NaN','Infinity','-Infinity')
     OR p_from_lng::text IN ('NaN','Infinity','-Infinity')
     OR p_to_lat::text IN ('NaN','Infinity','-Infinity')
     OR p_to_lng::text IN ('NaN','Infinity','-Infinity') THEN
    RAISE EXCEPTION 'INVALID_ROUTE_COORDINATES' USING ERRCODE='22023';
  END IF;

  RETURN QUERY
  SELECT * FROM public.wasel_map_route(
    p_from_lat,p_from_lng,p_to_lat,p_to_lng,100
  );
END
$function$;

REVOKE ALL ON FUNCTION public.wasel_order_driver_location(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.wasel_order_driver_location(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.wasel_client_map_route(double precision,double precision,double precision,double precision)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.wasel_client_map_route(double precision,double precision,double precision,double precision)
  TO authenticated;

GRANT INSERT, UPDATE, DELETE ON public.categories, public.products,
  public.product_options, public.product_images TO authenticated;
