CREATE OR REPLACE FUNCTION private.can_manage_restaurant_menu(p_restaurant_id uuid)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = ''
AS $function$
  SELECT p_restaurant_id IS NOT NULL AND (
    private.is_admin()
    OR private.is_restaurant_owner(p_restaurant_id)
    OR EXISTS (
      SELECT 1 FROM public.restaurant_staff s
      WHERE s.restaurant_id = p_restaurant_id
        AND s.user_id = private.current_app_user_id()
        AND s.is_active = true
        AND s.permissions_json @> '["MENU_MANAGE"]'::jsonb
    )
  )
$function$;

CREATE OR REPLACE FUNCTION private.can_manage_restaurant_promotions(p_restaurant_id uuid)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = ''
AS $function$
  SELECT p_restaurant_id IS NOT NULL AND (
    private.is_admin()
    OR private.is_restaurant_owner(p_restaurant_id)
    OR EXISTS (
      SELECT 1 FROM public.restaurant_staff s
      WHERE s.restaurant_id = p_restaurant_id
        AND s.user_id = private.current_app_user_id()
        AND s.is_active = true
        AND s.permissions_json @> '["PROMOTION_MANAGE"]'::jsonb
    )
  )
$function$;

REVOKE ALL ON FUNCTION private.can_manage_restaurant_menu(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.can_manage_restaurant_menu(uuid) TO authenticated;
REVOKE ALL ON FUNCTION private.can_manage_restaurant_promotions(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.can_manage_restaurant_promotions(uuid) TO authenticated;

DROP POLICY IF EXISTS categories_tenant_manage ON public.categories;
CREATE POLICY categories_tenant_insert ON public.categories FOR INSERT TO authenticated
  WITH CHECK (private.can_manage_restaurant_menu(restaurant_id));
CREATE POLICY categories_tenant_update ON public.categories FOR UPDATE TO authenticated
  USING (private.can_manage_restaurant_menu(restaurant_id))
  WITH CHECK (private.can_manage_restaurant_menu(restaurant_id));
CREATE POLICY categories_tenant_delete ON public.categories FOR DELETE TO authenticated
  USING (private.can_manage_restaurant_menu(restaurant_id));

DROP POLICY IF EXISTS products_tenant_manage ON public.products;
CREATE POLICY products_tenant_insert ON public.products FOR INSERT TO authenticated
  WITH CHECK (private.can_manage_restaurant_menu(restaurant_id));
CREATE POLICY products_tenant_update ON public.products FOR UPDATE TO authenticated
  USING (private.can_manage_restaurant_menu(restaurant_id))
  WITH CHECK (private.can_manage_restaurant_menu(restaurant_id));
CREATE POLICY products_tenant_delete ON public.products FOR DELETE TO authenticated
  USING (private.can_manage_restaurant_menu(restaurant_id));

DROP POLICY IF EXISTS product_options_tenant_manage ON public.product_options;
CREATE POLICY product_options_tenant_insert ON public.product_options FOR INSERT TO authenticated
  WITH CHECK (EXISTS (SELECT 1 FROM public.products p
    WHERE p.id = product_options.product_id AND private.can_manage_restaurant_menu(p.restaurant_id)));
CREATE POLICY product_options_tenant_update ON public.product_options FOR UPDATE TO authenticated
  USING (EXISTS (SELECT 1 FROM public.products p
    WHERE p.id = product_options.product_id AND private.can_manage_restaurant_menu(p.restaurant_id)))
  WITH CHECK (EXISTS (SELECT 1 FROM public.products p
    WHERE p.id = product_options.product_id AND private.can_manage_restaurant_menu(p.restaurant_id)));
CREATE POLICY product_options_tenant_delete ON public.product_options FOR DELETE TO authenticated
  USING (EXISTS (SELECT 1 FROM public.products p
    WHERE p.id = product_options.product_id AND private.can_manage_restaurant_menu(p.restaurant_id)));

DROP POLICY IF EXISTS product_images_tenant_manage ON public.product_images;
CREATE POLICY product_images_tenant_insert ON public.product_images FOR INSERT TO authenticated
  WITH CHECK (EXISTS (SELECT 1 FROM public.products p
    WHERE p.id = product_images.product_id AND private.can_manage_restaurant_menu(p.restaurant_id)));
CREATE POLICY product_images_tenant_update ON public.product_images FOR UPDATE TO authenticated
  USING (EXISTS (SELECT 1 FROM public.products p
    WHERE p.id = product_images.product_id AND private.can_manage_restaurant_menu(p.restaurant_id)))
  WITH CHECK (EXISTS (SELECT 1 FROM public.products p
    WHERE p.id = product_images.product_id AND private.can_manage_restaurant_menu(p.restaurant_id)));
CREATE POLICY product_images_tenant_delete ON public.product_images FOR DELETE TO authenticated
  USING (EXISTS (SELECT 1 FROM public.products p
    WHERE p.id = product_images.product_id AND private.can_manage_restaurant_menu(p.restaurant_id)));

DROP POLICY IF EXISTS promotions_admin_all ON public.promotions;
DROP POLICY IF EXISTS promotions_tenant_insert ON public.promotions;
DROP POLICY IF EXISTS promotions_tenant_update ON public.promotions;
CREATE POLICY promotions_admin_insert ON public.promotions FOR INSERT TO authenticated
  WITH CHECK (private.is_admin());
CREATE POLICY promotions_admin_update ON public.promotions FOR UPDATE TO authenticated
  USING (private.is_admin()) WITH CHECK (private.is_admin());
CREATE POLICY promotions_admin_delete ON public.promotions FOR DELETE TO authenticated
  USING (private.is_admin());
CREATE POLICY promotions_tenant_insert ON public.promotions FOR INSERT TO authenticated
  WITH CHECK (
    private.can_manage_restaurant_promotions(restaurant_id)
    AND created_by_user_id = private.current_app_user_id()
    AND status IN ('DRAFT','PENDING_APPROVAL')
  );
CREATE POLICY promotions_tenant_update ON public.promotions FOR UPDATE TO authenticated
  USING (
    private.can_manage_restaurant_promotions(restaurant_id)
    AND created_by_user_id = private.current_app_user_id()
    AND status IN ('DRAFT','PENDING_APPROVAL')
  )
  WITH CHECK (
    private.can_manage_restaurant_promotions(restaurant_id)
    AND created_by_user_id = private.current_app_user_id()
    AND status IN ('DRAFT','PENDING_APPROVAL')
  );

REVOKE INSERT ON public.topup_requests FROM PUBLIC, anon, authenticated;
DROP POLICY IF EXISTS topup_requests_driver_insert ON public.topup_requests;
REVOKE INSERT, UPDATE, DELETE ON public.driver_locations FROM PUBLIC, anon, authenticated;
DROP POLICY IF EXISTS driver_locations_driver_insert ON public.driver_locations;
DROP POLICY IF EXISTS driver_profiles_self_update ON public.driver_profiles;
REVOKE INSERT, UPDATE, DELETE ON public.driver_profiles FROM PUBLIC, anon, authenticated;
