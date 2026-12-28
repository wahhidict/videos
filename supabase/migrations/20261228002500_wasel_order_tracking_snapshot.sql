CREATE OR REPLACE FUNCTION public.wasel_order_tracking_snapshot(p_order_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, private, auth, extensions
AS $function$
DECLARE
  v_app_user uuid := private.current_app_user_id();
  v_driver_id uuid;
  v_driver_lat double precision;
  v_driver_lng double precision;
  v_recorded_at timestamptz;
  v_destination_lat double precision;
  v_destination_lng double precision;
  v_route jsonb;
  v_distance double precision;
  v_duration double precision;
BEGIN
  IF auth.uid() IS NULL OR v_app_user IS NULL OR p_order_id IS NULL THEN
    RAISE EXCEPTION 'AUTH_REQUIRED' USING ERRCODE='28000';
  END IF;
  IF NOT private.can_access_order(p_order_id) THEN
    RAISE EXCEPTION 'ORDER_ACCESS_DENIED' USING ERRCODE='42501';
  END IF;

  SELECT o.driver_id,
         public.st_y(o.delivery_location::public.geometry),
         public.st_x(o.delivery_location::public.geometry)
    INTO v_driver_id,v_destination_lat,v_destination_lng
    FROM public.orders o WHERE o.id=p_order_id;

  IF v_driver_id IS NULL THEN
    RETURN jsonb_build_object('available',false);
  END IF;

  SELECT public.st_y(dl.location::public.geometry),
         public.st_x(dl.location::public.geometry),
         dl.recorded_at
    INTO v_driver_lat,v_driver_lng,v_recorded_at
    FROM public.driver_locations dl
   WHERE dl.driver_id=v_driver_id
   ORDER BY dl.recorded_at DESC LIMIT 1;

  IF v_recorded_at IS NULL THEN
    RETURN jsonb_build_object('available',false,'driverId',v_driver_id);
  END IF;

  SELECT route_geojson,distance_m,duration_s
    INTO v_route,v_distance,v_duration
    FROM public.wasel_map_route(
      v_driver_lat,v_driver_lng,v_destination_lat,v_destination_lng,100
    )
   LIMIT 1;

  RETURN jsonb_build_object(
    'available',true,
    'driver',jsonb_build_object('lat',v_driver_lat,'lng',v_driver_lng),
    'destination',jsonb_build_object('lat',v_destination_lat,'lng',v_destination_lng),
    'stale',v_recorded_at < now() - interval '120 seconds',
    'recordedAt',v_recorded_at,
    'route',CASE WHEN v_route IS NULL THEN NULL ELSE jsonb_build_object(
      'coordinates',v_route->'coordinates',
      'distanceMeters',v_distance,
      'durationSeconds',v_duration
    ) END
  );
END
$function$;
REVOKE ALL ON FUNCTION public.wasel_order_tracking_snapshot(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.wasel_order_tracking_snapshot(uuid) TO authenticated;
