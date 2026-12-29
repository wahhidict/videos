-- WASEL nearest-driver cohort dispatch.
-- A 250m distance band forms a cohort; all drivers in the closest cohort
-- receive the offer together for the configured 30-second timeout.
-- Every claim serializes on the orders row, making the first acceptance the only winner.

ALTER TABLE public.platform_settings
  ADD COLUMN IF NOT EXISTS driver_dispatch_distance_band_m integer NOT NULL DEFAULT 250
  CHECK (driver_dispatch_distance_band_m BETWEEN 25 AND 2000);

CREATE TABLE IF NOT EXISTS public.driver_dispatch_runs (
  order_id uuid PRIMARY KEY REFERENCES public.orders(id) ON DELETE CASCADE,
  status text NOT NULL CHECK (status IN ('SEARCHING','ASSIGNED','EXHAUSTED','CANCELLED')),
  current_batch_number integer NOT NULL DEFAULT 1 CHECK (current_batch_number > 0),
  current_batch_expires_at timestamptz,
  started_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  completed_at timestamptz
);

CREATE TABLE IF NOT EXISTS public.driver_dispatch_offers (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id uuid NOT NULL REFERENCES public.orders(id) ON DELETE CASCADE,
  driver_id uuid NOT NULL REFERENCES public.driver_profiles(user_id) ON DELETE CASCADE,
  batch_number integer NOT NULL CHECK (batch_number > 0),
  distance_m numeric(12,2) NOT NULL CHECK (distance_m >= 0),
  status text NOT NULL CHECK (status IN ('QUEUED','OFFERED','DECLINED','EXPIRED','ACCEPTED','CANCELLED')),
  offered_at timestamptz,
  expires_at timestamptz,
  responded_at timestamptz,
  response_reason text,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT driver_dispatch_offers_order_driver_key UNIQUE (order_id, driver_id)
);

CREATE INDEX IF NOT EXISTS driver_dispatch_offers_driver_status_idx
  ON public.driver_dispatch_offers (driver_id, status, expires_at);
CREATE INDEX IF NOT EXISTS driver_dispatch_offers_order_batch_status_idx
  ON public.driver_dispatch_offers (order_id, batch_number, status);

ALTER TABLE public.driver_dispatch_runs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.driver_dispatch_offers ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.driver_dispatch_runs FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON public.driver_dispatch_offers FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION private.activate_wasel_dispatch_batch(
  p_order_id uuid,
  p_batch_number integer,
  p_expires_at timestamptz
)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'private', 'auth', 'extensions'
AS $function$
DECLARE
  v_offer record;
  v_activated integer := 0;
  v_eligible boolean;
BEGIN
  FOR v_offer IN
    SELECT id, driver_id
      FROM public.driver_dispatch_offers
     WHERE order_id = p_order_id
       AND batch_number = p_batch_number
       AND status = 'QUEUED'
     ORDER BY distance_m, driver_id
  LOOP
    -- Lock each driver row before reserving an active offer. SKIP LOCKED makes
    -- simultaneous dispatches for different orders safe without deadlocks.
    PERFORM 1
      FROM public.driver_profiles
     WHERE user_id = v_offer.driver_id
     FOR UPDATE SKIP LOCKED;

    IF NOT FOUND THEN
      UPDATE public.driver_dispatch_offers
         SET status = 'CANCELLED', responded_at = now()
       WHERE id = v_offer.id AND status = 'QUEUED';
      CONTINUE;
    END IF;

    SELECT (
      dp.is_online = true
      AND dp.is_available_for_dispatch = true
      AND dp.zone_id = o.zone_id
      AND u.is_active = true
      AND u.is_verified = true
      AND z.is_active = true
      AND w.prepaid_balance_p >= round(
        o.delivery_fee_d * COALESCE(o.commission_rate_snapshot, 0) / 100, 2
      )
      AND EXISTS (
        SELECT 1 FROM public.driver_locations dl
         WHERE dl.driver_id = dp.user_id
           AND dl.recorded_at >= now() - interval '90 seconds'
      )
      AND NOT EXISTS (
        SELECT 1 FROM public.orders active_order
         WHERE active_order.driver_id = dp.user_id
           AND active_order.id <> p_order_id
           AND active_order.status IN
             ('DRIVER_ASSIGNED','DRIVER_ACCEPTED','PICKED_UP','ON_THE_WAY')
      )
      AND NOT EXISTS (
        SELECT 1 FROM public.driver_dispatch_offers other_offer
        JOIN public.driver_dispatch_runs other_run
          ON other_run.order_id = other_offer.order_id
        WHERE other_offer.driver_id = dp.user_id
          AND other_offer.order_id <> p_order_id
          AND other_run.status = 'SEARCHING'
          AND other_offer.status = 'OFFERED'
          AND other_offer.expires_at > now()
      )
    )
      INTO v_eligible
      FROM public.driver_profiles dp
      JOIN public.users u ON u.id = dp.user_id
      JOIN public.service_zones z ON z.id = dp.zone_id
      JOIN public.driver_wallets w ON w.driver_id = dp.user_id
      JOIN public.orders o ON o.id = p_order_id
     WHERE dp.user_id = v_offer.driver_id;

    IF COALESCE(v_eligible, false) THEN
      UPDATE public.driver_dispatch_offers
         SET status = 'OFFERED',
             offered_at = now(),
             expires_at = p_expires_at
       WHERE id = v_offer.id AND status = 'QUEUED';
      IF FOUND THEN
        v_activated := v_activated + 1;
      END IF;
    ELSE
      UPDATE public.driver_dispatch_offers
         SET status = 'CANCELLED', responded_at = now()
       WHERE id = v_offer.id AND status = 'QUEUED';
    END IF;
  END LOOP;

  RETURN v_activated;
END
$function$;

CREATE OR REPLACE FUNCTION private.start_wasel_driver_dispatch(p_order_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'private', 'auth', 'extensions'
AS $function$
DECLARE
  v_order public.orders%ROWTYPE;
  v_run public.driver_dispatch_runs%ROWTYPE;
  v_timeout integer;
  v_band integer;
  v_added integer := 0;
  v_expires_at timestamptz;
  v_activated integer := 0;
  v_first_batch integer;
BEGIN
  SELECT * INTO v_order
    FROM public.orders
   WHERE id = p_order_id
   FOR UPDATE;

  IF v_order.id IS NULL THEN
    RAISE EXCEPTION 'ORDER_NOT_FOUND' USING ERRCODE = 'P0002';
  END IF;
  IF v_order.status <> 'READY' OR v_order.driver_id IS NOT NULL THEN
    RETURN jsonb_build_object('orderId', p_order_id, 'status', v_order.status);
  END IF;

  SELECT * INTO v_run
    FROM public.driver_dispatch_runs
   WHERE order_id = p_order_id
   FOR UPDATE;

  IF v_run.status IN ('SEARCHING','ASSIGNED','CANCELLED') THEN
    RETURN jsonb_build_object('orderId', p_order_id, 'status', v_run.status, 'alreadyStarted', true);
  END IF;

  SELECT COALESCE(driver_offer_timeout_seconds, 30),
         COALESCE(driver_dispatch_distance_band_m, 250)
    INTO v_timeout, v_band
    FROM public.platform_settings
   WHERE id = 1;

  v_timeout := COALESCE(v_timeout, 30);
  v_band := COALESCE(v_band, 250);
  IF v_timeout < 5 OR v_timeout > 600 OR v_band < 25 OR v_band > 2000 THEN
    RAISE EXCEPTION 'INVALID_DRIVER_DISPATCH_CONFIGURATION' USING ERRCODE = '55000';
  END IF;
  IF v_order.commission_rate_snapshot IS NULL
     OR v_order.commission_rate_snapshot < 0
     OR v_order.commission_rate_snapshot > 100 THEN
    RAISE EXCEPTION 'COMMISSION_RATE_SNAPSHOT_MISSING' USING ERRCODE = '55000';
  END IF;

  INSERT INTO public.driver_dispatch_runs
    (order_id, status, current_batch_number, current_batch_expires_at,
     started_at, updated_at, completed_at)
  VALUES (p_order_id, 'SEARCHING', 1, NULL, now(), now(), NULL)
  ON CONFLICT (order_id) DO UPDATE
    SET status = 'SEARCHING',
        current_batch_number = 1,
        current_batch_expires_at = NULL,
        started_at = now(),
        updated_at = now(),
        completed_at = NULL;

  -- Each eligible driver is enrolled only once for this order. Declined and
  -- expired offers remain as history and are not sent repeatedly.
  WITH latest_locations AS (
    SELECT DISTINCT ON (dl.driver_id)
           dl.driver_id, dl.location, dl.recorded_at
      FROM public.driver_locations dl
     ORDER BY dl.driver_id, dl.recorded_at DESC, dl.id DESC
  ),
  eligible AS (
    SELECT dp.user_id AS driver_id,
           round(public.st_distance(ll.location, r.location)::numeric, 2) AS distance_m
      FROM public.driver_profiles dp
      JOIN public.users u ON u.id = dp.user_id
      JOIN public.service_zones z ON z.id = dp.zone_id
      JOIN public.driver_wallets w ON w.driver_id = dp.user_id
      JOIN latest_locations ll ON ll.driver_id = dp.user_id
      JOIN public.restaurants r ON r.id = v_order.restaurant_id
     WHERE dp.zone_id = v_order.zone_id
       AND z.is_active = true
       AND dp.is_online = true
       AND dp.is_available_for_dispatch = true
       AND u.is_active = true
       AND u.is_verified = true
       AND ll.recorded_at >= now() - interval '90 seconds'
       AND w.prepaid_balance_p >= round(
             v_order.delivery_fee_d * v_order.commission_rate_snapshot / 100, 2
           )
       AND NOT EXISTS (
         SELECT 1 FROM public.orders active_order
          WHERE active_order.driver_id = dp.user_id
            AND active_order.id <> p_order_id
            AND active_order.status IN
              ('DRIVER_ASSIGNED','DRIVER_ACCEPTED','PICKED_UP','ON_THE_WAY')
       )
       AND NOT EXISTS (
         SELECT 1 FROM public.driver_dispatch_offers previous
          WHERE previous.order_id = p_order_id
            AND previous.driver_id = dp.user_id
            AND previous.status IN ('DECLINED','EXPIRED','ACCEPTED')
       )
       AND NOT EXISTS (
         SELECT 1 FROM public.driver_dispatch_offers other_offer
         JOIN public.driver_dispatch_runs other_run
           ON other_run.order_id = other_offer.order_id
          WHERE other_offer.driver_id = dp.user_id
            AND other_offer.order_id <> p_order_id
            AND other_run.status = 'SEARCHING'
            AND other_offer.status = 'OFFERED'
            AND other_offer.expires_at > now()
       )
  ),
  min_distance AS (
    SELECT min(distance_m) AS minimum_m FROM eligible
  ),
  tiered AS (
    SELECT e.driver_id,
           e.distance_m,
           floor((e.distance_m - m.minimum_m) / v_band)::integer + 1 AS batch_number
      FROM eligible e
      CROSS JOIN min_distance m
  )
  INSERT INTO public.driver_dispatch_offers AS existing
    (order_id, driver_id, batch_number, distance_m, status)
  SELECT p_order_id, driver_id, batch_number, distance_m, 'QUEUED'
    FROM tiered
  ON CONFLICT (order_id, driver_id) DO UPDATE
    SET batch_number = EXCLUDED.batch_number,
        distance_m = EXCLUDED.distance_m,
        status = 'QUEUED',
        offered_at = NULL,
        expires_at = NULL,
        responded_at = NULL,
        response_reason = NULL,
        created_at = now()
    WHERE existing.status = 'CANCELLED';

  GET DIAGNOSTICS v_added = ROW_COUNT;

  SELECT min(batch_number)
    INTO v_first_batch
    FROM public.driver_dispatch_offers
   WHERE order_id = p_order_id AND status = 'QUEUED';

  IF v_first_batch IS NULL THEN
    UPDATE public.driver_dispatch_runs
       SET status = 'EXHAUSTED',
           current_batch_expires_at = NULL,
           completed_at = now(),
           updated_at = now()
     WHERE order_id = p_order_id;

    RETURN jsonb_build_object(
      'orderId', p_order_id, 'status', 'EXHAUSTED',
      'newCandidateCount', v_added, 'reason', 'NO_NEW_ELIGIBLE_DRIVERS'
    );
  END IF;

  v_expires_at := now() + make_interval(secs => v_timeout);
  v_activated := private.activate_wasel_dispatch_batch(
    p_order_id, v_first_batch, v_expires_at
  );

  IF v_activated = 0 THEN
    -- Let the advance routine skip empty/ineligible cohorts.
    RETURN private.advance_wasel_driver_dispatch(p_order_id);
  END IF;

  UPDATE public.driver_dispatch_runs
     SET current_batch_number = v_first_batch,
         current_batch_expires_at = v_expires_at,
         updated_at = now()
   WHERE order_id = p_order_id;

  RETURN jsonb_build_object(
    'orderId', p_order_id,
    'status', 'SEARCHING',
    'candidateCount', v_added,
    'offeredDriverCount', v_activated,
    'batchNumber', v_first_batch,
    'offerTimeoutSeconds', v_timeout,
    'distanceBandMeters', v_band
  );
END
$function$;

CREATE OR REPLACE FUNCTION private.advance_wasel_driver_dispatch(p_order_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'private', 'auth', 'extensions'
AS $function$
DECLARE
  v_order public.orders%ROWTYPE;
  v_run public.driver_dispatch_runs%ROWTYPE;
  v_next_batch integer;
  v_timeout integer;
  v_expires_at timestamptz;
  v_activated integer;
BEGIN
  SELECT * INTO v_order
    FROM public.orders
   WHERE id = p_order_id
   FOR UPDATE;

  IF v_order.id IS NULL THEN
    RETURN jsonb_build_object('orderId', p_order_id, 'status', 'ORDER_NOT_FOUND');
  END IF;

  SELECT * INTO v_run
    FROM public.driver_dispatch_runs
   WHERE order_id = p_order_id
   FOR UPDATE;

  IF v_run.order_id IS NULL OR v_run.status <> 'SEARCHING'
     OR v_order.status <> 'READY' OR v_order.driver_id IS NOT NULL THEN
    RETURN jsonb_build_object(
      'orderId', p_order_id,
      'status', COALESCE(v_run.status, v_order.status)
    );
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.driver_dispatch_offers
     WHERE order_id = p_order_id
       AND batch_number = v_run.current_batch_number
       AND status = 'OFFERED'
       AND expires_at > now()
  ) THEN
    RETURN jsonb_build_object(
      'orderId', p_order_id, 'status', 'SEARCHING',
      'batchNumber', v_run.current_batch_number,
      'waitingForCurrentBatch', true
    );
  END IF;

  UPDATE public.driver_dispatch_offers
     SET status = 'EXPIRED', responded_at = now()
   WHERE order_id = p_order_id
     AND batch_number = v_run.current_batch_number
     AND status = 'OFFERED'
     AND expires_at <= now();

  SELECT COALESCE(driver_offer_timeout_seconds, 30)
    INTO v_timeout
    FROM public.platform_settings
   WHERE id = 1;
  v_timeout := COALESCE(v_timeout, 30);

  LOOP
    SELECT min(batch_number)
      INTO v_next_batch
      FROM public.driver_dispatch_offers
     WHERE order_id = p_order_id AND status = 'QUEUED';

    IF v_next_batch IS NULL THEN
      UPDATE public.driver_dispatch_runs
         SET status = 'EXHAUSTED',
             current_batch_expires_at = NULL,
             completed_at = now(),
             updated_at = now()
       WHERE order_id = p_order_id;

      RETURN jsonb_build_object('orderId', p_order_id, 'status', 'EXHAUSTED');
    END IF;

    v_expires_at := now() + make_interval(secs => v_timeout);
    v_activated := private.activate_wasel_dispatch_batch(
      p_order_id, v_next_batch, v_expires_at
    );

    IF v_activated > 0 THEN
      UPDATE public.driver_dispatch_runs
         SET current_batch_number = v_next_batch,
             current_batch_expires_at = v_expires_at,
             updated_at = now()
       WHERE order_id = p_order_id;

      RETURN jsonb_build_object(
        'orderId', p_order_id,
        'status', 'SEARCHING',
        'batchNumber', v_next_batch,
        'offeredDriverCount', v_activated,
        'offerTimeoutSeconds', v_timeout
      );
    END IF;
  END LOOP;
END
$function$;

CREATE OR REPLACE FUNCTION private.process_wasel_driver_dispatch_queue()
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'private', 'auth', 'extensions'
AS $function$
DECLARE
  v_order_id uuid;
  v_processed integer := 0;
BEGIN
  FOR v_order_id IN
    SELECT order_id
      FROM public.driver_dispatch_runs
     WHERE status = 'SEARCHING'
       AND current_batch_expires_at <= now()
     ORDER BY current_batch_expires_at
     LIMIT 100
  LOOP
    PERFORM private.advance_wasel_driver_dispatch(v_order_id);
    v_processed := v_processed + 1;
  END LOOP;

  -- Retry exhausted READY orders only when a newly eligible driver with a fresh
  -- GPS fix exists. Previous declined/expired drivers are not re-offered.
  FOR v_order_id IN
    SELECT o.id
      FROM public.orders o
      LEFT JOIN public.driver_dispatch_runs run ON run.order_id = o.id
     WHERE o.status = 'READY'
       AND o.driver_id IS NULL
       AND (run.order_id IS NULL OR run.status = 'EXHAUSTED')
       AND EXISTS (
         SELECT 1
           FROM public.driver_profiles dp
           JOIN public.users u ON u.id = dp.user_id
           JOIN public.service_zones z ON z.id = dp.zone_id
           JOIN public.driver_wallets w ON w.driver_id = dp.user_id
           JOIN public.driver_locations dl ON dl.driver_id = dp.user_id
           JOIN public.restaurants r ON r.id = o.restaurant_id
          WHERE dp.zone_id = o.zone_id
            AND dp.is_online = true
            AND dp.is_available_for_dispatch = true
            AND u.is_active = true
            AND u.is_verified = true
            AND z.is_active = true
            AND w.prepaid_balance_p >= round(
              o.delivery_fee_d * COALESCE(o.commission_rate_snapshot, 0) / 100, 2
            )
            AND dl.recorded_at >= now() - interval '90 seconds'
            AND NOT EXISTS (
              SELECT 1 FROM public.driver_dispatch_offers previous
               WHERE previous.order_id = o.id
                 AND previous.driver_id = dp.user_id
                 AND previous.status IN ('DECLINED','EXPIRED','ACCEPTED')
            )
            AND NOT EXISTS (
              SELECT 1 FROM public.orders active_order
               WHERE active_order.driver_id = dp.user_id
                 AND active_order.id <> o.id
                 AND active_order.status IN
                   ('DRIVER_ASSIGNED','DRIVER_ACCEPTED','PICKED_UP','ON_THE_WAY')
            )
        )
     ORDER BY o.updated_at
     LIMIT 100
  LOOP
    PERFORM private.start_wasel_driver_dispatch(v_order_id);
    v_processed := v_processed + 1;
  END LOOP;

  RETURN v_processed;
END
$function$;

CREATE OR REPLACE FUNCTION public.wasel_list_driver_dispatch_offers()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'private', 'auth', 'extensions'
AS $function$
DECLARE
  v_actor_id uuid := private.current_app_user_id();
BEGIN
  IF auth.uid() IS NULL OR v_actor_id IS NULL OR NOT private.has_role('DRIVER') THEN
    RAISE EXCEPTION 'DRIVER_REQUIRED' USING ERRCODE = '42501';
  END IF;

  RETURN COALESCE((
    SELECT jsonb_agg(
      jsonb_build_object(
        'id', o.id,
        'order_number', o.order_number,
        'status', 'DRIVER_ASSIGNED',
        'driver_id', v_actor_id,
        'restaurant_id', o.restaurant_id,
        'zone_id', o.zone_id,
        'food_amount_f', o.food_amount_f,
        'delivery_fee_d', o.delivery_fee_d,
        'delivery_fee_paid_by', o.delivery_fee_paid_by,
        'total_customer_due', o.total_customer_due,
        'is_delivery_completed', o.is_delivery_completed,
        'is_commission_deducted', o.is_commission_deducted,
        'created_at', o.created_at,
        'driver_offer_expires_at', offer.expires_at,
        'driver_dispatch_batch_number', offer.batch_number
      )
      ORDER BY offer.distance_m, o.created_at
    )
      FROM public.driver_dispatch_offers offer
      JOIN public.driver_dispatch_runs run ON run.order_id = offer.order_id
      JOIN public.orders o ON o.id = offer.order_id
      JOIN public.driver_profiles dp ON dp.user_id = v_actor_id
     WHERE offer.driver_id = v_actor_id
       AND offer.status = 'OFFERED'
       AND offer.expires_at > now()
       AND offer.batch_number = run.current_batch_number
       AND run.status = 'SEARCHING'
       AND o.status = 'READY'
       AND o.driver_id IS NULL
       AND dp.is_online = true
       AND dp.is_available_for_dispatch = true
  ), '[]'::jsonb);
END
$function$;

CREATE OR REPLACE FUNCTION public.wasel_accept_driver_offer(p_order_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'private', 'auth', 'extensions'
AS $function$
DECLARE
  v_actor_id uuid := private.current_app_user_id();
  v_order public.orders%ROWTYPE;
  v_run public.driver_dispatch_runs%ROWTYPE;
  v_offer public.driver_dispatch_offers%ROWTYPE;
  v_delivery public.deliveries%ROWTYPE;
  v_driver record;
  v_wallet_balance numeric(14,2);
  v_required_commission numeric(14,2);
  v_advance jsonb;
BEGIN
  IF auth.uid() IS NULL OR v_actor_id IS NULL OR NOT private.has_role('DRIVER') THEN
    RAISE EXCEPTION 'DRIVER_REQUIRED' USING ERRCODE = '42501';
  END IF;
  IF p_order_id IS NULL THEN
    RAISE EXCEPTION 'ORDER_ID_REQUIRED' USING ERRCODE = '22023';
  END IF;

  -- This order-row lock is the global single-winner gate.
  SELECT * INTO v_order
    FROM public.orders
   WHERE id = p_order_id
   FOR UPDATE;
  IF v_order.id IS NULL THEN
    RAISE EXCEPTION 'ORDER_NOT_FOUND' USING ERRCODE = 'P0002';
  END IF;

  -- Backward compatibility for already-created legacy single-driver offers.
  IF v_order.status = 'DRIVER_ASSIGNED' AND v_order.driver_id = v_actor_id THEN
    SELECT * INTO v_delivery
      FROM public.deliveries
     WHERE order_id = p_order_id AND driver_id = v_actor_id
     FOR UPDATE;

    IF v_delivery.order_id IS NULL OR v_delivery.accepted_at IS NOT NULL THEN
      RAISE EXCEPTION 'DRIVER_OFFER_NOT_AVAILABLE' USING ERRCODE = '42501';
    END IF;
    IF v_delivery.offer_expires_at <= now() THEN
      UPDATE public.orders SET driver_id = NULL, status = 'READY', updated_at = now()
       WHERE id = p_order_id;
      DELETE FROM public.deliveries WHERE order_id = p_order_id;
      UPDATE public.driver_profiles SET is_available_for_dispatch = is_online
       WHERE user_id = v_actor_id;
      RETURN jsonb_build_object('id', p_order_id, 'status', 'READY', 'offerExpired', true);
    END IF;

    UPDATE public.deliveries SET accepted_at = now()
     WHERE order_id = p_order_id AND driver_id = v_actor_id;
    UPDATE public.orders SET status = 'DRIVER_ACCEPTED', updated_at = now()
     WHERE id = p_order_id;
    INSERT INTO public.order_status_history
      (order_id, from_status, to_status, changed_by_user_id, note)
    VALUES (p_order_id, 'DRIVER_ASSIGNED', 'DRIVER_ACCEPTED', v_actor_id,
            'قبل السائق عرض التوصيل السابق.');
    RETURN jsonb_build_object('id', p_order_id, 'status', 'DRIVER_ACCEPTED');
  END IF;

  IF v_order.status <> 'READY' OR v_order.driver_id IS NOT NULL THEN
    RAISE EXCEPTION 'ORDER_ALREADY_CLAIMED' USING ERRCODE = '23505';
  END IF;

  SELECT * INTO v_run
    FROM public.driver_dispatch_runs
   WHERE order_id = p_order_id
   FOR UPDATE;
  IF v_run.order_id IS NULL OR v_run.status <> 'SEARCHING' THEN
    RAISE EXCEPTION 'DRIVER_DISPATCH_NOT_ACTIVE' USING ERRCODE = '22023';
  END IF;

  SELECT * INTO v_offer
    FROM public.driver_dispatch_offers
   WHERE order_id = p_order_id
     AND driver_id = v_actor_id
     AND batch_number = v_run.current_batch_number
     AND status = 'OFFERED'
   FOR UPDATE;

  IF v_offer.order_id IS NULL THEN
    RAISE EXCEPTION 'DRIVER_OFFER_NOT_AVAILABLE' USING ERRCODE = '42501';
  END IF;
  IF v_offer.expires_at <= now() THEN
    UPDATE public.driver_dispatch_offers
       SET status = 'EXPIRED', responded_at = now()
     WHERE id = v_offer.id;
    v_advance := private.advance_wasel_driver_dispatch(p_order_id);
    RETURN jsonb_build_object(
      'id', p_order_id, 'status', 'READY',
      'offerExpired', true, 'dispatch', v_advance
    );
  END IF;

  SELECT u.is_active, u.is_verified, dp.is_online, dp.is_available_for_dispatch,
         dp.zone_id, z.is_active AS zone_is_active
    INTO v_driver
    FROM public.driver_profiles dp
    JOIN public.users u ON u.id = dp.user_id
    LEFT JOIN public.service_zones z ON z.id = dp.zone_id
   WHERE dp.user_id = v_actor_id
   FOR UPDATE OF dp, u;

  IF v_driver.zone_id IS NULL
     OR v_driver.is_active IS DISTINCT FROM true
     OR v_driver.is_verified IS DISTINCT FROM true
     OR v_driver.is_online IS DISTINCT FROM true
     OR v_driver.is_available_for_dispatch IS DISTINCT FROM true
     OR v_driver.zone_id <> v_order.zone_id
     OR v_driver.zone_is_active IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'DRIVER_NO_LONGER_ELIGIBLE' USING ERRCODE = '22023';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.orders active_order
     WHERE active_order.driver_id = v_actor_id
       AND active_order.id <> p_order_id
       AND active_order.status IN ('DRIVER_ASSIGNED','DRIVER_ACCEPTED','PICKED_UP','ON_THE_WAY')
  ) THEN
    RAISE EXCEPTION 'DRIVER_ALREADY_HAS_ACTIVE_ORDER' USING ERRCODE = '23505';
  END IF;

  v_required_commission := round(
    v_order.delivery_fee_d * v_order.commission_rate_snapshot / 100, 2
  );
  SELECT prepaid_balance_p INTO v_wallet_balance
    FROM public.driver_wallets
   WHERE driver_id = v_actor_id
   FOR UPDATE;
  IF v_wallet_balance IS NULL OR v_wallet_balance < v_required_commission THEN
    RAISE EXCEPTION 'DRIVER_PREPAID_BALANCE_INSUFFICIENT' USING ERRCODE = '22023';
  END IF;

  -- Atomically make this driver the only winner and cancel every sibling/farther offer.
  UPDATE public.driver_dispatch_offers
     SET status = CASE WHEN driver_id = v_actor_id THEN 'ACCEPTED' ELSE 'CANCELLED' END,
         responded_at = now()
   WHERE order_id = p_order_id
     AND status IN ('QUEUED','OFFERED');

  UPDATE public.driver_dispatch_runs
     SET status = 'ASSIGNED',
         current_batch_expires_at = NULL,
         completed_at = now(),
         updated_at = now()
   WHERE order_id = p_order_id;

  UPDATE public.orders
     SET driver_id = v_actor_id, status = 'DRIVER_ACCEPTED', updated_at = now()
   WHERE id = p_order_id;

  UPDATE public.driver_profiles
     SET is_available_for_dispatch = false
   WHERE user_id = v_actor_id;

  INSERT INTO public.deliveries
    (order_id, driver_id, assigned_at, offer_expires_at, accepted_at, picked_up_at, delivered_at)
  VALUES
    (p_order_id, v_actor_id, now(), now(), now(), NULL, NULL);

  INSERT INTO public.order_status_history
    (order_id, from_status, to_status, changed_by_user_id, note)
  VALUES
    (p_order_id, 'READY', 'DRIVER_ACCEPTED', v_actor_id,
     'قبل السائق العرض الجماعي؛ ألغيت كل عروض الدفعة الحالية والدفعات الأبعد.');

  RETURN jsonb_build_object(
    'id', p_order_id, 'driverId', v_actor_id,
    'status', 'DRIVER_ACCEPTED', 'singleWinner', true
  );
END
$function$;

CREATE OR REPLACE FUNCTION public.wasel_decline_driver_offer(p_order_id uuid, p_reason text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'private', 'auth', 'extensions'
AS $function$
DECLARE
  v_actor_id uuid := private.current_app_user_id();
  v_order public.orders%ROWTYPE;
  v_run public.driver_dispatch_runs%ROWTYPE;
  v_offer public.driver_dispatch_offers%ROWTYPE;
  v_delivery public.deliveries%ROWTYPE;
  v_advance jsonb;
BEGIN
  IF auth.uid() IS NULL OR v_actor_id IS NULL OR NOT private.has_role('DRIVER') THEN
    RAISE EXCEPTION 'DRIVER_REQUIRED' USING ERRCODE = '42501';
  END IF;
  IF p_order_id IS NULL OR length(btrim(COALESCE(p_reason,''))) < 3
     OR length(p_reason) > 500 THEN
    RAISE EXCEPTION 'DECLINE_REASON_REQUIRED' USING ERRCODE = '22023';
  END IF;

  SELECT * INTO v_order
    FROM public.orders
   WHERE id = p_order_id
   FOR UPDATE;
  IF v_order.id IS NULL THEN
    RAISE EXCEPTION 'ORDER_NOT_FOUND' USING ERRCODE = 'P0002';
  END IF;

  IF v_order.status = 'READY' AND v_order.driver_id IS NULL THEN
    SELECT * INTO v_run
      FROM public.driver_dispatch_runs
     WHERE order_id = p_order_id
     FOR UPDATE;
    IF v_run.order_id IS NULL OR v_run.status <> 'SEARCHING' THEN
      RAISE EXCEPTION 'DRIVER_DISPATCH_NOT_ACTIVE' USING ERRCODE = '22023';
    END IF;

    SELECT * INTO v_offer
      FROM public.driver_dispatch_offers
     WHERE order_id = p_order_id
       AND driver_id = v_actor_id
       AND batch_number = v_run.current_batch_number
       AND status = 'OFFERED'
     FOR UPDATE;
    IF v_offer.order_id IS NULL THEN
      RAISE EXCEPTION 'OFFER_NOT_ASSIGNED_TO_CURRENT_DRIVER' USING ERRCODE = '42501';
    END IF;

    UPDATE public.driver_dispatch_offers
       SET status = CASE WHEN expires_at <= now() THEN 'EXPIRED' ELSE 'DECLINED' END,
           responded_at = now(),
           response_reason = btrim(p_reason)
     WHERE id = v_offer.id;

    v_advance := private.advance_wasel_driver_dispatch(p_order_id);
    RETURN jsonb_build_object(
      'id', p_order_id, 'status', 'READY', 'offerDeclined', true,
      'dispatch', v_advance
    );
  END IF;

  -- Legacy single-driver offer support.
  IF v_order.driver_id IS DISTINCT FROM v_actor_id
     OR v_order.status <> 'DRIVER_ASSIGNED' THEN
    RAISE EXCEPTION 'OFFER_NOT_ASSIGNED_TO_CURRENT_DRIVER' USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_delivery
    FROM public.deliveries
   WHERE order_id = p_order_id AND driver_id = v_actor_id AND accepted_at IS NULL
   FOR UPDATE;

  IF v_delivery.order_id IS NULL THEN
    RAISE EXCEPTION 'OFFER_NOT_AVAILABLE_FOR_DECLINE' USING ERRCODE = '22023';
  END IF;

  UPDATE public.orders SET driver_id = NULL, status = 'READY', updated_at = now()
   WHERE id = p_order_id;
  DELETE FROM public.deliveries WHERE order_id = p_order_id;
  UPDATE public.driver_profiles SET is_available_for_dispatch = is_online
   WHERE user_id = v_actor_id;

  INSERT INTO public.order_status_history
    (order_id, from_status, to_status, changed_by_user_id, note)
  VALUES
    (p_order_id, 'DRIVER_ASSIGNED', 'READY', v_actor_id,
     'رفض السائق عرض التوصيل السابق: ' || btrim(p_reason));

  RETURN jsonb_build_object('id', p_order_id, 'status', 'READY', 'offerDeclined', true);
END
$function$;

CREATE OR REPLACE FUNCTION public.wasel_record_driver_location(p_lat double precision, p_lng double precision)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'private', 'auth', 'extensions'
AS $function$
DECLARE
  v_actor_id uuid := private.current_app_user_id();
  v_is_online boolean;
  v_location_id bigint;
  v_recorded_at timestamptz;
BEGIN
  IF auth.uid() IS NULL OR v_actor_id IS NULL OR NOT private.has_role('DRIVER') THEN
    RAISE EXCEPTION 'DRIVER_REQUIRED' USING ERRCODE = '42501';
  END IF;
  IF p_lat IS NULL OR p_lng IS NULL
     OR p_lat NOT BETWEEN -90 AND 90 OR p_lng NOT BETWEEN -180 AND 180
     OR p_lat::text IN ('NaN','Infinity','-Infinity')
     OR p_lng::text IN ('NaN','Infinity','-Infinity') THEN
    RAISE EXCEPTION 'INVALID_GPS_COORDINATES' USING ERRCODE = '22023';
  END IF;

  SELECT is_online INTO v_is_online
    FROM public.driver_profiles
   WHERE user_id = v_actor_id
   FOR SHARE;
  IF v_is_online IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'DRIVER_MUST_BE_ONLINE' USING ERRCODE = '42501';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.driver_locations
     WHERE driver_id = v_actor_id
       AND recorded_at > now() - interval '5 seconds'
  ) THEN
    RETURN jsonb_build_object('accepted', false, 'throttled', true);
  END IF;

  -- Online drivers publish their location before they receive an order as well.
  INSERT INTO public.driver_locations (driver_id, location, recorded_at)
  VALUES (
    v_actor_id,
    public.st_setsrid(public.st_makepoint(p_lng, p_lat), 4326)::public.geography,
    now()
  )
  RETURNING id, recorded_at INTO v_location_id, v_recorded_at;

  RETURN jsonb_build_object(
    'accepted', true,
    'tracking', true,
    'recordedAt', v_recorded_at,
    'locationId', v_location_id
  );
END
$function$;

-- Start automatic dispatch inside the same transaction that changes an order to READY.
CREATE OR REPLACE FUNCTION private.trigger_start_wasel_dispatch_on_ready()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'private', 'auth', 'extensions'
AS $function$
BEGIN
  IF NEW.status = 'READY'
     AND OLD.status IS DISTINCT FROM 'READY'
     AND NEW.driver_id IS NULL THEN
    PERFORM private.start_wasel_driver_dispatch(NEW.id);
  ELSIF NEW.status = 'CANCELLED' THEN
    UPDATE public.driver_dispatch_offers
       SET status = 'CANCELLED', responded_at = now()
     WHERE order_id = NEW.id AND status IN ('QUEUED','OFFERED');
    UPDATE public.driver_dispatch_runs
       SET status = 'CANCELLED',
           current_batch_expires_at = NULL,
           completed_at = now(),
           updated_at = now()
     WHERE order_id = NEW.id AND status = 'SEARCHING';
  END IF;
  RETURN NEW;
END
$function$;

DROP TRIGGER IF EXISTS wasel_auto_dispatch_on_ready ON public.orders;
CREATE TRIGGER wasel_auto_dispatch_on_ready
AFTER UPDATE OF status ON public.orders
FOR EACH ROW
EXECUTE FUNCTION private.trigger_start_wasel_dispatch_on_ready();

-- Acceptance from legacy direct assignment is still supported; new cohort offers
-- are accepted through wasel_accept_driver_offer and never create two deliveries.
CREATE OR REPLACE FUNCTION public.wasel_assign_driver(p_order_id uuid, p_driver_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'private', 'auth', 'extensions'
AS $function$
DECLARE
  v_actor_id uuid := private.current_app_user_id();
  v_order public.orders%ROWTYPE;
  v_run public.driver_dispatch_runs%ROWTYPE;
  v_driver record;
  v_timeout integer;
  v_rate numeric(5,2);
  v_required numeric(14,2);
  v_balance numeric(14,2);
BEGIN
  IF auth.uid() IS NULL OR v_actor_id IS NULL
     OR NOT (private.has_role('ADMIN') OR private.has_role('SUPER_ADMIN')) THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED' USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF v_order.id IS NULL THEN RAISE EXCEPTION 'ORDER_NOT_FOUND' USING ERRCODE = 'P0002'; END IF;
  IF v_order.status <> 'READY' OR v_order.driver_id IS NOT NULL THEN
    RAISE EXCEPTION 'ORDER_NOT_READY_FOR_DRIVER_ASSIGNMENT' USING ERRCODE = '22023';
  END IF;

  SELECT * INTO v_run
    FROM public.driver_dispatch_runs WHERE order_id = p_order_id FOR UPDATE;
  IF v_run.status = 'SEARCHING' THEN
    RAISE EXCEPTION 'AUTOMATIC_DRIVER_DISPATCH_IN_PROGRESS' USING ERRCODE = '22023';
  END IF;

  IF v_run.status IS DISTINCT FROM 'EXHAUSTED' THEN
    RAISE EXCEPTION 'AUTOMATIC_DRIVER_DISPATCH_MUST_EXHAUST_FIRST' USING ERRCODE = '22023';
  END IF;

  SELECT u.is_active, u.is_verified, dp.is_online, dp.is_available_for_dispatch,
         dp.zone_id, z.is_active AS zone_is_active
    INTO v_driver
    FROM public.driver_profiles dp
    JOIN public.users u ON u.id = dp.user_id
    LEFT JOIN public.service_zones z ON z.id = dp.zone_id
   WHERE dp.user_id = p_driver_id
   FOR UPDATE OF dp, u;

  IF v_driver.zone_id IS NULL OR v_driver.is_active IS DISTINCT FROM true
     OR v_driver.is_verified IS DISTINCT FROM true
     OR v_driver.is_online IS DISTINCT FROM true
     OR v_driver.is_available_for_dispatch IS DISTINCT FROM true
     OR v_driver.zone_id <> v_order.zone_id
     OR v_driver.zone_is_active IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'DRIVER_NOT_ELIGIBLE' USING ERRCODE = '22023';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.orders active_order
     WHERE active_order.driver_id = p_driver_id
       AND active_order.id <> p_order_id
       AND active_order.status IN ('DRIVER_ASSIGNED','DRIVER_ACCEPTED','PICKED_UP','ON_THE_WAY')
  ) THEN
    RAISE EXCEPTION 'DRIVER_ALREADY_HAS_ACTIVE_ORDER' USING ERRCODE = '23505';
  END IF;

  v_rate := v_order.commission_rate_snapshot;
  IF v_rate IS NULL OR v_rate < 0 OR v_rate > 100 THEN
    RAISE EXCEPTION 'COMMISSION_RATE_SNAPSHOT_MISSING' USING ERRCODE = '55000';
  END IF;

  SELECT prepaid_balance_p INTO v_balance
    FROM public.driver_wallets WHERE driver_id = p_driver_id FOR UPDATE;
  IF v_balance IS NULL THEN RAISE EXCEPTION 'DRIVER_WALLET_MISSING' USING ERRCODE = '55000'; END IF;
  v_required := round(v_order.delivery_fee_d * v_rate / 100, 2);
  IF v_balance < v_required THEN
    RAISE EXCEPTION 'DRIVER_PREPAID_BALANCE_INSUFFICIENT' USING ERRCODE = '22023';
  END IF;

  SELECT COALESCE(driver_offer_timeout_seconds, 30)
    INTO v_timeout FROM public.platform_settings WHERE id = 1;
  v_timeout := COALESCE(v_timeout, 30);

  UPDATE public.orders SET driver_id = p_driver_id, status = 'DRIVER_ASSIGNED',
         updated_at = now()
   WHERE id = p_order_id;
  UPDATE public.driver_profiles SET is_available_for_dispatch = false
   WHERE user_id = p_driver_id;
  INSERT INTO public.deliveries
    (order_id, driver_id, offer_expires_at, accepted_at, picked_up_at, delivered_at)
  VALUES
    (p_order_id, p_driver_id, now() + make_interval(secs => v_timeout), NULL, NULL, NULL);

  UPDATE public.driver_dispatch_runs
     SET status = 'ASSIGNED', current_batch_expires_at = NULL,
         completed_at = now(), updated_at = now()
   WHERE order_id = p_order_id;
  UPDATE public.driver_dispatch_offers
     SET status = 'CANCELLED', responded_at = now()
   WHERE order_id = p_order_id AND status IN ('QUEUED','OFFERED');

  INSERT INTO public.order_status_history
    (order_id, from_status, to_status, changed_by_user_id, note)
  VALUES
    (p_order_id, 'READY', 'DRIVER_ASSIGNED', v_actor_id,
     'تم الإسناد اليدوي كحل احتياطي بعد نفاد مجموعات الإسناد التلقائي.');

  RETURN jsonb_build_object(
    'orderId', p_order_id, 'driverId', p_driver_id,
    'status', 'DRIVER_ASSIGNED', 'offerTimeoutSeconds', v_timeout
  );
END
$function$;

REVOKE ALL ON FUNCTION private.activate_wasel_dispatch_batch(uuid,integer,timestamptz) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION private.start_wasel_driver_dispatch(uuid) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION private.advance_wasel_driver_dispatch(uuid) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION private.process_wasel_driver_dispatch_queue() FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION private.trigger_start_wasel_dispatch_on_ready() FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.wasel_list_driver_dispatch_offers() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.wasel_accept_driver_offer(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.wasel_decline_driver_offer(uuid,text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.wasel_record_driver_location(double precision,double precision) FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.wasel_list_driver_dispatch_offers() TO authenticated;
GRANT EXECUTE ON FUNCTION public.wasel_accept_driver_offer(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.wasel_decline_driver_offer(uuid,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.wasel_record_driver_location(double precision,double precision) TO authenticated;
GRANT EXECUTE ON FUNCTION public.wasel_assign_driver(uuid,uuid) TO authenticated;

CREATE EXTENSION IF NOT EXISTS pg_cron WITH SCHEMA pg_catalog;

SELECT cron.unschedule(jobid)
  FROM cron.job
 WHERE jobname = 'wasel-driver-dispatch-timeouts';

SELECT cron.schedule(
  'wasel-driver-dispatch-timeouts',
  '1 second',
  'SELECT private.process_wasel_driver_dispatch_queue();'
);
