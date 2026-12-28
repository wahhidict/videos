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

  v_commission_rate := v_order.commission_rate_snapshot;
  v_commission_configured := v_commission_rate IS NOT NULL;
  IF NOT v_commission_configured THEN
    RAISE EXCEPTION 'COMMISSION_RATE_NOT_CONFIGURED' USING ERRCODE = '55000';
  END IF;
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
$function$
;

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
  v_commission_rate numeric(5,2);
  v_required_commission numeric(14,2);
  v_wallet_balance numeric(14,2);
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

  SELECT commission_rate_percent INTO v_commission_rate
    FROM public.commission_settings WHERE id = 1 FOR SHARE;
  IF v_commission_rate IS NULL OR v_commission_rate < 0 OR v_commission_rate > 100 THEN
    RAISE EXCEPTION 'COMMISSION_RATE_NOT_CONFIGURED' USING ERRCODE = '55000';
  END IF;

  SELECT prepaid_balance_p INTO v_wallet_balance
    FROM public.driver_wallets WHERE driver_id = p_driver_id FOR UPDATE;
  IF v_wallet_balance IS NULL THEN
    RAISE EXCEPTION 'DRIVER_WALLET_MISSING' USING ERRCODE = '55000';
  END IF;
  v_required_commission := round(v_order.delivery_fee_d * v_commission_rate / 100, 2);
  IF v_wallet_balance < v_required_commission THEN
    RAISE EXCEPTION 'DRIVER_PREPAID_BALANCE_INSUFFICIENT' USING ERRCODE = '22023';
  END IF;

  UPDATE public.orders
     SET driver_id = p_driver_id,
         status = 'DRIVER_ASSIGNED',
         commission_rate_snapshot = v_commission_rate,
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
$function$
;


CREATE OR REPLACE FUNCTION public.wasel_admin_update_restaurant_location(
  p_restaurant_id uuid,p_lat double precision,p_lng double precision,p_reason text
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, public, private, auth, extensions
AS $function$
DECLARE
  v_actor uuid := private.current_app_user_id();
  v_restaurant public.restaurants%ROWTYPE;
  v_location public.geography;
  v_request text := gen_random_uuid()::text;
BEGIN
  IF auth.uid() IS NULL OR v_actor IS NULL
     OR NOT (private.has_role('ADMIN') OR private.has_role('SUPER_ADMIN')) THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED' USING ERRCODE='42501';
  END IF;
  IF p_restaurant_id IS NULL OR p_lat IS NULL OR p_lng IS NULL
     OR p_lat NOT BETWEEN -90 AND 90 OR p_lng NOT BETWEEN -180 AND 180
     OR p_lat::text IN ('NaN','Infinity','-Infinity')
     OR p_lng::text IN ('NaN','Infinity','-Infinity')
     OR p_reason IS NULL OR length(btrim(p_reason)) < 3 OR length(p_reason)>500 THEN
    RAISE EXCEPTION 'INVALID_RESTAURANT_LOCATION' USING ERRCODE='22023';
  END IF;
  SELECT * INTO v_restaurant FROM public.restaurants
   WHERE id=p_restaurant_id FOR UPDATE;
  IF v_restaurant.id IS NULL THEN RAISE EXCEPTION 'RESTAURANT_NOT_FOUND' USING ERRCODE='P0002'; END IF;
  IF EXISTS (
    SELECT 1 FROM public.orders o WHERE o.restaurant_id=p_restaurant_id
      AND o.status IN ('PENDING','ACCEPTED','PREPARING','READY','DRIVER_ASSIGNED','DRIVER_ACCEPTED','PICKED_UP','ON_THE_WAY')
  ) THEN RAISE EXCEPTION 'RESTAURANT_HAS_ACTIVE_ORDERS' USING ERRCODE='22023'; END IF;

  v_location := ST_SetSRID(ST_MakePoint(p_lng,p_lat),4326)::public.geography;
  IF NOT EXISTS (
    SELECT 1 FROM public.service_zones z WHERE z.id=v_restaurant.zone_id
      AND z.is_active AND z.coverage_polygon IS NOT NULL
      AND ST_Covers(z.coverage_polygon::public.geometry,v_location::public.geometry)
  ) THEN RAISE EXCEPTION 'LOCATION_OUTSIDE_ACTIVE_ZONE' USING ERRCODE='22023'; END IF;

  UPDATE public.restaurants SET location=v_location WHERE id=p_restaurant_id;
  INSERT INTO public.audit_logs(actor_user_id,action_type,entity_type,entity_id,previous_value,new_value,reason,request_reference)
  VALUES(v_actor,'RESTAURANT_LOCATION_UPDATED','restaurants',p_restaurant_id::text,
    ST_AsText(v_restaurant.location::public.geometry),
    ST_AsText(v_location::public.geometry),btrim(p_reason),v_request);
  RETURN jsonb_build_object('restaurantId',p_restaurant_id,'latitude',p_lat,'longitude',p_lng);
END
$function$;

CREATE OR REPLACE FUNCTION public.wasel_admin_update_platform_settings(
  p_low_balance_warning_threshold numeric,
  p_driver_offer_timeout_seconds integer,
  p_reason text
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, public, private, auth, extensions
AS $function$
DECLARE
  v_actor uuid := private.current_app_user_id();
  v_old_threshold numeric;
  v_old_timeout integer;
  v_request text := gen_random_uuid()::text;
BEGIN
  IF auth.uid() IS NULL OR v_actor IS NULL
     OR NOT (private.has_role('ADMIN') OR private.has_role('SUPER_ADMIN')) THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED' USING ERRCODE='42501';
  END IF;
  IF (p_low_balance_warning_threshold IS NOT NULL AND p_low_balance_warning_threshold < 0)
     OR p_driver_offer_timeout_seconds NOT BETWEEN 5 AND 600
     OR p_reason IS NULL OR length(btrim(p_reason)) < 4 OR length(p_reason)>500 THEN
    RAISE EXCEPTION 'INVALID_PLATFORM_SETTINGS' USING ERRCODE='22023';
  END IF;

  SELECT low_balance_warning_threshold,driver_offer_timeout_seconds
    INTO v_old_threshold,v_old_timeout
    FROM public.platform_settings WHERE id=1 FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'PLATFORM_SETTINGS_MISSING' USING ERRCODE='55000'; END IF;

  UPDATE public.platform_settings
     SET low_balance_warning_threshold=p_low_balance_warning_threshold,
         driver_offer_timeout_seconds=p_driver_offer_timeout_seconds,
         updated_at=now()
   WHERE id=1;

  INSERT INTO public.audit_logs(actor_user_id,action_type,entity_type,entity_id,previous_value,new_value,reason,request_reference)
  VALUES(v_actor,'PLATFORM_SETTINGS_UPDATED','platform_settings','1',
    jsonb_build_object('low_balance_warning_threshold',v_old_threshold,'driver_offer_timeout_seconds',v_old_timeout)::text,
    jsonb_build_object('low_balance_warning_threshold',p_low_balance_warning_threshold,'driver_offer_timeout_seconds',p_driver_offer_timeout_seconds)::text,
    btrim(p_reason),v_request);
  RETURN jsonb_build_object('lowBalanceWarningThreshold',p_low_balance_warning_threshold,
    'driverOfferTimeoutSeconds',p_driver_offer_timeout_seconds);
END
$function$;

CREATE OR REPLACE FUNCTION public.wasel_admin_soft_delete_restaurant(
  p_restaurant_id uuid,p_reason text
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, public, private, auth, extensions
AS $function$
DECLARE
  v_actor uuid := private.current_app_user_id();
  v_previous_status text;
  v_request text := gen_random_uuid()::text;
BEGIN
  IF auth.uid() IS NULL OR v_actor IS NULL
     OR NOT (private.has_role('ADMIN') OR private.has_role('SUPER_ADMIN')) THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED' USING ERRCODE='42501';
  END IF;
  IF p_restaurant_id IS NULL OR p_reason IS NULL
     OR length(btrim(p_reason))<4 OR length(p_reason)>500 THEN
    RAISE EXCEPTION 'INVALID_RESTAURANT_DELETE' USING ERRCODE='22023';
  END IF;
  SELECT status INTO v_previous_status FROM public.restaurants
   WHERE id=p_restaurant_id AND deleted_at IS NULL FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'RESTAURANT_NOT_FOUND_OR_DELETED' USING ERRCODE='P0002'; END IF;
  IF EXISTS (
    SELECT 1 FROM public.orders o WHERE o.restaurant_id=p_restaurant_id
      AND o.status IN ('PENDING','ACCEPTED','PREPARING','READY','DRIVER_ASSIGNED','DRIVER_ACCEPTED','PICKED_UP','ON_THE_WAY')
  ) THEN RAISE EXCEPTION 'RESTAURANT_HAS_ACTIVE_ORDERS' USING ERRCODE='22023'; END IF;

  UPDATE public.restaurants SET status='SUSPENDED',is_temporarily_closed=true,
    deleted_at=now(),deleted_by_user_id=v_actor WHERE id=p_restaurant_id;
  INSERT INTO public.audit_logs(actor_user_id,action_type,entity_type,entity_id,previous_value,new_value,reason,request_reference)
  VALUES(v_actor,'RESTAURANT_SOFT_DELETED','restaurants',p_restaurant_id::text,
    v_previous_status,'SOFT_DELETED',btrim(p_reason),v_request);
  RETURN jsonb_build_object('restaurantId',p_restaurant_id,'deleted',true,'softDelete',true);
END
$function$;

CREATE OR REPLACE FUNCTION public.wasel_admin_restore_restaurant(
  p_restaurant_id uuid,p_reason text
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, public, private, auth, extensions
AS $function$
DECLARE
  v_actor uuid := private.current_app_user_id();
BEGIN
  IF auth.uid() IS NULL OR v_actor IS NULL OR NOT private.has_role('SUPER_ADMIN') THEN
    RAISE EXCEPTION 'SUPER_ADMIN_REQUIRED' USING ERRCODE='42501';
  END IF;
  IF p_restaurant_id IS NULL OR p_reason IS NULL
     OR length(btrim(p_reason))<4 OR length(p_reason)>500 THEN
    RAISE EXCEPTION 'INVALID_RESTAURANT_RESTORE' USING ERRCODE='22023';
  END IF;
  UPDATE public.restaurants SET deleted_at=NULL,deleted_by_user_id=NULL,
    status='PENDING_REVIEW',is_temporarily_closed=true
   WHERE id=p_restaurant_id AND deleted_at IS NOT NULL;
  IF NOT FOUND THEN RAISE EXCEPTION 'DELETED_RESTAURANT_NOT_FOUND' USING ERRCODE='P0002'; END IF;
  INSERT INTO public.audit_logs(actor_user_id,action_type,entity_type,entity_id,previous_value,new_value,reason,request_reference)
  VALUES(v_actor,'RESTAURANT_RESTORED','restaurants',p_restaurant_id::text,
    'SOFT_DELETED','PENDING_REVIEW',btrim(p_reason),gen_random_uuid()::text);
  RETURN jsonb_build_object('restaurantId',p_restaurant_id,'deleted',false,'status','PENDING_REVIEW');
END
$function$;

DROP POLICY IF EXISTS service_zones_admin_read ON public.service_zones;
CREATE POLICY service_zones_admin_read ON public.service_zones
  FOR SELECT TO authenticated USING (private.is_admin());

DROP POLICY IF EXISTS complaints_customer_admin_read ON public.complaints;
CREATE POLICY complaints_customer_admin_read ON public.complaints
  FOR SELECT TO authenticated USING (
    customer_id=private.current_app_user_id() OR private.is_admin()
  );
GRANT SELECT ON public.complaints, public.service_zones TO authenticated;



REVOKE ALL ON FUNCTION public.wasel_admin_update_restaurant_location(uuid,double precision,double precision,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.wasel_admin_update_restaurant_location(uuid,double precision,double precision,text) TO authenticated;
REVOKE ALL ON FUNCTION public.wasel_admin_update_platform_settings(numeric,integer,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.wasel_admin_update_platform_settings(numeric,integer,text) TO authenticated;
REVOKE ALL ON FUNCTION public.wasel_admin_soft_delete_restaurant(uuid,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.wasel_admin_soft_delete_restaurant(uuid,text) TO authenticated;
REVOKE ALL ON FUNCTION public.wasel_admin_restore_restaurant(uuid,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.wasel_admin_restore_restaurant(uuid,text) TO authenticated;
