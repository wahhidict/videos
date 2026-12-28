-- Preserve the commission percentage captured when the order was created.
-- Reassignment must not silently change the agreed commission after an order exists.
DO $migration$
DECLARE
  v_definition text;
  v_old text := $old$
  SELECT commission_rate_percent INTO v_commission_rate
    FROM public.commission_settings WHERE id = 1 FOR SHARE;
  IF v_commission_rate IS NULL OR v_commission_rate < 0 OR v_commission_rate > 100 THEN
    RAISE EXCEPTION 'COMMISSION_RATE_NOT_CONFIGURED' USING ERRCODE = '55000';
  END IF;
$old$;
  v_new text := $new$
  -- Use the immutable rate captured by the order-insert trigger.
  v_commission_rate := v_order.commission_rate_snapshot;
  IF v_commission_rate IS NULL OR v_commission_rate < 0 OR v_commission_rate > 100 THEN
    RAISE EXCEPTION 'COMMISSION_RATE_SNAPSHOT_MISSING' USING ERRCODE = '55000';
  END IF;
$new$;
BEGIN
  v_definition := pg_get_functiondef('public.wasel_assign_driver(uuid,uuid)'::regprocedure);
  IF position(v_old IN v_definition) = 0 THEN
    RAISE EXCEPTION 'EXPECTED_COMMISSION_LOOKUP_BLOCK_NOT_FOUND';
  END IF;
  v_definition := replace(v_definition, v_old, v_new);
  EXECUTE v_definition;
END
$migration$;
