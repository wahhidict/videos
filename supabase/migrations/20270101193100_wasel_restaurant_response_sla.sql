-- Restaurant response SLA: mark overdue PENDING orders and notify administrators.
-- This migration is intentionally unapplied in production. It does not auto-cancel
-- customer orders: management receives an actionable escalation and decides.
ALTER TABLE public.platform_settings
  ADD COLUMN IF NOT EXISTS restaurant_response_timeout_seconds integer
  NOT NULL DEFAULT 60;

ALTER TABLE public.platform_settings
  DROP CONSTRAINT IF EXISTS platform_settings_restaurant_response_timeout_check;
ALTER TABLE public.platform_settings
  ADD CONSTRAINT platform_settings_restaurant_response_timeout_check
  CHECK (restaurant_response_timeout_seconds BETWEEN 15 AND 600);

ALTER TABLE public.orders
  ADD COLUMN IF NOT EXISTS restaurant_response_due_at timestamptz NULL,
  ADD COLUMN IF NOT EXISTS restaurant_sla_status text NOT NULL DEFAULT 'WAITING',
  ADD COLUMN IF NOT EXISTS restaurant_sla_escalated_at timestamptz NULL;

ALTER TABLE public.orders
  DROP CONSTRAINT IF EXISTS orders_restaurant_sla_status_check;
ALTER TABLE public.orders
  ADD CONSTRAINT orders_restaurant_sla_status_check
  CHECK (restaurant_sla_status IN ('WAITING', 'ESCALATED', 'RESOLVED'));

CREATE INDEX IF NOT EXISTS idx_orders_restaurant_sla_due
  ON public.orders(restaurant_response_due_at, created_at)
  WHERE status = 'PENDING' AND restaurant_sla_status = 'WAITING';

UPDATE public.orders o
   SET restaurant_response_due_at =
       o.created_at + make_interval(secs => COALESCE(
         (SELECT ps.restaurant_response_timeout_seconds
            FROM public.platform_settings ps WHERE ps.id = 1), 60))
 WHERE o.status = 'PENDING'
   AND o.restaurant_response_due_at IS NULL;

CREATE OR REPLACE FUNCTION private.set_restaurant_order_sla()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_timeout integer;
BEGIN
  IF TG_OP = 'INSERT' AND NEW.status = 'PENDING' THEN
    SELECT ps.restaurant_response_timeout_seconds
      INTO v_timeout
      FROM public.platform_settings ps
     WHERE ps.id = 1;
    NEW.restaurant_response_due_at :=
      now() + make_interval(secs => COALESCE(v_timeout, 60));
    NEW.restaurant_sla_status := 'WAITING';
    NEW.restaurant_sla_escalated_at := NULL;
  ELSIF TG_OP = 'UPDATE' AND OLD.status = 'PENDING'
        AND NEW.status <> 'PENDING' THEN
    NEW.restaurant_sla_status := 'RESOLVED';
  END IF;
  RETURN NEW;
END
$function$;

REVOKE ALL ON FUNCTION private.set_restaurant_order_sla() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS wasel_restaurant_order_sla ON public.orders;
CREATE TRIGGER wasel_restaurant_order_sla
BEFORE INSERT OR UPDATE OF status ON public.orders
FOR EACH ROW EXECUTE FUNCTION private.set_restaurant_order_sla();

CREATE OR REPLACE FUNCTION public.wasel_escalate_overdue_restaurant_orders(
  p_limit integer DEFAULT 100
)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = 'pg_catalog', 'public', 'private'
AS $function$
DECLARE
  v_order record;
  v_count integer := 0;
  v_admin record;
BEGIN
  IF p_limit IS NULL OR p_limit < 1 OR p_limit > 500 THEN
    RAISE EXCEPTION 'INVALID_SLA_BATCH_SIZE' USING ERRCODE = '22023';
  END IF;

  FOR v_order IN
    SELECT o.id, o.order_number, o.restaurant_id, r.name_ar AS restaurant_name
      FROM public.orders o
      JOIN public.restaurants r ON r.id = o.restaurant_id
     WHERE o.status = 'PENDING'
       AND o.restaurant_sla_status = 'WAITING'
       AND o.restaurant_response_due_at <= now()
     ORDER BY o.restaurant_response_due_at, o.created_at
     FOR UPDATE OF o SKIP LOCKED
     LIMIT p_limit
  LOOP
    UPDATE public.orders
       SET restaurant_sla_status = 'ESCALATED',
           restaurant_sla_escalated_at = now(),
           updated_at = now()
     WHERE id = v_order.id
       AND status = 'PENDING'
       AND restaurant_sla_status = 'WAITING';

    IF FOUND THEN
      FOR v_admin IN
        SELECT ur.user_id
          FROM public.user_roles ur
          JOIN public.roles role ON role.id = ur.role_id
         WHERE role.code IN ('ADMIN', 'SUPER_ADMIN')
      LOOP
        INSERT INTO public.notifications
          (user_id, title, body, related_order_id, channel)
        VALUES
          (v_admin.user_id,
           'طلب تجاوز مهلة المطعم',
           'الطلب ' || v_order.order_number || ' من ' ||
             v_order.restaurant_name || ' لم يتلقَّ رداً خلال المهلة المحددة.',
           v_order.id,
           'IN_APP');
      END LOOP;
      v_count := v_count + 1;
    END IF;
  END LOOP;

  RETURN v_count;
END
$function$;

REVOKE ALL ON FUNCTION public.wasel_escalate_overdue_restaurant_orders(integer)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.wasel_escalate_overdue_restaurant_orders(integer)
  TO service_role;
