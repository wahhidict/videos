-- Enforce configured restaurant hours and snapshot the platform commission
-- when an order is created. This prevents orders that cannot be financially closed.
CREATE OR REPLACE FUNCTION private.is_restaurant_open_at(
  p_hours jsonb,
  p_at timestamptz DEFAULT now()
)
RETURNS boolean
LANGUAGE plpgsql
IMMUTABLE
SET search_path TO ''
AS $function$
DECLARE
  v_open text;
  v_close text;
  v_local text;
BEGIN
  v_open := COALESCE(p_hours->>'open', p_hours->'daily'->>'open');
  v_close := COALESCE(p_hours->>'close', p_hours->'daily'->>'close');

  IF v_open IS NULL AND v_close IS NULL THEN
    RETURN true;
  END IF;

  IF v_open IS NULL OR v_close IS NULL
     OR v_open !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
     OR v_close !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' THEN
    RETURN false;
  END IF;

  v_local := to_char(p_at AT TIME ZONE 'Asia/Damascus', 'HH24:MI');

  IF v_open = v_close THEN
    RETURN false;
  ELSIF v_open < v_close THEN
    RETURN v_local >= v_open AND v_local < v_close;
  ELSE
    RETURN v_local >= v_open OR v_local < v_close;
  END IF;
END
$function$;

REVOKE ALL ON FUNCTION private.is_restaurant_open_at(jsonb,timestamptz) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.is_restaurant_open_at(jsonb,timestamptz) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION private.prepare_wasel_order_insert()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_hours jsonb;
  v_status text;
  v_closed boolean;
  v_deleted_at timestamptz;
  v_commission_rate numeric(5,2);
BEGIN
  IF NEW.status <> 'PENDING' THEN
    RETURN NEW;
  END IF;

  SELECT r.working_hours_json, r.status, r.is_temporarily_closed, r.deleted_at
    INTO v_hours, v_status, v_closed, v_deleted_at
    FROM public.restaurants r
   WHERE r.id = NEW.restaurant_id
   FOR SHARE;

  IF v_status IS DISTINCT FROM 'ACTIVE' OR COALESCE(v_closed, true) OR v_deleted_at IS NOT NULL THEN
    RAISE EXCEPTION 'RESTAURANT_UNAVAILABLE' USING ERRCODE = '22023';
  END IF;

  IF NOT private.is_restaurant_open_at(v_hours, now()) THEN
    RAISE EXCEPTION 'RESTAURANT_CLOSED_BY_HOURS' USING ERRCODE = '22023';
  END IF;

  SELECT cs.commission_rate_percent
    INTO v_commission_rate
    FROM public.commission_settings cs
   WHERE cs.id = 1
   FOR SHARE;

  IF v_commission_rate IS NULL THEN
    RAISE EXCEPTION 'COMMISSION_RATE_NOT_CONFIGURED' USING ERRCODE = '55000',
      HINT = 'Set the platform commission percentage before accepting orders.';
  END IF;
  IF v_commission_rate < 0 OR v_commission_rate > 100 THEN
    RAISE EXCEPTION 'COMMISSION_RATE_CONFIGURATION_INVALID' USING ERRCODE = '55000';
  END IF;

  NEW.commission_rate_snapshot := v_commission_rate;
  RETURN NEW;
END
$function$;

DROP TRIGGER IF EXISTS wasel_prepare_order_insert ON public.orders;
CREATE TRIGGER wasel_prepare_order_insert
BEFORE INSERT ON public.orders
FOR EACH ROW
EXECUTE FUNCTION private.prepare_wasel_order_insert();

REVOKE ALL ON FUNCTION private.prepare_wasel_order_insert() FROM PUBLIC, anon, authenticated;
