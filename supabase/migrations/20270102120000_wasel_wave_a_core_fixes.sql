-- WASEL Wave A core fixes.
-- This migration is committed for review only and MUST NOT be applied to production in this wave.
-- Map snapping remains local to the hosted Damascus road graph; no public OSRM dependency is introduced.

CREATE OR REPLACE FUNCTION public.wasel_map_route(
  p_from_lat double precision,
  p_from_lng double precision,
  p_to_lat double precision,
  p_to_lng double precision,
  p_max_snap_m integer DEFAULT 300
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
SET search_path TO 'pg_catalog', 'public', 'extensions'
AS $function$
DECLARE
  v_from geometry(Point, 4326);
  v_to geometry(Point, 4326);
  v_from_node bigint;
  v_to_node bigint;
  v_snap_from double precision;
  v_snap_to double precision;
  v_max_snap integer := greatest(10, least(coalesce(p_max_snap_m, 300), 300));
BEGIN
  IF p_from_lat IS NULL OR p_from_lng IS NULL
     OR p_to_lat IS NULL OR p_to_lng IS NULL
     OR p_from_lat < 33.42 OR p_from_lat > 33.62
     OR p_to_lat < 33.42 OR p_to_lat > 33.62
     OR p_from_lng < 36.15 OR p_from_lng > 36.42
     OR p_to_lng < 36.15 OR p_to_lng > 36.42 THEN
    RETURN;
  END IF;
  v_from := public.st_setsrid(public.st_makepoint(p_from_lng, p_from_lat), 4326);
  v_to := public.st_setsrid(public.st_makepoint(p_to_lng, p_to_lat), 4326);
  SELECT candidates.node_id,
         public.st_distance(candidates.node_geom::public.geography, v_from::public.geography)
    INTO v_from_node, v_snap_from
  FROM (
    SELECT source AS node_id, public.st_startpoint(geom) AS node_geom FROM public.map_road_edges
    UNION ALL
    SELECT target AS node_id, public.st_endpoint(geom) AS node_geom FROM public.map_road_edges
  ) candidates
  ORDER BY public.st_distance(candidates.node_geom::public.geography, v_from::public.geography)
  LIMIT 1;
  SELECT candidates.node_id,
         public.st_distance(candidates.node_geom::public.geography, v_to::public.geography)
    INTO v_to_node, v_snap_to
  FROM (
    SELECT source AS node_id, public.st_startpoint(geom) AS node_geom FROM public.map_road_edges
    UNION ALL
    SELECT target AS node_id, public.st_endpoint(geom) AS node_geom FROM public.map_road_edges
  ) candidates
  ORDER BY public.st_distance(candidates.node_geom::public.geography, v_to::public.geography)
  LIMIT 1;
  IF v_from_node IS NULL OR v_to_node IS NULL
     OR v_snap_from > v_max_snap OR v_snap_to > v_max_snap
     OR v_from_node = v_to_node THEN
    RETURN;
  END IF;
  RETURN QUERY
  WITH path_rows AS (
    SELECT p.path_seq, p.node, p.edge, p.cost
    FROM extensions.pgr_dijkstra(
      'select id, source, target, cost, reverse_cost from public.map_road_edges',
      v_from_node, v_to_node, true
    ) p
  ),
  path_with_previous AS (
    SELECT path_seq, node, edge, cost,
           lag(node) OVER (ORDER BY path_seq) AS previous_node
    FROM path_rows
  ),
  oriented_segments AS (
    SELECT p.path_seq,
      CASE
        WHEN e.source = p.previous_node THEN e.geom
        WHEN e.target = p.previous_node THEN public.st_reverse(e.geom)
        ELSE e.geom
      END AS geom,
      p.cost
    FROM path_with_previous p
    JOIN public.map_road_edges e ON e.id = p.edge
    WHERE p.edge <> -1
  ),
  assembled AS (
    SELECT public.st_makeline(geom ORDER BY path_seq) AS geom,
           sum(cost)::double precision AS total_cost
    FROM oriented_segments
  )
  SELECT public.st_asgeojson(a.geom)::jsonb,
         public.st_length(a.geom::public.geography),
         a.total_cost, v_snap_from, v_snap_to
  FROM assembled a
  WHERE a.geom IS NOT NULL;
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
    p_from_lat,p_from_lng,p_to_lat,p_to_lng,300
  );
END
$function$;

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
  v_restaurant_lat double precision;
  v_restaurant_lng double precision;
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
         public.st_x(o.delivery_location::public.geometry),
         public.st_y(r.location::public.geometry),
         public.st_x(r.location::public.geometry)
    INTO v_driver_id,v_destination_lat,v_destination_lng,
         v_restaurant_lat,v_restaurant_lng
    FROM public.orders o
    JOIN public.restaurants r ON r.id=o.restaurant_id
   WHERE o.id=p_order_id;

  IF v_driver_id IS NOT NULL THEN
    SELECT public.st_y(dl.location::public.geometry),
           public.st_x(dl.location::public.geometry),
           dl.recorded_at
      INTO v_driver_lat,v_driver_lng,v_recorded_at
      FROM public.driver_locations dl
     WHERE dl.driver_id=v_driver_id
     ORDER BY dl.recorded_at DESC LIMIT 1;
  END IF;

  IF v_recorded_at IS NOT NULL THEN
    SELECT route_geojson,distance_m,duration_s
      INTO v_route,v_distance,v_duration
      FROM public.wasel_map_route(
        v_driver_lat,v_driver_lng,v_destination_lat,v_destination_lng,300
      )
     LIMIT 1;
  END IF;

  RETURN jsonb_build_object(
    'available',v_recorded_at IS NOT NULL,
    'driverId',v_driver_id,
    'driver',CASE WHEN v_recorded_at IS NULL THEN NULL ELSE
      jsonb_build_object('lat',v_driver_lat,'lng',v_driver_lng) END,
    'destination',jsonb_build_object('lat',v_destination_lat,'lng',v_destination_lng),
    'restaurant',jsonb_build_object('lat',v_restaurant_lat,'lng',v_restaurant_lng),
    'restaurant_lat',v_restaurant_lat,
    'restaurant_lng',v_restaurant_lng,
    'stale',CASE WHEN v_recorded_at IS NULL THEN true
                 ELSE v_recorded_at < now() - interval '120 seconds' END,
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

CREATE OR REPLACE FUNCTION public.wasel_set_restaurant_availability(
  p_restaurant_id uuid,
  p_is_temporarily_closed boolean,
  p_opens_at text,
  p_closes_at text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, auth, extensions
AS $function$
DECLARE
  v_actor_id uuid := private.current_app_user_id();
  v_previous boolean;
BEGIN
  IF auth.uid() IS NULL OR v_actor_id IS NULL
     OR p_restaurant_id IS NULL OR p_is_temporarily_closed IS NULL
     OR p_opens_at IS NULL OR p_closes_at IS NULL
     OR p_opens_at !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
     OR p_closes_at !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' THEN
    RAISE EXCEPTION 'INVALID_RESTAURANT_AVAILABILITY_REQUEST' USING ERRCODE = '22023';
  END IF;

  IF NOT (private.is_restaurant_owner(p_restaurant_id)
          OR private.has_role('ADMIN') OR private.has_role('SUPER_ADMIN')) THEN
    RAISE EXCEPTION 'RESTAURANT_OWNER_OR_ADMIN_REQUIRED' USING ERRCODE = '42501';
  END IF;

  SELECT is_temporarily_closed INTO v_previous
    FROM public.restaurants
   WHERE id = p_restaurant_id
   FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'RESTAURANT_NOT_FOUND' USING ERRCODE = 'P0002';
  END IF;

  UPDATE public.restaurants
     SET is_temporarily_closed = p_is_temporarily_closed,
         working_hours_json = COALESCE(working_hours_json, '{}'::jsonb) ||
           jsonb_build_object('open', btrim(p_opens_at), 'close', btrim(p_closes_at))
   WHERE id = p_restaurant_id;

  RETURN jsonb_build_object(
    'restaurantId', p_restaurant_id,
    'previous', v_previous,
    'isTemporarilyClosed', p_is_temporarily_closed,
    'workingHours', jsonb_build_object('open', btrim(p_opens_at), 'close', btrim(p_closes_at))
  );
END
$function$;
;
     OR p_closes_at !~ '^([01][0-9]|2[0-3]):[0-5][0-9]
    RAISE EXCEPTION 'INVALID_RESTAURANT_AVAILABILITY_REQUEST' USING ERRCODE = '22023';
  END IF;

  IF NOT (private.is_restaurant_owner(p_restaurant_id)
          OR private.has_role('ADMIN') OR private.has_role('SUPER_ADMIN')) THEN
    RAISE EXCEPTION 'RESTAURANT_OWNER_OR_ADMIN_REQUIRED' USING ERRCODE = '42501';
  END IF;

  SELECT is_temporarily_closed INTO v_previous
    FROM public.restaurants
   WHERE id = p_restaurant_id
   FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'RESTAURANT_NOT_FOUND' USING ERRCODE = 'P0002';
  END IF;

  UPDATE public.restaurants
     SET is_temporarily_closed = p_is_temporarily_closed
   WHERE id = p_restaurant_id;

  RETURN jsonb_build_object(
    'restaurantId', p_restaurant_id,
    'previous', v_previous,
    'isTemporarilyClosed', p_is_temporarily_closed
  );
END
$function$
; THEN
    RAISE EXCEPTION 'INVALID_RESTAURANT_AVAILABILITY_REQUEST' USING ERRCODE = '22023';
  END IF;

  IF NOT (private.is_restaurant_owner(p_restaurant_id)
          OR private.has_role('ADMIN') OR private.has_role('SUPER_ADMIN')) THEN
    RAISE EXCEPTION 'RESTAURANT_OWNER_OR_ADMIN_REQUIRED' USING ERRCODE = '42501';
  END IF;

  SELECT is_temporarily_closed INTO v_previous
    FROM public.restaurants
   WHERE id = p_restaurant_id
   FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'RESTAURANT_NOT_FOUND' USING ERRCODE = 'P0002';
  END IF;

  UPDATE public.restaurants
     SET is_temporarily_closed = p_is_temporarily_closed
   WHERE id = p_restaurant_id;

  RETURN jsonb_build_object(
    'restaurantId', p_restaurant_id,
    'previous', v_previous,
    'isTemporarilyClosed', p_is_temporarily_closed
  );
END
$function$
;
REVOKE ALL ON FUNCTION public.wasel_set_restaurant_availability(uuid,boolean,text,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.wasel_set_restaurant_availability(uuid,boolean,text,text) TO authenticated;

CREATE OR REPLACE FUNCTION public.wasel_admin_list_restaurant_locations()
RETURNS TABLE(restaurant_id uuid, latitude double precision, longitude double precision)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, private, auth, extensions
AS $function$
BEGIN
  IF auth.uid() IS NULL OR private.current_app_user_id() IS NULL
     OR NOT (private.has_role('ADMIN') OR private.has_role('SUPER_ADMIN')) THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED' USING ERRCODE='42501';
  END IF;
  RETURN QUERY
    SELECT r.id,
           ST_Y(r.location::public.geometry),
           ST_X(r.location::public.geometry)
      FROM public.restaurants r
     WHERE r.deleted_at IS NULL
       AND r.location IS NOT NULL;
END
$function$;
REVOKE ALL ON FUNCTION public.wasel_admin_list_restaurant_locations() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.wasel_admin_list_restaurant_locations() TO authenticated;

CREATE OR REPLACE FUNCTION public.wasel_my_restaurant_location(p_restaurant_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, private, auth, extensions
AS $function$
DECLARE
  v_actor uuid := private.current_app_user_id();
  v_lat double precision;
  v_lng double precision;
BEGIN
  IF auth.uid() IS NULL OR v_actor IS NULL OR p_restaurant_id IS NULL THEN
    RAISE EXCEPTION 'AUTH_REQUIRED' USING ERRCODE='28000';
  END IF;
  SELECT ST_Y(location::public.geometry), ST_X(location::public.geometry)
    INTO v_lat,v_lng
    FROM public.restaurants
   WHERE id=p_restaurant_id AND owner_user_id=v_actor AND deleted_at IS NULL;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'RESTAURANT_NOT_FOUND_OR_NOT_OWNED' USING ERRCODE='42501';
  END IF;
  RETURN jsonb_build_object('restaurantId',p_restaurant_id,'lat',v_lat,'lng',v_lng);
END
$function$;
REVOKE ALL ON FUNCTION public.wasel_my_restaurant_location(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.wasel_my_restaurant_location(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.wasel_owner_update_restaurant_location(
  p_restaurant_id uuid,
  p_lat double precision,
  p_lng double precision,
  p_reason text DEFAULT 'تحديث موقع المطعم من حساب صاحبه'
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, auth, extensions
AS $function$
DECLARE
  v_actor uuid := private.current_app_user_id();
  v_restaurant public.restaurants%ROWTYPE;
  v_location public.geography;
  v_request text := gen_random_uuid()::text;
BEGIN
  IF auth.uid() IS NULL OR v_actor IS NULL THEN
    RAISE EXCEPTION 'AUTH_REQUIRED' USING ERRCODE='28000';
  END IF;
  IF p_restaurant_id IS NULL OR p_lat IS NULL OR p_lng IS NULL
     OR p_lat NOT BETWEEN -90 AND 90 OR p_lng NOT BETWEEN -180 AND 180
     OR p_lat::text IN ('NaN','Infinity','-Infinity')
     OR p_lng::text IN ('NaN','Infinity','-Infinity')
     OR p_reason IS NULL OR length(btrim(p_reason)) < 3 OR length(p_reason)>500 THEN
    RAISE EXCEPTION 'INVALID_RESTAURANT_LOCATION' USING ERRCODE='22023';
  END IF;

  SELECT * INTO v_restaurant
    FROM public.restaurants
   WHERE id=p_restaurant_id
     AND owner_user_id=v_actor
     AND deleted_at IS NULL
   FOR UPDATE;
  IF v_restaurant.id IS NULL THEN
    RAISE EXCEPTION 'RESTAURANT_NOT_FOUND_OR_NOT_OWNED' USING ERRCODE='42501';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.orders o WHERE o.restaurant_id=v_restaurant.id
      AND o.status IN ('PENDING','ACCEPTED','PREPARING','READY','DRIVER_ASSIGNED','DRIVER_ACCEPTED','PICKED_UP','ON_THE_WAY')
  ) THEN
    RAISE EXCEPTION 'RESTAURANT_HAS_ACTIVE_ORDERS' USING ERRCODE='22023';
  END IF;

  v_location := ST_SetSRID(ST_MakePoint(p_lng,p_lat),4326)::public.geography;
  IF NOT EXISTS (
    SELECT 1 FROM public.service_zones z
     WHERE z.id=v_restaurant.zone_id
       AND z.is_active
       AND z.coverage_polygon IS NOT NULL
       AND ST_Covers(z.coverage_polygon::public.geometry,v_location::public.geometry)
  ) THEN
    RAISE EXCEPTION 'LOCATION_OUTSIDE_ACTIVE_ZONE' USING ERRCODE='22023';
  END IF;

  UPDATE public.restaurants SET location=v_location WHERE id=v_restaurant.id;
  INSERT INTO public.audit_logs(actor_user_id,action_type,entity_type,entity_id,previous_value,new_value,reason,request_reference)
  VALUES(v_actor,'RESTAURANT_LOCATION_UPDATED','restaurants',v_restaurant.id::text,
    ST_AsText(v_restaurant.location::public.geometry),
    ST_AsText(v_location::public.geometry),btrim(p_reason),v_request);
  RETURN jsonb_build_object('restaurantId',v_restaurant.id,'latitude',p_lat,'longitude',p_lng);
END
$function$;
REVOKE ALL ON FUNCTION public.wasel_owner_update_restaurant_location(uuid,double precision,double precision,text)
  FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.wasel_owner_update_restaurant_location(uuid,double precision,double precision,text)
  TO authenticated;

CREATE UNIQUE INDEX IF NOT EXISTS uq_audit_admin_wallet_adjustment_request
  ON public.audit_logs(request_reference)
  WHERE action_type = 'ADMIN_WALLET_ADJUSTMENT';

CREATE OR REPLACE FUNCTION public.wasel_admin_adjust_driver_wallet(
  p_driver_id uuid,
  p_direction text,
  p_amount numeric,
  p_reason text,
  p_request_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, auth, extensions
AS $function$
DECLARE
  v_actor uuid := private.current_app_user_id();
  v_wallet public.driver_wallets%ROWTYPE;
  v_delta numeric(14,2);
  v_after numeric(14,2);
  v_existing public.audit_logs%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL OR v_actor IS NULL
     OR NOT (private.has_role('ADMIN') OR private.has_role('SUPER_ADMIN')) THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED' USING ERRCODE='42501';
  END IF;
  IF p_driver_id IS NULL OR p_direction IS NULL OR p_direction NOT IN ('CREDIT','DEBIT')
     OR p_amount IS NULL OR p_amount <= 0 OR p_amount > 1000000000
     OR p_amount::text IN ('NaN','Infinity','-Infinity')
     OR p_amount <> round(p_amount,2)
     OR p_reason IS NULL OR length(btrim(p_reason)) < 3 OR length(p_reason)>500
     OR p_request_id IS NULL THEN
    RAISE EXCEPTION 'INVALID_WALLET_ADJUSTMENT' USING ERRCODE='22023';
  END IF;

  SELECT * INTO v_existing
    FROM public.audit_logs
   WHERE action_type='ADMIN_WALLET_ADJUSTMENT'
     AND request_reference=p_request_id::text;
  IF v_existing.id IS NOT NULL THEN
    RETURN jsonb_build_object('duplicate',true,'requestId',p_request_id,'entityId',v_existing.entity_id);
  END IF;

  SELECT * INTO v_wallet
    FROM public.driver_wallets
   WHERE driver_id=p_driver_id
   FOR UPDATE;
  IF v_wallet.driver_id IS NULL THEN
    RAISE EXCEPTION 'DRIVER_WALLET_NOT_FOUND' USING ERRCODE='P0002';
  END IF;

  v_delta := CASE WHEN p_direction='CREDIT' THEN p_amount ELSE -p_amount END;
  v_after := v_wallet.prepaid_balance_p + v_delta;
  IF v_after < 0 THEN
    RAISE EXCEPTION 'DRIVER_WALLET_INSUFFICIENT_BALANCE' USING ERRCODE='22023';
  END IF;

  UPDATE public.driver_wallets
     SET prepaid_balance_p=v_after, updated_at=now()
   WHERE driver_id=p_driver_id;

  INSERT INTO public.wallet_transactions
    (driver_id,order_id,tx_type,amount,balance_before,balance_after,reason)
  VALUES
    (p_driver_id,NULL,
     CASE WHEN p_direction='CREDIT' THEN 'ADMIN_CREDIT' ELSE 'ADMIN_DEBIT' END,
     v_delta,v_wallet.prepaid_balance_p,v_after,btrim(p_reason));

  INSERT INTO public.financial_ledger
    (order_id,driver_id,restaurant_id,entry_type,amount,balance_before,balance_after,actor_user_id,reason,status)
  VALUES
    (NULL,p_driver_id,NULL,
     CASE WHEN p_direction='CREDIT' THEN 'ADMIN_WALLET_CREDIT' ELSE 'ADMIN_WALLET_DEBIT' END,
     v_delta,v_wallet.prepaid_balance_p,v_after,v_actor,btrim(p_reason),'POSTED');

  INSERT INTO public.audit_logs
    (actor_user_id,action_type,entity_type,entity_id,previous_value,new_value,reason,request_reference)
  VALUES
    (v_actor,'ADMIN_WALLET_ADJUSTMENT','driver_wallets',p_driver_id::text,
     v_wallet.prepaid_balance_p::text,v_after::text,btrim(p_reason),p_request_id::text);

  RETURN jsonb_build_object(
    'driverId',p_driver_id,'direction',p_direction,'amount',p_amount,
    'balanceBefore',v_wallet.prepaid_balance_p,'balanceAfter',v_after,
    'requestId',p_request_id,'duplicate',false
  );
END
$function$;
REVOKE ALL ON FUNCTION public.wasel_admin_adjust_driver_wallet(uuid,text,numeric,text,uuid)
  FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.wasel_admin_adjust_driver_wallet(uuid,text,numeric,text,uuid)
  TO authenticated;

ALTER TABLE public.platform_settings
  ADD COLUMN IF NOT EXISTS minimum_driver_prepaid_balance numeric(14,2) NOT NULL DEFAULT 0;

DO $migration$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conrelid='public.platform_settings'::regclass
       AND conname='platform_settings_minimum_driver_prepaid_balance_check'
  ) THEN
    ALTER TABLE public.platform_settings
      ADD CONSTRAINT platform_settings_minimum_driver_prepaid_balance_check
      CHECK (minimum_driver_prepaid_balance >= 0);
  END IF;
END
$migration$;

CREATE OR REPLACE FUNCTION public.wasel_admin_update_driver_balance_minimum(
  p_minimum_balance numeric,
  p_reason text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, auth, extensions
AS $function$
DECLARE
  v_actor uuid := private.current_app_user_id();
  v_previous numeric(14,2);
  v_request text := gen_random_uuid()::text;
BEGIN
  IF auth.uid() IS NULL OR v_actor IS NULL
     OR NOT (private.has_role('ADMIN') OR private.has_role('SUPER_ADMIN')) THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED' USING ERRCODE='42501';
  END IF;
  IF p_minimum_balance IS NULL OR p_minimum_balance < 0
     OR p_minimum_balance > 1000000000
     OR p_minimum_balance::text IN ('NaN','Infinity','-Infinity')
     OR p_minimum_balance <> round(p_minimum_balance,2)
     OR p_reason IS NULL OR length(btrim(p_reason)) < 3 OR length(p_reason)>500 THEN
    RAISE EXCEPTION 'INVALID_DRIVER_BALANCE_MINIMUM' USING ERRCODE='22023';
  END IF;

  SELECT minimum_driver_prepaid_balance INTO v_previous
    FROM public.platform_settings
   WHERE id=1
   FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'PLATFORM_SETTINGS_NOT_FOUND' USING ERRCODE='P0002';
  END IF;

  UPDATE public.platform_settings
     SET minimum_driver_prepaid_balance=p_minimum_balance,
         updated_at=now()
   WHERE id=1;

  INSERT INTO public.audit_logs
    (actor_user_id,action_type,entity_type,entity_id,previous_value,new_value,reason,request_reference)
  VALUES
    (v_actor,'DRIVER_BALANCE_MINIMUM_UPDATED','platform_settings','1',
     v_previous::text,p_minimum_balance::text,btrim(p_reason),v_request);

  RETURN jsonb_build_object(
    'previousMinimumBalance',v_previous,
    'minimumBalance',p_minimum_balance
  );
END
$function$;
REVOKE ALL ON FUNCTION public.wasel_admin_update_driver_balance_minimum(numeric,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.wasel_admin_update_driver_balance_minimum(numeric,text) TO authenticated;

CREATE OR REPLACE FUNCTION public.wasel_set_driver_online(p_is_online boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private', 'auth', 'extensions'
AS $function$
DECLARE
  v_actor_id uuid := private.current_app_user_id();
  v_driver record;
  v_available boolean;
  v_wallet_balance numeric(14,2) := 0;
  v_minimum_balance numeric(14,2) := 0;
BEGIN
  IF auth.uid() IS NULL OR v_actor_id IS NULL OR NOT private.has_role('DRIVER') THEN
    RAISE EXCEPTION 'DRIVER_REQUIRED' USING ERRCODE = '42501';
  END IF;
  IF p_is_online IS NULL THEN
    RAISE EXCEPTION 'ONLINE_STATUS_REQUIRED' USING ERRCODE = '22023';
  END IF;

  SELECT u.is_active, u.is_verified, dp.zone_id, z.is_active AS zone_is_active
    INTO v_driver
    FROM public.driver_profiles dp
    JOIN public.users u ON u.id = dp.user_id
    LEFT JOIN public.service_zones z ON z.id = dp.zone_id
   WHERE dp.user_id = v_actor_id
   FOR UPDATE OF dp, u;

  IF v_driver.zone_id IS NULL AND NOT FOUND THEN
    RAISE EXCEPTION 'DRIVER_PROFILE_NOT_FOUND' USING ERRCODE = 'P0002';
  END IF;

  IF p_is_online AND NOT EXISTS (
    SELECT 1 FROM public.driver_profiles dp
    JOIN public.service_zones z ON z.id = dp.zone_id
    WHERE dp.user_id = v_actor_id AND z.is_active = true
      AND z.coverage_polygon IS NOT NULL
  ) THEN
    RAISE EXCEPTION 'DRIVER_SERVICE_ZONE_COVERAGE_NOT_CONFIGURED' USING ERRCODE = '22023';
  END IF;

  IF p_is_online AND (
    v_driver.is_active IS DISTINCT FROM true
    OR v_driver.is_verified IS DISTINCT FROM true
    OR v_driver.zone_id IS NULL
    OR v_driver.zone_is_active IS DISTINCT FROM true
  ) THEN
    RAISE EXCEPTION 'DRIVER_ONLINE_REQUIREMENTS_NOT_MET' USING ERRCODE = '42501';
  END IF;

  IF p_is_online THEN
    SELECT COALESCE(prepaid_balance_p, 0)
      INTO v_wallet_balance
      FROM public.driver_wallets
     WHERE driver_id = v_actor_id
     FOR UPDATE;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'DRIVER_WALLET_NOT_FOUND'
        USING ERRCODE = 'P0002';
    END IF;
    SELECT COALESCE(minimum_driver_prepaid_balance, 0)
      INTO v_minimum_balance
      FROM public.platform_settings
     WHERE id = 1;
    v_wallet_balance := COALESCE(v_wallet_balance, 0);
    v_minimum_balance := COALESCE(v_minimum_balance, 0);
    IF v_wallet_balance < v_minimum_balance THEN
      RAISE EXCEPTION 'DRIVER_PREPAID_BALANCE_BELOW_MINIMUM'
        USING ERRCODE = '22023',
              DETAIL = 'المبلغ المتاح في المحفظة أقل من الحد المطلوب للاتصال. اشحن المحفظة ثم حاول مجدداً.';
    END IF;
  END IF;

  SELECT NOT EXISTS (
    SELECT 1 FROM public.orders o
     WHERE o.driver_id = v_actor_id
       AND o.status IN ('DRIVER_ASSIGNED','DRIVER_ACCEPTED','PICKED_UP','ON_THE_WAY')
  ) INTO v_available;

  UPDATE public.driver_profiles
     SET is_online = p_is_online,
         is_available_for_dispatch = CASE
           WHEN p_is_online THEN v_available
           ELSE false
         END
   WHERE user_id = v_actor_id;

  RETURN (
    SELECT jsonb_build_object(
      'user_id', dp.user_id,
      'is_online', dp.is_online,
      'is_available_for_dispatch', dp.is_available_for_dispatch
    )
    FROM public.driver_profiles dp
    WHERE dp.user_id = v_actor_id
  );
END
$function$;
REVOKE ALL ON FUNCTION public.wasel_set_driver_online(boolean) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.wasel_set_driver_online(boolean) TO authenticated;
