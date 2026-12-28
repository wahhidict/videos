-- Restore public catalogue reads for signed-in users and expose admin-only read models.
-- Sensitive finance/audit tables remain read-only to admins; all mutations use transactional RPCs.

DROP POLICY IF EXISTS service_zones_authenticated_read ON public.service_zones;
CREATE POLICY service_zones_authenticated_read
  ON public.service_zones FOR SELECT TO authenticated
  USING (is_active);

DROP POLICY IF EXISTS categories_authenticated_public_read ON public.categories;
CREATE POLICY categories_authenticated_public_read
  ON public.categories FOR SELECT TO authenticated
  USING (EXISTS (
    SELECT 1 FROM public.restaurants r
     WHERE r.id = categories.restaurant_id
       AND r.status = 'ACTIVE'
       AND r.deleted_at IS NULL
  ));

DROP POLICY IF EXISTS products_authenticated_public_read ON public.products;
CREATE POLICY products_authenticated_public_read
  ON public.products FOR SELECT TO authenticated
  USING (
    is_available = true
    AND is_deleted = false
    AND EXISTS (
      SELECT 1 FROM public.restaurants r
       WHERE r.id = products.restaurant_id
         AND r.status = 'ACTIVE'
         AND r.deleted_at IS NULL
    )
  );

DROP POLICY IF EXISTS product_options_authenticated_public_read ON public.product_options;
CREATE POLICY product_options_authenticated_public_read
  ON public.product_options FOR SELECT TO authenticated
  USING (EXISTS (
    SELECT 1
      FROM public.products p
      JOIN public.restaurants r ON r.id = p.restaurant_id
     WHERE p.id = product_options.product_id
       AND p.is_available = true
       AND p.is_deleted = false
       AND r.status = 'ACTIVE'
       AND r.deleted_at IS NULL
  ));

DROP POLICY IF EXISTS product_images_authenticated_public_read ON public.product_images;
CREATE POLICY product_images_authenticated_public_read
  ON public.product_images FOR SELECT TO authenticated
  USING (EXISTS (
    SELECT 1
      FROM public.products p
      JOIN public.restaurants r ON r.id = p.restaurant_id
     WHERE p.id = product_images.product_id
       AND p.is_available = true
       AND p.is_deleted = false
       AND r.status = 'ACTIVE'
       AND r.deleted_at IS NULL
  ));

DROP POLICY IF EXISTS reviews_authenticated_public_read ON public.reviews;
CREATE POLICY reviews_authenticated_public_read
  ON public.reviews FOR SELECT TO authenticated
  USING (true);

DROP POLICY IF EXISTS restaurant_staff_scoped_read ON public.restaurant_staff;
CREATE POLICY restaurant_staff_scoped_read
  ON public.restaurant_staff FOR SELECT TO authenticated
  USING (
    user_id = (SELECT private.current_app_user_id())
    OR EXISTS (
      SELECT 1 FROM public.restaurants r
       WHERE r.id = restaurant_staff.restaurant_id
         AND r.owner_user_id = (SELECT private.current_app_user_id())
    )
    OR (SELECT private.is_admin())
  );

DROP POLICY IF EXISTS commission_settings_admin_read ON public.commission_settings;
CREATE POLICY commission_settings_admin_read
  ON public.commission_settings FOR SELECT TO authenticated
  USING ((SELECT private.is_admin()));

DROP POLICY IF EXISTS commission_history_admin_read ON public.commission_history;
CREATE POLICY commission_history_admin_read
  ON public.commission_history FOR SELECT TO authenticated
  USING ((SELECT private.is_admin()));

DROP POLICY IF EXISTS financial_ledger_admin_read ON public.financial_ledger;
CREATE POLICY financial_ledger_admin_read
  ON public.financial_ledger FOR SELECT TO authenticated
  USING ((SELECT private.is_admin()));

DROP POLICY IF EXISTS audit_logs_admin_read ON public.audit_logs;
CREATE POLICY audit_logs_admin_read
  ON public.audit_logs FOR SELECT TO authenticated
  USING ((SELECT private.is_admin()));

DROP POLICY IF EXISTS platform_settings_admin_read ON public.platform_settings;
CREATE POLICY platform_settings_admin_read
  ON public.platform_settings FOR SELECT TO authenticated
  USING ((SELECT private.is_admin()));

DROP POLICY IF EXISTS roles_authenticated_read ON public.roles;
CREATE POLICY roles_authenticated_read
  ON public.roles FOR SELECT TO authenticated
  USING (true);

DROP POLICY IF EXISTS permissions_admin_read ON public.permissions;
CREATE POLICY permissions_admin_read
  ON public.permissions FOR SELECT TO authenticated
  USING ((SELECT private.is_admin()));

GRANT SELECT ON public.service_zones, public.categories, public.products,
  public.product_options, public.product_images, public.reviews,
  public.restaurant_staff, public.roles TO authenticated;

GRANT SELECT ON public.commission_settings, public.commission_history,
  public.financial_ledger, public.audit_logs, public.platform_settings,
  public.permissions TO authenticated;
