-- Supabase Realtime publication for application surfaces.
-- Row-level SELECT policies on each published table remain the data boundary.
-- Private channel topics are restricted below; clients must subscribe with private=true.

DO $$
DECLARE
  v_table text;
  v_tables text[] := ARRAY[
    'restaurants','categories','products','product_options','product_images',
    'orders','order_items','order_status_history','deliveries',
    'driver_locations','driver_wallets','wallet_transactions',
    'driver_receivables','restaurant_settlements','topup_requests','notifications'
  ];
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime') THEN
    RAISE EXCEPTION 'SUPABASE_REALTIME_PUBLICATION_MISSING';
  END IF;
  FOREACH v_table IN ARRAY v_tables LOOP
    IF EXISTS (
      SELECT 1 FROM information_schema.tables
      WHERE table_schema='public' AND table_name=v_table AND table_type='BASE TABLE'
    ) AND NOT EXISTS (
      SELECT 1 FROM pg_publication_tables
      WHERE pubname='supabase_realtime' AND schemaname='public' AND tablename=v_table
    ) THEN
      EXECUTE format('ALTER PUBLICATION supabase_realtime ADD TABLE public.%I', v_table);
    END IF;
  END LOOP;
END $$;

DROP POLICY IF EXISTS wasel_realtime_order_private_topic ON realtime.messages;
CREATE POLICY wasel_realtime_order_private_topic
  ON realtime.messages FOR SELECT TO authenticated
  USING (
    CASE
      WHEN realtime.topic() ~
        '^wasel:order:[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
      THEN private.can_access_order(
        substring(realtime.topic() FROM length('wasel:order:') + 1)::uuid
      )
      ELSE false
    END
  );

DROP POLICY IF EXISTS wasel_realtime_user_private_topic ON realtime.messages;
CREATE POLICY wasel_realtime_user_private_topic
  ON realtime.messages FOR SELECT TO authenticated
  USING (
    CASE
      WHEN realtime.topic() ~
        '^wasel:user:[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
      THEN substring(realtime.topic() FROM length('wasel:user:') + 1)::uuid
           = private.current_app_user_id()
      ELSE false
    END
  );

DROP POLICY IF EXISTS wasel_realtime_restaurant_private_topic ON realtime.messages;
CREATE POLICY wasel_realtime_restaurant_private_topic
  ON realtime.messages FOR SELECT TO authenticated
  USING (
    CASE
      WHEN realtime.topic() ~
        '^wasel:restaurant:[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
      THEN private.is_restaurant_member(
        substring(realtime.topic() FROM length('wasel:restaurant:') + 1)::uuid
      ) OR private.is_admin()
      ELSE false
    END
  );
