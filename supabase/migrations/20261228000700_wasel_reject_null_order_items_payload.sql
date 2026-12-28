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
$function$
