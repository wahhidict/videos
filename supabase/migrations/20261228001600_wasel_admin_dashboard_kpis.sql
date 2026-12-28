CREATE OR REPLACE FUNCTION public.wasel_admin_dashboard_kpis()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, auth
AS $function$
DECLARE
  v_actor uuid := private.current_app_user_id();
  v_result jsonb;
BEGIN
  IF auth.uid() IS NULL OR v_actor IS NULL
     OR NOT (private.has_role('ADMIN') OR private.has_role('SUPER_ADMIN')) THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED' USING ERRCODE = '42501';
  END IF;

  SELECT jsonb_build_object(
    'total_orders', count(*),
    'food_gmv', COALESCE(sum(o.food_amount_f) FILTER (WHERE o.status='DELIVERED'),0),
    'total_delivery_fees', COALESCE(sum(o.delivery_fee_d) FILTER (WHERE o.status='DELIVERED'),0),
    'platform_commission_revenue', COALESCE(sum(o.commission_amount_c) FILTER (WHERE o.is_commission_deducted),0),
    'pending_orders', count(*) FILTER (WHERE o.status='PENDING'),
    'active_orders', count(*) FILTER (WHERE o.status IN ('ACCEPTED','PREPARING','READY','DRIVER_ASSIGNED','DRIVER_ACCEPTED','PICKED_UP','ON_THE_WAY')),
    'delivered_orders', count(*) FILTER (WHERE o.status='DELIVERED'),
    'cancelled_orders', count(*) FILTER (WHERE o.status IN ('CANCELLED','REJECTED'))
  )
  INTO v_result
  FROM public.orders o;

  RETURN v_result;
END
$function$;

REVOKE ALL ON FUNCTION public.wasel_admin_dashboard_kpis() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.wasel_admin_dashboard_kpis() TO authenticated;
