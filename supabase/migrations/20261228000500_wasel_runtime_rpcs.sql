-- WASEL Supabase runtime RPCs (source snapshot of deployed definitions).
-- Functions enforce actor identity, role, ownership and state transitions internally.
-- SECURITY DEFINER is intentional: direct table writes remain blocked by RLS/grants.


CREATE OR REPLACE FUNCTION public.wasel_assign_driver(p_order_id uuid, p_driver_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private', 'auth', 'extensions'
AS $function$
DECLARE
  v_actor_id uuid := private.current_app_user_id();
  v_order public.orders%ROWTYPE;
  v_previous_delivery public.deliveries%ROWTYPE;
  v_driver record;
  v_timeout integer;
  v_from_status text;
BEGIN
  IF auth.uid() IS NULL OR v_actor_id IS NULL
     OR NOT (private.has_role('ADMIN') OR private.has_role('SUPER_ADMIN')) THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED' USING ERRCODE = '42501';
  END IF;
  IF p_order_id IS NULL OR p_driver_id IS NULL THEN
    RAISE EXCEPTION 'INVALID_ASSIGNMENT_INPUT' USING ERRCODE = '22023';
  END IF;

  SELECT * INTO v_order
    FROM public.orders
   WHERE id = p_order_id
   FOR UPDATE;
  IF v_order.id IS NULL THEN
    RAISE EXCEPTION 'ORDER_NOT_FOUND' USING ERRCODE = 'P0002';
  END IF;
  v_from_status := v_order.status;

  IF v_order.status = 'DRIVER_ASSIGNED' AND v_order.driver_id IS NOT NULL THEN
    SELECT * INTO v_previous_delivery
      FROM public.deliveries
     WHERE order_id = p_order_id
     FOR UPDATE;
    IF v_previous_delivery.order_id IS NULL THEN
      RAISE EXCEPTION 'ASSIGNMENT_STATE_INCONSISTENT' USING ERRCODE = '55000';
    END IF;
    IF v_previous_delivery.accepted_at IS NOT NULL
       OR v_previous_delivery.offer_expires_at > now() THEN
      RAISE EXCEPTION 'CURRENT_DRIVER_OFFER_STILL_ACTIVE' USING ERRCODE = '22023';
    END IF;

    UPDATE public.driver_profiles
       SET is_available_for_dispatch = is_online
     WHERE user_id = v_order.driver_id;
    DELETE FROM public.deliveries WHERE order_id = p_order_id;

    UPDATE public.orders
       SET driver_id = NULL, status = 'READY', updated_at = now()
     WHERE id = p_order_id;

    INSERT INTO public.order_status_history
      (order_id, from_status, to_status, changed_by_user_id, note)
    VALUES
      (p_order_id, v_order.status, 'READY', v_actor_id,
       'انتهت مهلة السائق السابق، وأعيد الطلب إلى قائمة الإسناد.');
    v_from_status := 'READY';
  END IF;

  IF v_from_status <> 'READY' THEN
    RAISE EXCEPTION 'ORDER_NOT_READY_FOR_DRIVER_ASSIGNMENT' USING ERRCODE = '22023';
  END IF;

  SELECT u.is_active, u.is_verified, dp.is_online, dp.is_available_for_dispatch,
         dp.zone_id, z.is_active AS zone_is_active
    INTO v_driver
    FROM public.driver_profiles dp
    JOIN public.users u ON u.id = dp.user_id
    LEFT JOIN public.service_zones z ON z.id = dp.zone_id
   WHERE dp.user_id = p_driver_id
   FOR UPDATE OF dp, u;

  IF v_driver.zone_id IS NULL THEN
    RAISE EXCEPTION 'DRIVER_PROFILE_NOT_FOUND' USING ERRCODE = 'P0002';
  END IF;
  IF NOT v_driver.is_active OR NOT v_driver.is_verified THEN
    RAISE EXCEPTION 'DRIVER_NOT_VERIFIED_OR_ACTIVE' USING ERRCODE = '22023';
  END IF;
  IF NOT v_driver.is_online OR NOT v_driver.is_available_for_dispatch THEN
    RAISE EXCEPTION 'DRIVER_NOT_ONLINE_OR_AVAILABLE' USING ERRCODE = '22023';
  END IF;
  IF v_driver.zone_id <> v_order.zone_id OR v_driver.zone_is_active IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'DRIVER_ZONE_MISMATCH' USING ERRCODE = '22023';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.orders o
     WHERE o.driver_id = p_driver_id
       AND o.id <> p_order_id
       AND o.status IN ('DRIVER_ASSIGNED','DRIVER_ACCEPTED','PICKED_UP','ON_THE_WAY')
  ) THEN
    RAISE EXCEPTION 'DRIVER_ALREADY_HAS_ACTIVE_ORDER' USING ERRCODE = '23505';
  END IF;

  SELECT driver_offer_timeout_seconds
    INTO v_timeout
    FROM public.platform_settings
   WHERE id = 1;
  v_timeout := COALESCE(v_timeout, 30);
  IF v_timeout < 5 OR v_timeout > 600 THEN
    RAISE EXCEPTION 'INVALID_DRIVER_OFFER_TIMEOUT_CONFIGURATION' USING ERRCODE = '55000';
  END IF;

  UPDATE public.orders
     SET driver_id = p_driver_id,
         status = 'DRIVER_ASSIGNED',
         updated_at = now()
   WHERE id = p_order_id;

  UPDATE public.driver_profiles
     SET is_available_for_dispatch = false
   WHERE user_id = p_driver_id;

  INSERT INTO public.deliveries
    (order_id, driver_id, offer_expires_at, accepted_at, picked_up_at, delivered_at)
  VALUES
    (p_order_id, p_driver_id, now() + make_interval(secs => v_timeout), NULL, NULL, NULL)
  ON CONFLICT (order_id) DO UPDATE
    SET driver_id = EXCLUDED.driver_id,
        assigned_at = now(),
        offer_expires_at = EXCLUDED.offer_expires_at,
        accepted_at = NULL,
        picked_up_at = NULL,
        delivered_at = NULL;

  INSERT INTO public.order_status_history
    (order_id, from_status, to_status, changed_by_user_id, note)
  VALUES
    (p_order_id, v_from_status, 'DRIVER_ASSIGNED', v_actor_id,
     'تم تعيين السائق (مهلة القبول ' || v_timeout::text || ' ثانية).');

  RETURN jsonb_build_object(
    'orderId', p_order_id,
    'driverId', p_driver_id,
    'status', 'DRIVER_ASSIGNED',
    'offerTimeoutSeconds', v_timeout
  );
END
$function$;
REVOKE ALL ON FUNCTION public.wasel_assign_driver(p_order_id uuid, p_driver_id uuid) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.wasel_assign_driver(p_order_id uuid, p_driver_id uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.wasel_claim_first_super_admin(p_bootstrap_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private', 'auth', 'extensions'
AS $function$
DECLARE
  v_auth_id uuid := auth.uid();
  v_auth_email text;
  v_email_confirmed_at timestamptz;
  v_app_user_id uuid;
  v_roles jsonb;
  v_token_hash text;
  v_bootstrap private.wasel_first_admin_bootstrap%ROWTYPE;
BEGIN
  IF v_auth_id IS NULL THEN
    RAISE EXCEPTION 'AUTH_REQUIRED' USING ERRCODE = '28000';
  END IF;

  IF p_bootstrap_token IS NULL
     OR length(p_bootstrap_token) < 32
     OR length(p_bootstrap_token) > 512 THEN
    RAISE EXCEPTION 'INVALID_BOOTSTRAP_TOKEN' USING ERRCODE = '22023';
  END IF;

  SELECT lower(u.email), u.email_confirmed_at
    INTO v_auth_email, v_email_confirmed_at
    FROM auth.users u
   WHERE u.id = v_auth_id
   FOR UPDATE;

  IF v_auth_email IS NULL OR v_email_confirmed_at IS NULL THEN
    RAISE EXCEPTION 'VERIFIED_EMAIL_REQUIRED' USING ERRCODE = '42501';
  END IF;

  SELECT m.app_user_id
    INTO v_app_user_id
    FROM private.auth_identity_map m
   WHERE m.auth_user_id = v_auth_id;

  -- Bootstrap is limited to a brand-new self-created Auth profile. It cannot
  -- promote one of the pre-provisioned restaurant/driver profiles.
  IF v_app_user_id IS NULL OR v_app_user_id <> v_auth_id THEN
    RAISE EXCEPTION 'SELF_CREATED_PROFILE_REQUIRED' USING ERRCODE = '42501';
  END IF;

  IF NOT EXISTS (
    SELECT 1
      FROM public.users u
     WHERE u.id = v_app_user_id
       AND lower(u.email) = v_auth_email
       AND u.is_active = true
  ) THEN
    RAISE EXCEPTION 'PROFILE_NOT_ELIGIBLE' USING ERRCODE = '42501';
  END IF;

  IF NOT EXISTS (
    SELECT 1
      FROM public.user_roles ur
      JOIN public.roles r ON r.id = ur.role_id
     WHERE ur.user_id = v_app_user_id
       AND r.code = 'CUSTOMER'
  ) OR EXISTS (
    SELECT 1
      FROM public.user_roles ur
      JOIN public.roles r ON r.id = ur.role_id
     WHERE ur.user_id = v_app_user_id
       AND r.code <> 'CUSTOMER'
  ) THEN
    RAISE EXCEPTION 'CUSTOMER_ONLY_PROFILE_REQUIRED' USING ERRCODE = '42501';
  END IF;

  IF EXISTS (
    SELECT 1
      FROM public.user_roles ur
      JOIN public.roles r ON r.id = ur.role_id
     WHERE r.code IN ('ADMIN', 'SUPER_ADMIN')
  ) THEN
    RAISE EXCEPTION 'FIRST_ADMIN_ALREADY_CLAIMED' USING ERRCODE = '23505';
  END IF;

  v_token_hash := encode(extensions.digest(convert_to(p_bootstrap_token, 'UTF8'), 'sha256'), 'hex');

  SELECT *
    INTO v_bootstrap
    FROM private.wasel_first_admin_bootstrap
   WHERE singleton_id = 1
   FOR UPDATE;

  IF v_bootstrap.singleton_id IS NULL
     OR v_bootstrap.consumed_at IS NOT NULL
     OR v_bootstrap.expires_at <= now()
     OR v_bootstrap.token_hash <> v_token_hash THEN
    RAISE EXCEPTION 'INVALID_OR_EXPIRED_BOOTSTRAP_TOKEN' USING ERRCODE = '42501';
  END IF;

  INSERT INTO public.user_roles (user_id, role_id)
  SELECT v_app_user_id, r.id
    FROM public.roles r
   WHERE r.code = 'SUPER_ADMIN'
  ON CONFLICT DO NOTHING;

  IF NOT EXISTS (
    SELECT 1 FROM public.user_roles ur
    JOIN public.roles r ON r.id = ur.role_id
    WHERE ur.user_id = v_app_user_id AND r.code = 'SUPER_ADMIN'
  ) THEN
    RAISE EXCEPTION 'SUPER_ADMIN_ROLE_NOT_CONFIGURED' USING ERRCODE = '55000';
  END IF;

  UPDATE public.users SET is_verified = true, updated_at = now()
   WHERE id = v_app_user_id;

  SELECT COALESCE(jsonb_agg(r.code ORDER BY r.code), '[]'::jsonb)
    INTO v_roles
    FROM public.user_roles ur
    JOIN public.roles r ON r.id = ur.role_id
   WHERE ur.user_id = v_app_user_id;

  UPDATE auth.users
     SET raw_app_meta_data = COALESCE(raw_app_meta_data, '{}'::jsonb)
       || jsonb_build_object('app_user_id', v_app_user_id, 'roles', v_roles),
         updated_at = now()
   WHERE id = v_auth_id;

  UPDATE private.wasel_first_admin_bootstrap
     SET consumed_at = now(),
         consumed_by_auth_user_id = v_auth_id,
         token_hash = repeat('0', 64)
   WHERE singleton_id = 1;

  RETURN jsonb_build_object(
    'claimed', true,
    'app_user_id', v_app_user_id,
    'roles', v_roles
  );
END
$function$;
REVOKE ALL ON FUNCTION public.wasel_claim_first_super_admin(p_bootstrap_token text) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.wasel_claim_first_super_admin(p_bootstrap_token text) TO authenticated;

CREATE OR REPLACE FUNCTION public.wasel_complete_delivery(p_order_id uuid, p_cash_collected text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private', 'auth', 'extensions'
AS $function$
DECLARE
  v_actor_id uuid := private.current_app_user_id();
  v_order public.orders%ROWTYPE;
  v_delivery public.deliveries%ROWTYPE;
  v_wallet public.driver_wallets%ROWTYPE;
  v_commission_rate numeric(5,2);
  v_commission_configured boolean;
  v_commission numeric(14,2) := 0;
  v_wallet_before numeric(14,2);
  v_wallet_after numeric(14,2);
  v_cash_expected numeric(14,2);
  v_cash_input numeric(14,2);
  v_threshold numeric(14,2);
  v_low_balance_warning boolean := false;
BEGIN
  IF auth.uid() IS NULL OR v_actor_id IS NULL OR NOT private.has_role('DRIVER') THEN
    RAISE EXCEPTION 'DRIVER_REQUIRED' USING ERRCODE = '42501';
  END IF;
  IF p_order_id IS NULL OR p_cash_collected IS NULL
     OR p_cash_collected !~ '^[0-9]+([.][0-9]{1,2})?$' THEN
    RAISE EXCEPTION 'INVALID_CASH_AMOUNT' USING ERRCODE = '22023';
  END IF;
  v_cash_input := p_cash_collected::numeric(14,2);

  SELECT * INTO v_order
    FROM public.orders
   WHERE id = p_order_id
   FOR UPDATE;

  IF v_order.id IS NULL THEN
    RAISE EXCEPTION 'ORDER_NOT_FOUND' USING ERRCODE = 'P0002';
  END IF;
  IF v_order.driver_id IS DISTINCT FROM v_actor_id THEN
    RAISE EXCEPTION 'ORDER_NOT_ASSIGNED_TO_CURRENT_DRIVER' USING ERRCODE = '42501';
  END IF;
  IF v_order.is_delivery_completed OR v_order.delivered_at IS NOT NULL THEN
    RAISE EXCEPTION 'DELIVERY_ALREADY_COMPLETED' USING ERRCODE = '23505';
  END IF;
  IF v_order.status <> 'ON_THE_WAY' THEN
    RAISE EXCEPTION 'ORDER_NOT_READY_FOR_COMPLETION' USING ERRCODE = '22023';
  END IF;

  SELECT * INTO v_delivery
    FROM public.deliveries
   WHERE order_id = p_order_id
     AND driver_id = v_actor_id
     AND accepted_at IS NOT NULL
   FOR UPDATE;
  IF v_delivery.order_id IS NULL OR v_delivery.picked_up_at IS NULL THEN
    RAISE EXCEPTION 'ACTIVE_DELIVERY_RECORD_REQUIRED' USING ERRCODE = '55000';
  END IF;

  SELECT commission_rate_percent
    INTO v_commission_rate
    FROM public.commission_settings
   WHERE id = 1
   FOR SHARE;

  v_commission_configured := v_commission_rate IS NOT NULL;
  IF v_commission_configured THEN
    IF v_commission_rate < 0 OR v_commission_rate > 100 THEN
      RAISE EXCEPTION 'COMMISSION_RATE_CONFIGURATION_INVALID' USING ERRCODE = '55000';
    END IF;
    -- Commission is rounded to two decimal places and applies to delivery fee D only.
    v_commission := round(v_order.delivery_fee_d * v_commission_rate / 100, 2);
  END IF;

  v_cash_expected := CASE
    WHEN v_order.delivery_fee_paid_by = 'CUSTOMER'
      THEN v_order.food_amount_f + v_order.delivery_fee_d
    ELSE v_order.food_amount_f
  END;
  IF v_cash_input <> v_cash_expected THEN
    RAISE EXCEPTION 'CASH_AMOUNT_MISMATCH' USING ERRCODE = '22023',
      DETAIL = 'cash_collected does not match the amount due';
  END IF;

  SELECT * INTO v_wallet
    FROM public.driver_wallets
   WHERE driver_id = v_actor_id
   FOR UPDATE;
  IF v_wallet.driver_id IS NULL THEN
    RAISE EXCEPTION 'DRIVER_WALLET_MISSING' USING ERRCODE = '55000';
  END IF;

  v_wallet_before := v_wallet.prepaid_balance_p;
  v_wallet_after := CASE
    WHEN v_commission_configured THEN v_wallet_before - v_commission
    ELSE v_wallet_before
  END;

  SELECT low_balance_warning_threshold
    INTO v_threshold
    FROM public.platform_settings
   WHERE id = 1;
  v_low_balance_warning := v_threshold IS NOT NULL AND v_wallet_after <= v_threshold;

  UPDATE public.orders
     SET status = 'DELIVERED',
         cash_collected_from_customer = v_cash_expected,
         commission_amount_c = v_commission,
         commission_rate_snapshot = v_commission_rate,
         is_commission_deducted = v_commission_configured,
         is_delivery_completed = true,
         delivered_at = now(),
         updated_at = now()
   WHERE id = p_order_id;

  UPDATE public.driver_wallets
     SET prepaid_balance_p = CASE
           WHEN v_commission_configured THEN v_wallet_after
           ELSE prepaid_balance_p
         END,
         total_cash_collected = total_cash_collected + v_cash_expected,
         total_commissions_deducted = total_commissions_deducted
           + CASE WHEN v_commission_configured THEN v_commission ELSE 0 END,
         updated_at = now()
   WHERE driver_id = v_actor_id;

  IF v_commission_configured AND v_commission > 0 THEN
    INSERT INTO public.wallet_transactions
      (driver_id, order_id, tx_type, amount, balance_before, balance_after, reason)
    VALUES
      (v_actor_id, p_order_id, 'COMMISSION_DEBIT', -v_commission,
       v_wallet_before, v_wallet_after,
       'خصم عمولة التوصيل من المحفظة المسبقة؛ تحتسب على أجرة التوصيل D فقط.');

    INSERT INTO public.financial_ledger
      (order_id, driver_id, restaurant_id, entry_type, amount,
       balance_before, balance_after, actor_user_id, reason, status)
    VALUES
      (p_order_id, v_actor_id, v_order.restaurant_id, 'DELIVERY_COMMISSION_DEDUCTION',
       v_commission, v_wallet_before, v_wallet_after, v_actor_id,
       'خصم عمولة على أجرة التوصيل D فقط؛ لا عمولة على قيمة الطعام F.', 'POSTED');
  END IF;

  IF v_order.delivery_fee_paid_by = 'RESTAURANT' AND v_order.delivery_fee_d > 0 THEN
    INSERT INTO public.driver_receivables
      (order_id, driver_id, restaurant_id, amount_d, status)
    VALUES
      (p_order_id, v_actor_id, v_order.restaurant_id, v_order.delivery_fee_d, 'UNPAID');
  END IF;

  UPDATE public.deliveries
     SET delivered_at = now()
   WHERE order_id = p_order_id;

  UPDATE public.driver_profiles
     SET is_available_for_dispatch = is_online
   WHERE user_id = v_actor_id;

  INSERT INTO public.order_status_history
    (order_id, from_status, to_status, changed_by_user_id, note)
  VALUES
    (p_order_id, v_order.status, 'DELIVERED', v_actor_id,
     'تم تسليم الطلب وإغلاق الحسابات المالية.');

  RETURN jsonb_build_object(
    'orderId', p_order_id,
    'status', 'DELIVERED',
    'commissionStatus', CASE WHEN v_commission_configured
      THEN 'CALCULATED' ELSE 'PENDING_CONFIGURATION' END,
    'financialSummary', jsonb_build_object(
      'foodAmountF', v_order.food_amount_f,
      'deliveryFeeD', v_order.delivery_fee_d,
      'commissionConfigured', v_commission_configured,
      'commissionAmountC', v_commission,
      'walletBalanceBeforeP', v_wallet_before,
      'walletBalanceAfterP', v_wallet_after,
      'cashCollectedFromCustomer', v_cash_expected,
      'driverReceivableFromRestaurant',
        CASE WHEN v_order.delivery_fee_paid_by = 'RESTAURANT'
          THEN v_order.delivery_fee_d ELSE 0 END,
      'lowBalanceWarningConfigured', v_threshold IS NOT NULL,
      'lowBalanceWarning', v_low_balance_warning,
      'driverAutoBanned', false
    )
  );
END
$function$;
REVOKE ALL ON FUNCTION public.wasel_complete_delivery(p_order_id uuid, p_cash_collected text) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.wasel_complete_delivery(p_order_id uuid, p_cash_collected text) TO authenticated;

CREATE OR REPLACE FUNCTION public.wasel_create_order(p_restaurant_id uuid, p_zone_id uuid, p_address_text text, p_lat double precision, p_lng double precision, p_phone text, p_delivery_notes text, p_items jsonb, p_idempotency_key uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private', 'auth', 'extensions'
AS $function$
DECLARE
  v_customer_id uuid := private.current_app_user_id();
  v_fingerprint text;
  v_existing_hash text;
  v_existing_order_id uuid;
  v_existing_response jsonb;
  v_restaurant record;
  v_zone_id uuid;
  v_order_id uuid;
  v_order_number text;
  v_local_time text;
  v_item jsonb;
  v_snapshot jsonb;
  v_item_snapshots jsonb := '[]'::jsonb;
  v_product_id uuid;
  v_quantity integer;
  v_selected_ids uuid[];
  v_selected_count integer;
  v_extra numeric(14,2);
  v_options jsonb;
  v_product record;
  v_unit_price numeric(14,2);
  v_line_total numeric(14,2);
  v_food_total numeric(14,2) := 0;
  v_delivery_fee numeric(14,2);
  v_total_due numeric(14,2);
  v_item_count integer := 0;
  v_reserved boolean;
BEGIN
  IF auth.uid() IS NULL OR v_customer_id IS NULL
     OR NOT private.has_role('CUSTOMER') THEN
    RAISE EXCEPTION 'CUSTOMER_AUTH_REQUIRED' USING ERRCODE = '42501';
  END IF;

  IF p_idempotency_key IS NULL
     OR p_restaurant_id IS NULL OR p_zone_id IS NULL
     OR p_address_text IS NULL OR length(btrim(p_address_text)) < 3
     OR length(p_address_text) > 400
     OR p_phone IS NULL OR length(btrim(p_phone)) < 5
     OR length(p_phone) > 32
     OR p_lat IS NULL OR p_lng IS NULL
     OR p_lat NOT BETWEEN -90 AND 90
     OR p_lng NOT BETWEEN -180 AND 180
     OR p_lat::text IN ('NaN','Infinity','-Infinity')
     OR p_lng::text IN ('NaN','Infinity','-Infinity')
     OR (p_delivery_notes IS NOT NULL AND length(p_delivery_notes) > 500) THEN
    RAISE EXCEPTION 'INVALID_ORDER_DETAILS' USING ERRCODE = '22023';
  END IF;

  IF jsonb_typeof(p_items) IS DISTINCT FROM 'array' THEN
    RAISE EXCEPTION 'INVALID_ORDER_ITEMS' USING ERRCODE = '22023';
  END IF;
  IF jsonb_array_length(p_items) < 1 OR jsonb_array_length(p_items) > 50 THEN
    RAISE EXCEPTION 'INVALID_ORDER_ITEMS' USING ERRCODE = '22023';
  END IF;

  v_fingerprint := encode(extensions.digest(
    convert_to(jsonb_build_object(
      'restaurantId', p_restaurant_id,
      'zoneId', p_zone_id,
      'addressText', btrim(p_address_text),
      'lat', p_lat,
      'lng', p_lng,
      'phone', btrim(p_phone),
      'deliveryNotes', NULLIF(btrim(COALESCE(p_delivery_notes, '')), ''),
      'items', p_items
    )::text, 'UTF8'
  ), 'sha256'), 'hex');

  INSERT INTO public.order_idempotency_keys
    (customer_id, idempotency_key, request_hash)
  VALUES (v_customer_id, p_idempotency_key, v_fingerprint)
  ON CONFLICT (customer_id, idempotency_key) DO NOTHING
  RETURNING true INTO v_reserved;

  IF NOT COALESCE(v_reserved, false) THEN
    SELECT request_hash, order_id, response_json
      INTO v_existing_hash, v_existing_order_id, v_existing_response
      FROM public.order_idempotency_keys
     WHERE customer_id = v_customer_id
       AND idempotency_key = p_idempotency_key
     FOR UPDATE;

    IF v_existing_hash IS DISTINCT FROM v_fingerprint THEN
      RAISE EXCEPTION 'IDEMPOTENCY_KEY_REUSED' USING ERRCODE = '23505';
    END IF;
    IF v_existing_order_id IS NOT NULL AND v_existing_response IS NOT NULL THEN
      RETURN v_existing_response;
    END IF;
    RAISE EXCEPTION 'ORDER_REQUEST_STILL_PROCESSING' USING ERRCODE = '40001';
  END IF;

  SELECT r.id, r.status, r.is_temporarily_closed, r.working_hours_json,
         r.min_order_amount, r.delivery_fee, r.delivery_fee_paid_by, r.zone_id,
         r.deleted_at
    INTO v_restaurant
    FROM public.restaurants r
   WHERE r.id = p_restaurant_id
   FOR SHARE;

  IF v_restaurant.id IS NULL THEN
    RAISE EXCEPTION 'RESTAURANT_NOT_FOUND' USING ERRCODE = 'P0002';
  END IF;
  IF v_restaurant.status <> 'ACTIVE' OR v_restaurant.is_temporarily_closed
     OR v_restaurant.deleted_at IS NOT NULL THEN
    RAISE EXCEPTION 'RESTAURANT_UNAVAILABLE' USING ERRCODE = '22023';
  END IF;
  IF v_restaurant.zone_id <> p_zone_id THEN
    RAISE EXCEPTION 'RESTAURANT_ZONE_MISMATCH' USING ERRCODE = '22023';
  END IF;

  IF (v_restaurant.working_hours_json->>'open') ~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
     AND (v_restaurant.working_hours_json->>'close') ~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' THEN
    v_local_time := to_char(now() AT TIME ZONE 'Asia/Damascus', 'HH24:MI');
    IF v_restaurant.working_hours_json->>'open' = v_restaurant.working_hours_json->>'close'
       OR (
         v_restaurant.working_hours_json->>'open' < v_restaurant.working_hours_json->>'close'
         AND NOT (
           v_local_time >= v_restaurant.working_hours_json->>'open'
           AND v_local_time < v_restaurant.working_hours_json->>'close'
         )
       )
       OR (
         v_restaurant.working_hours_json->>'open' > v_restaurant.working_hours_json->>'close'
         AND NOT (
           v_local_time >= v_restaurant.working_hours_json->>'open'
           OR v_local_time < v_restaurant.working_hours_json->>'close'
         )
       ) THEN
      RAISE EXCEPTION 'RESTAURANT_CLOSED_BY_HOURS' USING ERRCODE = '22023';
    END IF;
  END IF;

  SELECT z.id INTO v_zone_id
    FROM public.service_zones z
   WHERE z.id = p_zone_id
     AND z.is_active = true
     AND z.coverage_polygon IS NOT NULL
     AND ST_Covers(
       z.coverage_polygon::geometry,
       ST_SetSRID(ST_MakePoint(p_lng, p_lat), 4326)
     )
   FOR SHARE;

  IF v_zone_id IS NULL THEN
    RAISE EXCEPTION 'DELIVERY_ADDRESS_OUTSIDE_SERVICE_ZONE' USING ERRCODE = '22023';
  END IF;

  FOR v_item IN SELECT x.value FROM jsonb_array_elements(p_items) AS x(value) LOOP
    v_item_count := v_item_count + 1;
    IF jsonb_typeof(v_item) <> 'object'
       OR EXISTS (
         SELECT 1 FROM jsonb_object_keys(v_item) AS k(key)
          WHERE k.key NOT IN ('productId','quantity','selectedOptionIds','itemNotes')
       )
       OR COALESCE(v_item->>'productId','') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
       OR COALESCE(v_item->>'quantity','') !~ '^[1-9][0-9]{0,2}$' THEN
      RAISE EXCEPTION 'INVALID_ORDER_ITEM' USING ERRCODE = '22023';
    END IF;

    v_product_id := (v_item->>'productId')::uuid;
    v_quantity := (v_item->>'quantity')::integer;
    IF v_quantity > 100 THEN
      RAISE EXCEPTION 'INVALID_ITEM_QUANTITY' USING ERRCODE = '22023';
    END IF;

    IF v_item ? 'itemNotes' AND v_item->'itemNotes' <> 'null'::jsonb
       AND (jsonb_typeof(v_item->'itemNotes') <> 'string'
            OR length(v_item->>'itemNotes') > 300) THEN
      RAISE EXCEPTION 'INVALID_ITEM_NOTES' USING ERRCODE = '22023';
    END IF;

    IF v_item ? 'selectedOptionIds'
       AND jsonb_typeof(v_item->'selectedOptionIds') <> 'array' THEN
      RAISE EXCEPTION 'INVALID_PRODUCT_OPTIONS' USING ERRCODE = '22023';
    END IF;
    IF jsonb_array_length(COALESCE(v_item->'selectedOptionIds','[]'::jsonb)) > 20 THEN
      RAISE EXCEPTION 'TOO_MANY_PRODUCT_OPTIONS' USING ERRCODE = '22023';
    END IF;

    IF EXISTS (
      SELECT 1
        FROM jsonb_array_elements_text(COALESCE(v_item->'selectedOptionIds','[]'::jsonb)) AS opt(value)
       WHERE opt.value !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
    ) THEN
      RAISE EXCEPTION 'INVALID_PRODUCT_OPTION_ID' USING ERRCODE = '22023';
    END IF;

    SELECT COALESCE(array_agg(DISTINCT value::uuid), ARRAY[]::uuid[])
      INTO v_selected_ids
      FROM jsonb_array_elements_text(COALESCE(v_item->'selectedOptionIds','[]'::jsonb)) AS opt(value);
    v_selected_count := cardinality(v_selected_ids);

    SELECT p.id, p.name_ar, p.price, p.is_available, p.is_deleted
      INTO v_product
      FROM public.products p
     WHERE p.id = v_product_id
       AND p.restaurant_id = p_restaurant_id
     FOR SHARE;

    IF v_product.id IS NULL OR v_product.is_deleted OR NOT v_product.is_available THEN
      RAISE EXCEPTION 'PRODUCT_UNAVAILABLE' USING ERRCODE = '22023';
    END IF;

    SELECT COALESCE(sum(o.extra_price), 0)::numeric(14,2),
           COALESCE(jsonb_agg(jsonb_build_object(
             'id', o.id,
             'name', o.option_name_ar,
             'extraPrice', o.extra_price::text
           ) ORDER BY o.id), '[]'::jsonb)
      INTO v_extra, v_options
      FROM public.product_options o
     WHERE o.product_id = v_product_id
       AND o.id = ANY(v_selected_ids);

    IF (SELECT count(*) FROM public.product_options o
         WHERE o.product_id = v_product_id AND o.id = ANY(v_selected_ids))
       <> v_selected_count THEN
      RAISE EXCEPTION 'PRODUCT_OPTION_MISMATCH' USING ERRCODE = '22023';
    END IF;

    v_unit_price := v_product.price + v_extra;
    v_line_total := v_unit_price * v_quantity;
    v_food_total := v_food_total + v_line_total;

    v_item_snapshots := v_item_snapshots || jsonb_build_array(jsonb_build_object(
      'productId', v_product_id,
      'name', v_product.name_ar,
      'unitPrice', v_unit_price::text,
      'options', v_options,
      'quantity', v_quantity,
      'notes', NULLIF(btrim(COALESCE(v_item->>'itemNotes','')), ''),
      'lineTotal', v_line_total::text
    ));
  END LOOP;

  IF v_food_total < v_restaurant.min_order_amount THEN
    RAISE EXCEPTION 'MINIMUM_ORDER_NOT_MET' USING ERRCODE = '22023';
  END IF;

  v_delivery_fee := v_restaurant.delivery_fee;
  v_total_due := CASE
    WHEN v_restaurant.delivery_fee_paid_by = 'CUSTOMER'
      THEN v_food_total + v_delivery_fee
    ELSE v_food_total
  END;

  v_order_number := 'WSL-' || to_char(clock_timestamp(), 'YYMMDDHH24MISSMS')
                    || '-' || upper(substr(encode(extensions.gen_random_bytes(4), 'hex'), 1, 6));

  INSERT INTO public.orders (
    order_number, customer_id, restaurant_id, zone_id,
    delivery_address_text, delivery_location, customer_phone, delivery_notes,
    status, food_amount_f, delivery_fee_d, delivery_fee_paid_by, total_customer_due
  ) VALUES (
    v_order_number, v_customer_id, p_restaurant_id, p_zone_id,
    btrim(p_address_text), ST_SetSRID(ST_MakePoint(p_lng, p_lat), 4326)::geography,
    btrim(p_phone), NULLIF(btrim(COALESCE(p_delivery_notes,'')), ''),
    'PENDING', v_food_total, v_delivery_fee, v_restaurant.delivery_fee_paid_by, v_total_due
  ) RETURNING id INTO v_order_id;

  FOR v_snapshot IN SELECT x.value FROM jsonb_array_elements(v_item_snapshots) AS x(value) LOOP
    INSERT INTO public.order_items (
      order_id, product_id, product_name_snapshot, unit_price_snapshot,
      selected_options_snapshot, quantity, item_notes, line_total
    ) VALUES (
      v_order_id,
      (v_snapshot->>'productId')::uuid,
      v_snapshot->>'name',
      (v_snapshot->>'unitPrice')::numeric,
      COALESCE(v_snapshot->'options','[]'::jsonb),
      (v_snapshot->>'quantity')::integer,
      NULLIF(v_snapshot->>'notes',''),
      (v_snapshot->>'lineTotal')::numeric
    );
  END LOOP;

  INSERT INTO public.order_status_history
    (order_id, from_status, to_status, changed_by_user_id, note)
  VALUES (v_order_id, NULL, 'PENDING', v_customer_id, 'تم إنشاء الطلب من الزبون');

  v_existing_response := jsonb_build_object(
    'id', v_order_id,
    'orderNumber', v_order_number,
    'status', 'PENDING',
    'foodAmountF', v_food_total,
    'deliveryFeeD', v_delivery_fee,
    'totalCustomerDue', v_total_due
  );

  UPDATE public.order_idempotency_keys
     SET order_id = v_order_id,
         response_json = v_existing_response
   WHERE customer_id = v_customer_id
     AND idempotency_key = p_idempotency_key;

  RETURN v_existing_response;
END
$function$;
REVOKE ALL ON FUNCTION public.wasel_create_order(p_restaurant_id uuid, p_zone_id uuid, p_address_text text, p_lat double precision, p_lng double precision, p_phone text, p_delivery_notes text, p_items jsonb, p_idempotency_key uuid) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.wasel_create_order(p_restaurant_id uuid, p_zone_id uuid, p_address_text text, p_lat double precision, p_lng double precision, p_phone text, p_delivery_notes text, p_items jsonb, p_idempotency_key uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.wasel_decline_driver_offer(p_order_id uuid, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private', 'auth', 'extensions'
AS $function$
DECLARE
  v_actor_id uuid := private.current_app_user_id();
  v_order public.orders%ROWTYPE;
  v_delivery public.deliveries%ROWTYPE;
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
  IF v_order.driver_id IS DISTINCT FROM v_actor_id
     OR v_order.status <> 'DRIVER_ASSIGNED' THEN
    RAISE EXCEPTION 'OFFER_NOT_ASSIGNED_TO_CURRENT_DRIVER' USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_delivery
    FROM public.deliveries
   WHERE order_id = p_order_id
     AND driver_id = v_actor_id
     AND accepted_at IS NULL
   FOR UPDATE;

  IF v_delivery.order_id IS NULL THEN
    RAISE EXCEPTION 'OFFER_NOT_AVAILABLE_FOR_DECLINE' USING ERRCODE = '22023';
  END IF;

  UPDATE public.orders
     SET driver_id = NULL, status = 'READY', updated_at = now()
   WHERE id = p_order_id;
  DELETE FROM public.deliveries WHERE order_id = p_order_id;
  UPDATE public.driver_profiles
     SET is_available_for_dispatch = is_online
   WHERE user_id = v_actor_id;

  INSERT INTO public.order_status_history
    (order_id, from_status, to_status, changed_by_user_id, note)
  VALUES
    (p_order_id, 'DRIVER_ASSIGNED', 'READY', v_actor_id,
     'رفض السائق عرض التوصيل: ' || btrim(p_reason));

  RETURN jsonb_build_object('id', p_order_id, 'status', 'READY', 'offerDeclined', true);
END
$function$;
REVOKE ALL ON FUNCTION public.wasel_decline_driver_offer(p_order_id uuid, p_reason text) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.wasel_decline_driver_offer(p_order_id uuid, p_reason text) TO authenticated;

CREATE OR REPLACE FUNCTION public.wasel_issue_profile_claim_invite(p_actor_auth_user_id uuid, p_app_user_id uuid, p_token_hash text, p_expires_at timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private', 'auth', 'extensions'
AS $function$
DECLARE
  v_actor_app_user_id uuid;
  v_email text;
  v_invite_id uuid;
  v_allowed_role boolean;
BEGIN
  IF p_actor_auth_user_id IS NULL OR p_app_user_id IS NULL
     OR p_token_hash IS NULL OR p_token_hash !~ '^[0-9a-f]{64}$'
     OR p_expires_at IS NULL OR p_expires_at <= now()
     OR p_expires_at > now() + interval '24 hours' THEN
    RAISE EXCEPTION 'INVALID_INVITE_REQUEST' USING ERRCODE = '22023';
  END IF;

  SELECT m.app_user_id
    INTO v_actor_app_user_id
    FROM private.auth_identity_map m
   WHERE m.auth_user_id = p_actor_auth_user_id;

  IF v_actor_app_user_id IS NULL OR NOT EXISTS (
    SELECT 1
      FROM public.user_roles ur
      JOIN public.roles r ON r.id = ur.role_id
     WHERE ur.user_id = v_actor_app_user_id
       AND r.code IN ('ADMIN', 'SUPER_ADMIN')
  ) THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED' USING ERRCODE = '42501';
  END IF;

  SELECT lower(u.email)
    INTO v_email
    FROM public.users u
   WHERE u.id = p_app_user_id
     AND u.is_active = true;

  IF v_email IS NULL THEN
    RAISE EXCEPTION 'TARGET_PROFILE_NOT_FOUND' USING ERRCODE = 'P0002';
  END IF;

  IF EXISTS (
    SELECT 1
      FROM private.auth_identity_map m
     WHERE m.app_user_id = p_app_user_id
  ) THEN
    RAISE EXCEPTION 'TARGET_PROFILE_ALREADY_LINKED' USING ERRCODE = '23505';
  END IF;

  SELECT EXISTS (
    SELECT 1
      FROM public.user_roles ur
      JOIN public.roles r ON r.id = ur.role_id
     WHERE ur.user_id = p_app_user_id
       AND r.code IN ('CUSTOMER', 'DRIVER', 'RESTAURANT_OWNER', 'RESTAURANT_STAFF')
  ) INTO v_allowed_role;

  IF NOT v_allowed_role OR EXISTS (
    SELECT 1
      FROM public.user_roles ur
      JOIN public.roles r ON r.id = ur.role_id
     WHERE ur.user_id = p_app_user_id
       AND r.code IN ('ADMIN', 'SUPER_ADMIN')
  ) THEN
    RAISE EXCEPTION 'TARGET_PROFILE_ROLE_NOT_INVITABLE' USING ERRCODE = '42501';
  END IF;

  INSERT INTO private.auth_claim_invites
    (app_user_id, email, token_hash, expires_at, claimed_at)
  VALUES
    (p_app_user_id, v_email, p_token_hash, p_expires_at, NULL)
  ON CONFLICT (app_user_id) DO UPDATE
    SET email = EXCLUDED.email,
        token_hash = EXCLUDED.token_hash,
        expires_at = EXCLUDED.expires_at,
        claimed_at = NULL
    WHERE private.auth_claim_invites.claimed_at IS NULL
  RETURNING id INTO v_invite_id;

  IF v_invite_id IS NULL THEN
    RAISE EXCEPTION 'PROFILE_ALREADY_CLAIMED' USING ERRCODE = '23505';
  END IF;

  RETURN jsonb_build_object(
    'invite_id', v_invite_id,
    'app_user_id', p_app_user_id,
    'email', v_email,
    'expires_at', p_expires_at
  );
END
$function$;
REVOKE ALL ON FUNCTION public.wasel_issue_profile_claim_invite(p_actor_auth_user_id uuid, p_app_user_id uuid, p_token_hash text, p_expires_at timestamp with time zone) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.wasel_issue_profile_claim_invite(p_actor_auth_user_id uuid, p_app_user_id uuid, p_token_hash text, p_expires_at timestamp with time zone) TO service_role;

CREATE OR REPLACE FUNCTION public.wasel_post_ledger_reversal(p_original_ledger_id uuid, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private', 'auth', 'extensions'
AS $function$
DECLARE
  v_actor_id uuid := private.current_app_user_id();
  v_original public.financial_ledger%ROWTYPE;
  v_existing_reversal uuid;
  v_reversal_id uuid;
  v_amount numeric(14,2);
  v_request_ref text := gen_random_uuid()::text;
BEGIN
  IF auth.uid() IS NULL OR v_actor_id IS NULL
     OR NOT (private.has_role('ADMIN') OR private.has_role('SUPER_ADMIN')) THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED' USING ERRCODE = '42501';
  END IF;
  IF p_original_ledger_id IS NULL OR p_reason IS NULL
     OR length(btrim(p_reason)) < 4 OR length(p_reason) > 500 THEN
    RAISE EXCEPTION 'INVALID_LEDGER_REVERSAL' USING ERRCODE = '22023';
  END IF;

  SELECT * INTO v_original
    FROM public.financial_ledger
   WHERE id = p_original_ledger_id
   FOR UPDATE;
  IF v_original.id IS NULL THEN
    RAISE EXCEPTION 'LEDGER_ENTRY_NOT_FOUND' USING ERRCODE = 'P0002';
  END IF;
  IF v_original.status = 'REVERSAL' OR v_original.reversal_of_ledger_id IS NOT NULL THEN
    RAISE EXCEPTION 'CANNOT_REVERSE_A_REVERSAL' USING ERRCODE = '22023';
  END IF;

  SELECT id INTO v_existing_reversal
    FROM public.financial_ledger
   WHERE reversal_of_ledger_id = p_original_ledger_id
   LIMIT 1;
  IF v_existing_reversal IS NOT NULL THEN
    RAISE EXCEPTION 'LEDGER_ENTRY_ALREADY_REVERSED' USING ERRCODE = '23505';
  END IF;

  v_amount := -v_original.amount;
  INSERT INTO public.financial_ledger
    (order_id, driver_id, restaurant_id, entry_type, amount,
     actor_user_id, reason, status, reversal_of_ledger_id)
  VALUES
    (v_original.order_id, v_original.driver_id, v_original.restaurant_id,
     'REVERSAL_' || v_original.entry_type, v_amount,
     v_actor_id, btrim(p_reason), 'REVERSAL', v_original.id)
  RETURNING id INTO v_reversal_id;

  INSERT INTO public.audit_logs
    (actor_user_id, action_type, entity_type, entity_id, previous_value,
     new_value, reason, request_reference)
  VALUES
    (v_actor_id, 'LEDGER_REVERSAL_POSTED', 'financial_ledger',
     v_reversal_id::text, v_original.id::text, v_amount::text,
     btrim(p_reason), v_request_ref);

  RETURN jsonb_build_object(
    'reversalId', v_reversal_id,
    'reversedLedgerId', v_original.id,
    'amount', v_amount
  );
END
$function$;
REVOKE ALL ON FUNCTION public.wasel_post_ledger_reversal(p_original_ledger_id uuid, p_reason text) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.wasel_post_ledger_reversal(p_original_ledger_id uuid, p_reason text) TO authenticated;

CREATE OR REPLACE FUNCTION public.wasel_record_driver_location(p_lat double precision, p_lng double precision)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private', 'auth', 'extensions'
AS $function$
DECLARE
  v_actor_id uuid := private.current_app_user_id();
  v_is_online boolean;
  v_has_active_order boolean;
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

  SELECT EXISTS (
    SELECT 1 FROM public.orders
     WHERE driver_id = v_actor_id
       AND status IN ('DRIVER_ASSIGNED','DRIVER_ACCEPTED','PICKED_UP','ON_THE_WAY')
  ) INTO v_has_active_order;

  IF NOT v_has_active_order THEN
    RETURN jsonb_build_object('accepted', false, 'tracking', false);
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.driver_locations
     WHERE driver_id = v_actor_id
       AND recorded_at > now() - interval '5 seconds'
  ) THEN
    RETURN jsonb_build_object('accepted', false, 'throttled', true);
  END IF;

  INSERT INTO public.driver_locations (driver_id, location, recorded_at)
  VALUES (
    v_actor_id,
    ST_SetSRID(ST_MakePoint(p_lng, p_lat), 4326)::geography,
    now()
  )
  RETURNING id, recorded_at INTO v_location_id, v_recorded_at;

  RETURN jsonb_build_object(
    'accepted', true,
    'recordedAt', v_recorded_at,
    'locationId', v_location_id
  );
END
$function$;
REVOKE ALL ON FUNCTION public.wasel_record_driver_location(p_lat double precision, p_lng double precision) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.wasel_record_driver_location(p_lat double precision, p_lng double precision) TO authenticated;

CREATE OR REPLACE FUNCTION public.wasel_record_restaurant_settlement(p_restaurant_id uuid, p_driver_id uuid, p_receivable_ids uuid[], p_reference_number text, p_notes text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private', 'auth', 'extensions'
AS $function$
DECLARE
  v_actor_id uuid := private.current_app_user_id();
  v_receivable record;
  v_count integer := 0;
  v_unique_count integer;
  v_total numeric(14,2) := 0;
  v_settlement_id uuid;
  v_request_ref text := gen_random_uuid()::text;
BEGIN
  IF auth.uid() IS NULL OR v_actor_id IS NULL
     OR NOT (private.has_role('ADMIN') OR private.has_role('SUPER_ADMIN')) THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED' USING ERRCODE = '42501';
  END IF;
  IF p_restaurant_id IS NULL OR p_driver_id IS NULL
     OR p_receivable_ids IS NULL OR cardinality(p_receivable_ids) < 1
     OR cardinality(p_receivable_ids) > 100
     OR p_reference_number IS NULL OR length(btrim(p_reference_number)) < 2
     OR length(p_reference_number) > 100
     OR p_notes IS NULL OR length(btrim(p_notes)) < 2 OR length(p_notes) > 500 THEN
    RAISE EXCEPTION 'INVALID_SETTLEMENT_INPUT' USING ERRCODE = '22023';
  END IF;

  SELECT count(DISTINCT x)::integer INTO v_unique_count
    FROM unnest(p_receivable_ids) AS t(x);
  IF v_unique_count <> cardinality(p_receivable_ids) OR EXISTS (
    SELECT 1 FROM unnest(p_receivable_ids) AS t(x) WHERE x IS NULL
  ) THEN
    RAISE EXCEPTION 'DUPLICATE_OR_NULL_RECEIVABLE_ID' USING ERRCODE = '22023';
  END IF;

  FOR v_receivable IN
    SELECT id, amount_d, status, restaurant_id, driver_id
      FROM public.driver_receivables
     WHERE id = ANY(p_receivable_ids)
     ORDER BY id
     FOR UPDATE
  LOOP
    v_count := v_count + 1;
    IF v_receivable.status <> 'UNPAID' THEN
      RAISE EXCEPTION 'RECEIVABLE_ALREADY_SETTLED' USING ERRCODE = '23505';
    END IF;
    IF v_receivable.restaurant_id <> p_restaurant_id
       OR v_receivable.driver_id <> p_driver_id THEN
      RAISE EXCEPTION 'RECEIVABLE_PARTY_MISMATCH' USING ERRCODE = '22023';
    END IF;
    v_total := v_total + v_receivable.amount_d;
  END LOOP;

  IF v_count <> cardinality(p_receivable_ids) OR v_total <= 0 THEN
    RAISE EXCEPTION 'RECEIVABLE_NOT_FOUND_OR_EMPTY' USING ERRCODE = 'P0002';
  END IF;

  INSERT INTO public.restaurant_settlements
    (restaurant_id, driver_id, amount_paid, reference_number, notes, recorded_by_user_id)
  VALUES
    (p_restaurant_id, p_driver_id, v_total, btrim(p_reference_number),
     btrim(p_notes), v_actor_id)
  RETURNING id INTO v_settlement_id;

  UPDATE public.driver_receivables
     SET status = 'PAID',
         settlement_id = v_settlement_id,
         settled_at = now()
   WHERE id = ANY(p_receivable_ids);

  INSERT INTO public.financial_ledger
    (driver_id, restaurant_id, entry_type, amount, actor_user_id, reason, status)
  VALUES
    (p_driver_id, p_restaurant_id, 'RESTAURANT_SETTLEMENT', v_total, v_actor_id,
     'تسوية موثقة (' || btrim(p_reference_number) || '): ' || btrim(p_notes),
     'POSTED');

  INSERT INTO public.audit_logs
    (actor_user_id, action_type, entity_type, entity_id, previous_value,
     new_value, reason, request_reference)
  VALUES
    (v_actor_id, 'RESTAURANT_SETTLEMENT_RECORDED', 'restaurant_settlements',
     v_settlement_id::text, 'UNPAID', 'PAID', btrim(p_notes), v_request_ref);

  RETURN jsonb_build_object(
    'settlementId', v_settlement_id,
    'amountPaid', v_total,
    'settledCount', v_count
  );
END
$function$;
REVOKE ALL ON FUNCTION public.wasel_record_restaurant_settlement(p_restaurant_id uuid, p_driver_id uuid, p_receivable_ids uuid[], p_reference_number text, p_notes text) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.wasel_record_restaurant_settlement(p_restaurant_id uuid, p_driver_id uuid, p_receivable_ids uuid[], p_reference_number text, p_notes text) TO authenticated;

CREATE OR REPLACE FUNCTION public.wasel_request_driver_topup(p_amount numeric, p_method text, p_proof_reference text, p_proof_file_url text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private', 'auth', 'extensions'
AS $function$
DECLARE
  v_actor_id uuid := private.current_app_user_id();
  v_topup_id uuid;
  v_created_at timestamptz;
BEGIN
  IF auth.uid() IS NULL OR v_actor_id IS NULL OR NOT private.has_role('DRIVER') THEN
    RAISE EXCEPTION 'DRIVER_REQUIRED' USING ERRCODE = '42501';
  END IF;
  IF p_amount IS NULL OR p_amount <= 0 OR p_amount > 1000000000
     OR p_method NOT IN ('CASH_AT_OFFICE','BANK_OR_TRANSFER')
     OR p_proof_reference IS NULL OR length(btrim(p_proof_reference)) < 2
     OR length(p_proof_reference) > 160
     OR (p_proof_file_url IS NOT NULL AND length(p_proof_file_url) > 1024) THEN
    RAISE EXCEPTION 'INVALID_TOPUP_REQUEST' USING ERRCODE = '22023';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.driver_profiles dp
    JOIN public.users u ON u.id = dp.user_id
    WHERE dp.user_id = v_actor_id AND u.is_active AND u.is_verified
  ) THEN
    RAISE EXCEPTION 'DRIVER_NOT_VERIFIED_OR_ACTIVE' USING ERRCODE = '42501';
  END IF;

  INSERT INTO public.topup_requests (driver_id, amount, method, status)
  VALUES (v_actor_id, round(p_amount,2), p_method, 'PENDING')
  RETURNING id, created_at INTO v_topup_id, v_created_at;

  INSERT INTO public.topup_proofs (topup_request_id, proof_reference, proof_file_url)
  VALUES (v_topup_id, btrim(p_proof_reference), NULLIF(btrim(COALESCE(p_proof_file_url,'')), ''));

  RETURN jsonb_build_object(
    'id', v_topup_id,
    'driver_id', v_actor_id,
    'amount', round(p_amount,2),
    'method', p_method,
    'status', 'PENDING',
    'created_at', v_created_at
  );
END
$function$;
REVOKE ALL ON FUNCTION public.wasel_request_driver_topup(p_amount numeric, p_method text, p_proof_reference text, p_proof_file_url text) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.wasel_request_driver_topup(p_amount numeric, p_method text, p_proof_reference text, p_proof_file_url text) TO authenticated;

CREATE OR REPLACE FUNCTION public.wasel_review_topup_request(p_topup_request_id uuid, p_approve boolean, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private', 'auth', 'extensions'
AS $function$
DECLARE
  v_actor_id uuid := private.current_app_user_id();
  v_topup public.topup_requests%ROWTYPE;
  v_wallet public.driver_wallets%ROWTYPE;
  v_before numeric(14,2);
  v_after numeric(14,2);
  v_next_status text;
  v_request_ref text := gen_random_uuid()::text;
BEGIN
  IF auth.uid() IS NULL OR v_actor_id IS NULL
     OR NOT (private.has_role('ADMIN') OR private.has_role('SUPER_ADMIN')) THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED' USING ERRCODE = '42501';
  END IF;
  IF p_topup_request_id IS NULL OR p_approve IS NULL
     OR p_reason IS NULL OR length(btrim(p_reason)) < 3 OR length(p_reason) > 500 THEN
    RAISE EXCEPTION 'INVALID_TOPUP_REVIEW' USING ERRCODE = '22023';
  END IF;

  SELECT * INTO v_topup
    FROM public.topup_requests
   WHERE id = p_topup_request_id
   FOR UPDATE;
  IF v_topup.id IS NULL THEN
    RAISE EXCEPTION 'TOPUP_REQUEST_NOT_FOUND' USING ERRCODE = 'P0002';
  END IF;
  IF v_topup.status <> 'PENDING' THEN
    RAISE EXCEPTION 'TOPUP_ALREADY_REVIEWED' USING ERRCODE = '23505';
  END IF;

  v_next_status := CASE WHEN p_approve THEN 'APPROVED' ELSE 'REJECTED' END;

  IF p_approve THEN
    INSERT INTO public.driver_wallets (driver_id)
    VALUES (v_topup.driver_id)
    ON CONFLICT (driver_id) DO NOTHING;

    SELECT * INTO v_wallet
      FROM public.driver_wallets
     WHERE driver_id = v_topup.driver_id
     FOR UPDATE;
    IF v_wallet.driver_id IS NULL THEN
      RAISE EXCEPTION 'DRIVER_WALLET_MISSING' USING ERRCODE = '55000';
    END IF;

    v_before := v_wallet.prepaid_balance_p;
    v_after := v_before + v_topup.amount;

    UPDATE public.driver_wallets
       SET prepaid_balance_p = v_after, updated_at = now()
     WHERE driver_id = v_topup.driver_id;

    INSERT INTO public.wallet_transactions
      (driver_id, order_id, tx_type, amount, balance_before, balance_after, reason)
    VALUES
      (v_topup.driver_id, NULL, 'TOPUP_CREDIT', v_topup.amount,
       v_before, v_after, btrim(p_reason));

    INSERT INTO public.financial_ledger
      (driver_id, entry_type, amount, balance_before, balance_after,
       actor_user_id, reason, status)
    VALUES
      (v_topup.driver_id, 'TOPUP_APPROVED', v_topup.amount,
       v_before, v_after, v_actor_id, btrim(p_reason), 'POSTED');
  END IF;

  UPDATE public.topup_requests
     SET status = v_next_status,
         reviewed_by_user_id = v_actor_id,
         review_reason = btrim(p_reason),
         reviewed_at = now()
   WHERE id = p_topup_request_id;

  INSERT INTO public.audit_logs
    (actor_user_id, action_type, entity_type, entity_id, previous_value,
     new_value, reason, request_reference)
  VALUES
    (v_actor_id,
     CASE WHEN p_approve THEN 'TOPUP_APPROVED' ELSE 'TOPUP_REJECTED' END,
     'topup_requests', p_topup_request_id::text, 'PENDING', v_next_status,
     btrim(p_reason), v_request_ref);

  RETURN jsonb_build_object(
    'id', p_topup_request_id,
    'status', v_next_status,
    'balanceAfter', CASE WHEN p_approve THEN v_after ELSE NULL END
  );
END
$function$;
REVOKE ALL ON FUNCTION public.wasel_review_topup_request(p_topup_request_id uuid, p_approve boolean, p_reason text) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.wasel_review_topup_request(p_topup_request_id uuid, p_approve boolean, p_reason text) TO authenticated;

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

  IF p_is_online AND (
    v_driver.is_active IS DISTINCT FROM true
    OR v_driver.is_verified IS DISTINCT FROM true
    OR v_driver.zone_id IS NULL
    OR v_driver.zone_is_active IS DISTINCT FROM true
  ) THEN
    RAISE EXCEPTION 'DRIVER_ONLINE_REQUIREMENTS_NOT_MET' USING ERRCODE = '42501';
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
REVOKE ALL ON FUNCTION public.wasel_set_driver_online(p_is_online boolean) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.wasel_set_driver_online(p_is_online boolean) TO authenticated;

CREATE OR REPLACE FUNCTION public.wasel_transition_order_status(p_order_id uuid, p_target_status text, p_reason text DEFAULT NULL::text, p_prep_minutes integer DEFAULT NULL::integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private', 'auth', 'extensions'
AS $function$
DECLARE
  v_actor_id uuid := private.current_app_user_id();
  v_is_admin boolean := private.has_role('ADMIN') OR private.has_role('SUPER_ADMIN');
  v_is_customer boolean := private.has_role('CUSTOMER');
  v_is_owner boolean := private.has_role('RESTAURANT_OWNER');
  v_is_staff boolean := private.has_role('RESTAURANT_STAFF');
  v_is_driver boolean := private.has_role('DRIVER');
  v_order public.orders%ROWTYPE;
  v_delivery public.deliveries%ROWTYPE;
  v_allowed boolean := false;
  v_staff_allowed boolean := true;
BEGIN
  IF auth.uid() IS NULL OR v_actor_id IS NULL THEN
    RAISE EXCEPTION 'AUTH_REQUIRED' USING ERRCODE = '28000';
  END IF;
  IF p_order_id IS NULL OR p_target_status IS NULL
     OR p_target_status NOT IN (
       'ACCEPTED','REJECTED','PREPARING','READY','DRIVER_ACCEPTED',
       'PICKED_UP','ON_THE_WAY','CANCELLED'
     )
     OR (p_reason IS NOT NULL AND length(p_reason) > 500)
     OR (p_prep_minutes IS NOT NULL AND p_prep_minutes < 1) THEN
    RAISE EXCEPTION 'INVALID_ORDER_TRANSITION_INPUT' USING ERRCODE = '22023';
  END IF;

  SELECT * INTO v_order
    FROM public.orders
   WHERE id = p_order_id
   FOR UPDATE;

  IF v_order.id IS NULL THEN
    RAISE EXCEPTION 'ORDER_NOT_FOUND' USING ERRCODE = 'P0002';
  END IF;

  IF v_is_admin THEN
    IF v_order.status IN ('PENDING','ACCEPTED','PREPARING','READY','DRIVER_ASSIGNED','DRIVER_ACCEPTED') THEN
      v_allowed := p_target_status = 'CANCELLED'
        OR (v_order.status = 'PENDING' AND p_target_status IN ('ACCEPTED','REJECTED'))
        OR (v_order.status = 'ACCEPTED' AND p_target_status = 'PREPARING')
        OR (v_order.status = 'PREPARING' AND p_target_status = 'READY');
    END IF;
    IF p_target_status = 'CANCELLED' AND length(btrim(COALESCE(p_reason,''))) < 3 THEN
      RAISE EXCEPTION 'ADMIN_CANCEL_REASON_REQUIRED' USING ERRCODE = '22023';
    END IF;

  ELSIF v_is_customer THEN
    IF v_order.customer_id <> v_actor_id THEN
      RAISE EXCEPTION 'ORDER_ACCESS_DENIED' USING ERRCODE = '42501';
    END IF;
    v_allowed := v_order.status IN ('PENDING','ACCEPTED')
      AND p_target_status = 'CANCELLED';

  ELSIF v_is_owner OR v_is_staff THEN
    IF NOT private.is_restaurant_member(v_order.restaurant_id) THEN
      RAISE EXCEPTION 'RESTAURANT_ACCESS_DENIED' USING ERRCODE = '42501';
    END IF;
    IF v_is_staff AND NOT v_is_owner THEN
      SELECT COALESCE(s.permissions_json @> '["ORDER_MANAGE"]'::jsonb, false)
        INTO v_staff_allowed
        FROM public.restaurant_staff s
       WHERE s.restaurant_id = v_order.restaurant_id
         AND s.user_id = v_actor_id
         AND s.is_active = true
       LIMIT 1;
      IF NOT COALESCE(v_staff_allowed, false) THEN
        RAISE EXCEPTION 'STAFF_PERMISSION_REQUIRED' USING ERRCODE = '42501';
      END IF;
    END IF;

    v_allowed := (v_order.status = 'PENDING' AND p_target_status IN ('ACCEPTED','REJECTED'))
      OR (v_order.status = 'ACCEPTED' AND p_target_status = 'PREPARING')
      OR (v_order.status = 'PREPARING' AND p_target_status = 'READY');

    IF p_target_status = 'REJECTED'
       AND length(btrim(COALESCE(p_reason,''))) < 3 THEN
      RAISE EXCEPTION 'REJECTION_REASON_REQUIRED' USING ERRCODE = '22023';
    END IF;

  ELSIF v_is_driver THEN
    IF v_order.driver_id IS DISTINCT FROM v_actor_id THEN
      RAISE EXCEPTION 'ORDER_NOT_ASSIGNED_TO_DRIVER' USING ERRCODE = '42501';
    END IF;
    v_allowed := (v_order.status = 'DRIVER_ASSIGNED' AND p_target_status = 'DRIVER_ACCEPTED')
      OR (v_order.status = 'DRIVER_ACCEPTED' AND p_target_status = 'PICKED_UP')
      OR (v_order.status = 'PICKED_UP' AND p_target_status = 'ON_THE_WAY');

  ELSE
    RAISE EXCEPTION 'ORDER_MANAGE_ROLE_REQUIRED' USING ERRCODE = '42501';
  END IF;

  IF NOT v_allowed THEN
    RAISE EXCEPTION 'INVALID_OR_UNAUTHORIZED_ORDER_TRANSITION' USING ERRCODE = '22023';
  END IF;

  IF v_is_driver AND p_target_status = 'DRIVER_ACCEPTED' THEN
    SELECT * INTO v_delivery
      FROM public.deliveries
     WHERE order_id = p_order_id AND driver_id = v_actor_id
     FOR UPDATE;
    IF v_delivery.order_id IS NULL OR v_delivery.accepted_at IS NOT NULL THEN
      RAISE EXCEPTION 'DRIVER_OFFER_NOT_AVAILABLE' USING ERRCODE = '42501';
    END IF;
    IF v_delivery.offer_expires_at <= now() THEN
      UPDATE public.orders
         SET driver_id = NULL, status = 'READY', updated_at = now()
       WHERE id = p_order_id;
      DELETE FROM public.deliveries WHERE order_id = p_order_id;
      UPDATE public.driver_profiles
         SET is_available_for_dispatch = is_online
       WHERE user_id = v_actor_id;
      INSERT INTO public.order_status_history
        (order_id, from_status, to_status, changed_by_user_id, note)
      VALUES
        (p_order_id, v_order.status, 'READY', NULL,
         'انتهت مهلة قبول عرض التوصيل وأعيد الطلب إلى قائمة الإسناد.');
      RETURN jsonb_build_object('id', p_order_id, 'status', 'READY', 'offerExpired', true);
    END IF;
    UPDATE public.deliveries
       SET accepted_at = now()
     WHERE order_id = p_order_id AND driver_id = v_actor_id;
  END IF;

  UPDATE public.orders
     SET status = p_target_status,
         prep_minutes_estimate = COALESCE(p_prep_minutes, prep_minutes_estimate),
         rejection_or_cancel_reason = COALESCE(NULLIF(btrim(COALESCE(p_reason,'')),''), rejection_or_cancel_reason),
         updated_at = now()
   WHERE id = p_order_id;

  IF p_target_status = 'PICKED_UP' THEN
    UPDATE public.deliveries
       SET picked_up_at = now()
     WHERE order_id = p_order_id AND driver_id = v_actor_id;
  END IF;

  IF p_target_status = 'CANCELLED' AND v_order.driver_id IS NOT NULL THEN
    UPDATE public.driver_profiles
       SET is_available_for_dispatch = is_online
     WHERE user_id = v_order.driver_id;
    DELETE FROM public.deliveries WHERE order_id = p_order_id;
  END IF;

  INSERT INTO public.order_status_history
    (order_id, from_status, to_status, changed_by_user_id, note)
  VALUES
    (p_order_id, v_order.status, p_target_status, v_actor_id,
     NULLIF(btrim(COALESCE(p_reason,'')), ''));

  RETURN jsonb_build_object('id', p_order_id, 'status', p_target_status);
END
$function$;
REVOKE ALL ON FUNCTION public.wasel_transition_order_status(p_order_id uuid, p_target_status text, p_reason text, p_prep_minutes integer) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.wasel_transition_order_status(p_order_id uuid, p_target_status text, p_reason text, p_prep_minutes integer) TO authenticated;

CREATE OR REPLACE FUNCTION public.wasel_update_commission_rate(p_new_rate_percent numeric, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private', 'auth', 'extensions'
AS $function$
DECLARE
  v_actor_id uuid := private.current_app_user_id();
  v_previous numeric(5,2);
  v_request_ref text := gen_random_uuid()::text;
BEGIN
  IF auth.uid() IS NULL OR v_actor_id IS NULL
     OR NOT (private.has_role('ADMIN') OR private.has_role('SUPER_ADMIN')) THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED' USING ERRCODE = '42501';
  END IF;
  IF p_reason IS NULL OR length(btrim(p_reason)) < 4 OR length(p_reason) > 500
     OR (p_new_rate_percent IS NOT NULL AND
         (p_new_rate_percent < 0 OR p_new_rate_percent > 100)) THEN
    RAISE EXCEPTION 'INVALID_COMMISSION_UPDATE' USING ERRCODE = '22023';
  END IF;

  SELECT commission_rate_percent
    INTO v_previous
    FROM public.commission_settings
   WHERE id = 1
   FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'COMMISSION_SETTINGS_MISSING' USING ERRCODE = '55000';
  END IF;

  UPDATE public.commission_settings
     SET commission_rate_percent = p_new_rate_percent,
         updated_by_user_id = v_actor_id,
         updated_at = now()
   WHERE id = 1;

  INSERT INTO public.commission_history
    (previous_rate_percent, new_rate_percent, changed_by_user_id, reason)
  VALUES
    (v_previous, p_new_rate_percent, v_actor_id, btrim(p_reason));

  INSERT INTO public.audit_logs
    (actor_user_id, action_type, entity_type, entity_id, previous_value,
     new_value, reason, request_reference)
  VALUES
    (v_actor_id, 'COMMISSION_RATE_UPDATED', 'commission_settings', '1',
     COALESCE(v_previous::text, 'NULL'),
     COALESCE(p_new_rate_percent::text, 'NULL'),
     btrim(p_reason), v_request_ref);

  RETURN jsonb_build_object(
    'previousRatePercent', v_previous,
    'newRatePercent', p_new_rate_percent
  );
END
$function$;
REVOKE ALL ON FUNCTION public.wasel_update_commission_rate(p_new_rate_percent numeric, p_reason text) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.wasel_update_commission_rate(p_new_rate_percent numeric, p_reason text) TO authenticated;
