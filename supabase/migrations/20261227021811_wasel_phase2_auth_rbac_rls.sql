-- WASEL Phase 2: Supabase Auth identity bridge and actor/tenant RLS.
-- Legacy Neon users/passwords/sessions are deliberately NOT imported.
-- Supabase Auth becomes the sole credential authority for this target project.

ALTER TABLE public.users ALTER COLUMN password_hash DROP NOT NULL;

CREATE SCHEMA IF NOT EXISTS private;
REVOKE ALL ON SCHEMA private FROM PUBLIC, anon, authenticated;
GRANT USAGE ON SCHEMA private TO authenticated;

CREATE TABLE IF NOT EXISTS private.auth_identity_map (
  auth_user_id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  app_user_id uuid NOT NULL UNIQUE REFERENCES public.users(id) ON DELETE CASCADE,
  linked_at timestamptz NOT NULL DEFAULT now()
);
REVOKE ALL ON TABLE private.auth_identity_map FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION private.current_app_user_id()
RETURNS uuid LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
  SELECT m.app_user_id FROM private.auth_identity_map m
  WHERE m.auth_user_id = (SELECT auth.uid()) LIMIT 1
$$;

CREATE OR REPLACE FUNCTION private.has_role(p_role text)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.user_roles ur
    JOIN public.roles r ON r.id = ur.role_id
    WHERE ur.user_id = private.current_app_user_id() AND r.code = p_role
  )
$$;

CREATE OR REPLACE FUNCTION private.is_admin()
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
  SELECT private.has_role('ADMIN') OR private.has_role('SUPER_ADMIN')
$$;

CREATE OR REPLACE FUNCTION private.is_restaurant_member(p_restaurant_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.restaurants r
    WHERE r.id = p_restaurant_id AND (
      r.owner_user_id = private.current_app_user_id()
      OR EXISTS (
        SELECT 1 FROM public.restaurant_staff s
        WHERE s.restaurant_id = r.id
          AND s.user_id = private.current_app_user_id()
          AND s.is_active
      )
    )
  )
$$;

CREATE OR REPLACE FUNCTION private.can_access_order(p_order_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.orders o
    WHERE o.id = p_order_id AND (
      o.customer_id = private.current_app_user_id()
      OR o.driver_id = private.current_app_user_id()
      OR private.is_restaurant_member(o.restaurant_id)
      OR private.is_admin()
    )
  )
$$;

CREATE OR REPLACE FUNCTION private.handle_auth_user_created()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_app_user_id uuid := new.id;
  v_email text := COALESCE(new.email, new.id::text || '@phone.wasel.invalid');
  v_phone text := COALESCE(new.phone, 'auth:' || new.id::text);
  v_name text := COALESCE(NULLIF(new.raw_user_meta_data->>'full_name',''),
                          NULLIF(new.raw_user_meta_data->>'name',''),
                          'مستخدم واصل');
BEGIN
  INSERT INTO public.users
    (id, full_name, email, phone, password_hash, is_active, is_verified,
     two_factor_enabled, two_factor_secret_enc, created_at, updated_at)
  VALUES
    (v_app_user_id, v_name, lower(v_email), v_phone, NULL, true,
     (new.email_confirmed_at IS NOT NULL OR new.phone_confirmed_at IS NOT NULL),
     false, NULL, now(), now())
  ON CONFLICT (id) DO NOTHING;

  INSERT INTO private.auth_identity_map(auth_user_id, app_user_id)
  VALUES (new.id, v_app_user_id)
  ON CONFLICT (auth_user_id) DO NOTHING;

  INSERT INTO public.user_roles(user_id, role_id)
  SELECT v_app_user_id, r.id FROM public.roles r
  WHERE r.code = 'CUSTOMER'
  ON CONFLICT DO NOTHING;

  RETURN new;
END
$$;

DROP TRIGGER IF EXISTS wasel_auth_user_created ON auth.users;
CREATE TRIGGER wasel_auth_user_created
AFTER INSERT ON auth.users
FOR EACH ROW EXECUTE FUNCTION private.handle_auth_user_created();

REVOKE ALL ON FUNCTION private.current_app_user_id() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION private.has_role(text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION private.is_admin() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION private.is_restaurant_member(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION private.can_access_order(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION private.handle_auth_user_created() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.current_app_user_id() TO authenticated;
GRANT EXECUTE ON FUNCTION private.has_role(text) TO authenticated;
GRANT EXECUTE ON FUNCTION private.is_admin() TO authenticated;
GRANT EXECUTE ON FUNCTION private.is_restaurant_member(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION private.can_access_order(uuid) TO authenticated;

-- Start from no direct table grants. Only explicit safe read/write surfaces follow.
REVOKE ALL PRIVILEGES ON ALL TABLES IN SCHEMA public FROM anon, authenticated;
REVOKE ALL PRIVILEGES ON ALL SEQUENCES IN SCHEMA public FROM anon, authenticated;

GRANT SELECT ON public.service_zones, public.restaurants, public.categories,
  public.products, public.product_options, public.product_images,
  public.promotions, public.reviews TO anon;

GRANT SELECT ON public.addresses, public.categories, public.customer_profiles,
  public.deliveries, public.driver_locations, public.driver_profiles,
  public.driver_receivables, public.driver_wallets, public.favorites,
  public.notifications, public.order_items, public.order_status_history,
  public.orders, public.product_images, public.product_options, public.products,
  public.promotions, public.restaurant_settlements, public.restaurant_staff,
  public.restaurants, public.reviews, public.roles, public.service_zones,
  public.topup_proofs, public.topup_requests, public.user_roles, public.vehicles,
  public.wallet_transactions TO authenticated;

GRANT SELECT (id, full_name, email, phone, is_active, is_verified, created_at, updated_at)
  ON public.users TO authenticated;
GRANT SELECT (user_id, zone_id, is_online, is_available_for_dispatch, rating_avg)
  ON public.driver_profiles TO authenticated;

GRANT INSERT, UPDATE, DELETE ON public.addresses TO authenticated;
GRANT INSERT, DELETE ON public.favorites TO authenticated;
GRANT UPDATE (is_read) ON public.notifications TO authenticated;
GRANT INSERT (order_id, restaurant_id, customer_id, rating, comment) ON public.reviews TO authenticated;
GRANT INSERT ON public.topup_requests TO authenticated;
GRANT INSERT, UPDATE, DELETE ON public.categories, public.products,
  public.product_options, public.product_images, public.promotions TO authenticated;
GRANT UPDATE (name_ar, description_ar, address_text, logo_url, cover_image_url,
  is_temporarily_closed, working_hours_json, holiday_notes, min_order_amount,
  delivery_fee) ON public.restaurants TO authenticated;
GRANT UPDATE (is_online, is_available_for_dispatch, zone_id) ON public.driver_profiles TO authenticated;

-- Anonymous menu/service-area visibility is restricted to active records.
DROP POLICY IF EXISTS service_zones_public_read ON public.service_zones;
CREATE POLICY service_zones_public_read ON public.service_zones
  FOR SELECT TO anon USING (is_active);

DROP POLICY IF EXISTS restaurants_public_read ON public.restaurants;
CREATE POLICY restaurants_public_read ON public.restaurants
  FOR SELECT TO anon USING (status = 'ACTIVE' AND deleted_at IS NULL);

DROP POLICY IF EXISTS categories_public_read ON public.categories;
CREATE POLICY categories_public_read ON public.categories
  FOR SELECT TO anon USING (EXISTS (
    SELECT 1 FROM public.restaurants r WHERE r.id = categories.restaurant_id
      AND r.status = 'ACTIVE' AND r.deleted_at IS NULL
  ));

DROP POLICY IF EXISTS products_public_read ON public.products;
CREATE POLICY products_public_read ON public.products
  FOR SELECT TO anon USING (is_available AND NOT is_deleted AND EXISTS (
    SELECT 1 FROM public.restaurants r WHERE r.id = products.restaurant_id
      AND r.status = 'ACTIVE' AND r.deleted_at IS NULL
  ));

DROP POLICY IF EXISTS product_options_public_read ON public.product_options;
CREATE POLICY product_options_public_read ON public.product_options
  FOR SELECT TO anon USING (EXISTS (
    SELECT 1 FROM public.products p JOIN public.restaurants r ON r.id = p.restaurant_id
    WHERE p.id = product_options.product_id AND p.is_available AND NOT p.is_deleted
      AND r.status = 'ACTIVE' AND r.deleted_at IS NULL
  ));

DROP POLICY IF EXISTS product_images_public_read ON public.product_images;
CREATE POLICY product_images_public_read ON public.product_images
  FOR SELECT TO anon USING (EXISTS (
    SELECT 1 FROM public.products p JOIN public.restaurants r ON r.id = p.restaurant_id
    WHERE p.id = product_images.product_id AND p.is_available AND NOT p.is_deleted
      AND r.status = 'ACTIVE' AND r.deleted_at IS NULL
  ));

DROP POLICY IF EXISTS promotions_public_read ON public.promotions;
CREATE POLICY promotions_public_read ON public.promotions
  FOR SELECT TO anon USING (status = 'ACTIVE' AND starts_at <= now()
    AND ends_at >= now() AND EXISTS (
      SELECT 1 FROM public.restaurants r WHERE r.id = promotions.restaurant_id
        AND r.status = 'ACTIVE' AND r.deleted_at IS NULL
    ));

DROP POLICY IF EXISTS reviews_public_read ON public.reviews;
CREATE POLICY reviews_public_read ON public.reviews
  FOR SELECT TO anon USING (true);

-- Authenticated self/tenant access.
DROP POLICY IF EXISTS users_self_read ON public.users;
CREATE POLICY users_self_read ON public.users FOR SELECT TO authenticated
  USING (id = (SELECT private.current_app_user_id()) OR (SELECT private.is_admin()));

DROP POLICY IF EXISTS customer_profiles_self ON public.customer_profiles;
CREATE POLICY customer_profiles_self ON public.customer_profiles FOR SELECT TO authenticated
  USING (user_id = (SELECT private.current_app_user_id()) OR (SELECT private.is_admin()));

DROP POLICY IF EXISTS addresses_owner ON public.addresses;
CREATE POLICY addresses_owner ON public.addresses FOR ALL TO authenticated
  USING (user_id = (SELECT private.current_app_user_id()) OR (SELECT private.is_admin()))
  WITH CHECK (user_id = (SELECT private.current_app_user_id()) OR (SELECT private.is_admin()));

DROP POLICY IF EXISTS favorites_owner ON public.favorites;
CREATE POLICY favorites_owner ON public.favorites FOR ALL TO authenticated
  USING (user_id = (SELECT private.current_app_user_id()) OR (SELECT private.is_admin()))
  WITH CHECK (user_id = (SELECT private.current_app_user_id()) OR (SELECT private.is_admin()));

DROP POLICY IF EXISTS restaurants_member_read ON public.restaurants;
CREATE POLICY restaurants_member_read ON public.restaurants FOR SELECT TO authenticated
  USING ((status = 'ACTIVE' AND deleted_at IS NULL)
    OR private.is_restaurant_member(id) OR (SELECT private.is_admin()));

DROP POLICY IF EXISTS restaurants_owner_update ON public.restaurants;
CREATE POLICY restaurants_owner_update ON public.restaurants FOR UPDATE TO authenticated
  USING (private.is_restaurant_member(id) OR (SELECT private.is_admin()))
  WITH CHECK (private.is_restaurant_member(id) OR (SELECT private.is_admin()));

DROP POLICY IF EXISTS categories_tenant_manage ON public.categories;
CREATE POLICY categories_tenant_manage ON public.categories FOR ALL TO authenticated
  USING (private.is_restaurant_member(restaurant_id) OR (SELECT private.is_admin()))
  WITH CHECK (private.is_restaurant_member(restaurant_id) OR (SELECT private.is_admin()));

DROP POLICY IF EXISTS products_tenant_manage ON public.products;
CREATE POLICY products_tenant_manage ON public.products FOR ALL TO authenticated
  USING (private.is_restaurant_member(restaurant_id) OR (SELECT private.is_admin()))
  WITH CHECK (private.is_restaurant_member(restaurant_id) OR (SELECT private.is_admin()));

DROP POLICY IF EXISTS product_options_tenant_manage ON public.product_options;
CREATE POLICY product_options_tenant_manage ON public.product_options FOR ALL TO authenticated
  USING (EXISTS (SELECT 1 FROM public.products p WHERE p.id = product_options.product_id
    AND (private.is_restaurant_member(p.restaurant_id) OR (SELECT private.is_admin()))))
  WITH CHECK (EXISTS (SELECT 1 FROM public.products p WHERE p.id = product_options.product_id
    AND (private.is_restaurant_member(p.restaurant_id) OR (SELECT private.is_admin()))));

DROP POLICY IF EXISTS product_images_tenant_manage ON public.product_images;
CREATE POLICY product_images_tenant_manage ON public.product_images FOR ALL TO authenticated
  USING (EXISTS (SELECT 1 FROM public.products p WHERE p.id = product_images.product_id
    AND (private.is_restaurant_member(p.restaurant_id) OR (SELECT private.is_admin()))))
  WITH CHECK (EXISTS (SELECT 1 FROM public.products p WHERE p.id = product_images.product_id
    AND (private.is_restaurant_member(p.restaurant_id) OR (SELECT private.is_admin()))));

DROP POLICY IF EXISTS orders_participant_read ON public.orders;
CREATE POLICY orders_participant_read ON public.orders FOR SELECT TO authenticated
  USING (customer_id = (SELECT private.current_app_user_id())
    OR driver_id = (SELECT private.current_app_user_id())
    OR private.is_restaurant_member(restaurant_id)
    OR (SELECT private.is_admin()));

DROP POLICY IF EXISTS order_items_participant_read ON public.order_items;
CREATE POLICY order_items_participant_read ON public.order_items FOR SELECT TO authenticated
  USING (private.can_access_order(order_id));

DROP POLICY IF EXISTS deliveries_participant_read ON public.deliveries;
CREATE POLICY deliveries_participant_read ON public.deliveries FOR SELECT TO authenticated
  USING (private.can_access_order(order_id));

DROP POLICY IF EXISTS order_history_participant_read ON public.order_status_history;
CREATE POLICY order_history_participant_read ON public.order_status_history FOR SELECT TO authenticated
  USING (private.can_access_order(order_id));

DROP POLICY IF EXISTS driver_profiles_self_read ON public.driver_profiles;
CREATE POLICY driver_profiles_self_read ON public.driver_profiles FOR SELECT TO authenticated
  USING (user_id = (SELECT private.current_app_user_id()) OR (SELECT private.is_admin()));

DROP POLICY IF EXISTS driver_profiles_self_update ON public.driver_profiles;
CREATE POLICY driver_profiles_self_update ON public.driver_profiles FOR UPDATE TO authenticated
  USING (user_id = (SELECT private.current_app_user_id()) OR (SELECT private.is_admin()))
  WITH CHECK (user_id = (SELECT private.current_app_user_id()) OR (SELECT private.is_admin()));

DROP POLICY IF EXISTS driver_locations_scoped_read ON public.driver_locations;
CREATE POLICY driver_locations_scoped_read ON public.driver_locations FOR SELECT TO authenticated
  USING (driver_id = (SELECT private.current_app_user_id())
    OR EXISTS (SELECT 1 FROM public.orders o WHERE o.driver_id = driver_locations.driver_id
      AND (o.customer_id = (SELECT private.current_app_user_id())
        OR private.is_restaurant_member(o.restaurant_id)))
    OR (SELECT private.is_admin()));

DROP POLICY IF EXISTS driver_locations_driver_insert ON public.driver_locations;
CREATE POLICY driver_locations_driver_insert ON public.driver_locations FOR INSERT TO authenticated
  WITH CHECK (driver_id = (SELECT private.current_app_user_id())
    AND (SELECT private.has_role('DRIVER')));

DROP POLICY IF EXISTS driver_wallets_owner_read ON public.driver_wallets;
CREATE POLICY driver_wallets_owner_read ON public.driver_wallets FOR SELECT TO authenticated
  USING (driver_id = (SELECT private.current_app_user_id()) OR (SELECT private.is_admin()));

DROP POLICY IF EXISTS wallet_transactions_owner_read ON public.wallet_transactions;
CREATE POLICY wallet_transactions_owner_read ON public.wallet_transactions FOR SELECT TO authenticated
  USING (driver_id = (SELECT private.current_app_user_id()) OR (SELECT private.is_admin()));

DROP POLICY IF EXISTS driver_receivables_participant_read ON public.driver_receivables;
CREATE POLICY driver_receivables_participant_read ON public.driver_receivables FOR SELECT TO authenticated
  USING (driver_id = (SELECT private.current_app_user_id())
    OR private.is_restaurant_member(restaurant_id) OR (SELECT private.is_admin()));

DROP POLICY IF EXISTS restaurant_settlements_participant_read ON public.restaurant_settlements;
CREATE POLICY restaurant_settlements_participant_read ON public.restaurant_settlements FOR SELECT TO authenticated
  USING (driver_id = (SELECT private.current_app_user_id())
    OR private.is_restaurant_member(restaurant_id) OR (SELECT private.is_admin()));

DROP POLICY IF EXISTS notifications_owner_read ON public.notifications;
CREATE POLICY notifications_owner_read ON public.notifications FOR SELECT TO authenticated
  USING (user_id = (SELECT private.current_app_user_id()) OR (SELECT private.is_admin()));

DROP POLICY IF EXISTS notifications_owner_update ON public.notifications;
CREATE POLICY notifications_owner_update ON public.notifications FOR UPDATE TO authenticated
  USING (user_id = (SELECT private.current_app_user_id()) OR (SELECT private.is_admin()))
  WITH CHECK (user_id = (SELECT private.current_app_user_id()) OR (SELECT private.is_admin()));

DROP POLICY IF EXISTS topup_requests_owner_read ON public.topup_requests;
CREATE POLICY topup_requests_owner_read ON public.topup_requests FOR SELECT TO authenticated
  USING (driver_id = (SELECT private.current_app_user_id()) OR (SELECT private.is_admin()));

DROP POLICY IF EXISTS topup_requests_driver_insert ON public.topup_requests;
CREATE POLICY topup_requests_driver_insert ON public.topup_requests FOR INSERT TO authenticated
  WITH CHECK (driver_id = (SELECT private.current_app_user_id())
    AND (SELECT private.has_role('DRIVER')) AND status = 'PENDING');

DROP POLICY IF EXISTS topup_proofs_owner_read ON public.topup_proofs;
CREATE POLICY topup_proofs_owner_read ON public.topup_proofs FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.topup_requests t
    WHERE t.id = topup_proofs.topup_request_id
      AND (t.driver_id = (SELECT private.current_app_user_id()) OR (SELECT private.is_admin()))));

DROP POLICY IF EXISTS vehicles_owner_read ON public.vehicles;
CREATE POLICY vehicles_owner_read ON public.vehicles FOR SELECT TO authenticated
  USING (driver_id = (SELECT private.current_app_user_id()) OR (SELECT private.is_admin()));

DROP POLICY IF EXISTS reviews_customer_insert ON public.reviews;
CREATE POLICY reviews_customer_insert ON public.reviews FOR INSERT TO authenticated
  WITH CHECK (customer_id = (SELECT private.current_app_user_id())
    AND EXISTS (SELECT 1 FROM public.orders o WHERE o.id = reviews.order_id
      AND o.customer_id = (SELECT private.current_app_user_id())
      AND o.restaurant_id = reviews.restaurant_id AND o.status = 'DELIVERED'));

DROP POLICY IF EXISTS promotions_tenant_manage ON public.promotions;
CREATE POLICY promotions_tenant_manage ON public.promotions FOR ALL TO authenticated
  USING (private.is_restaurant_member(restaurant_id) OR (SELECT private.is_admin()))
  WITH CHECK (private.is_restaurant_member(restaurant_id) OR (SELECT private.is_admin()));

DROP POLICY IF EXISTS user_roles_self_read ON public.user_roles;
CREATE POLICY user_roles_self_read ON public.user_roles FOR SELECT TO authenticated
  USING (user_id = (SELECT private.current_app_user_id()) OR (SELECT private.is_admin()));

-- Sensitive tables deliberately remain inaccessible to client roles:
-- audit_logs, financial_ledger, commission_settings/history, refresh_sessions,
-- complaints (until a reviewed support workflow), platform_settings, permissions.
