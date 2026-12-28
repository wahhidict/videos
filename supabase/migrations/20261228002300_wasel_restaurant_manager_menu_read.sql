-- Allow restaurant owners and explicitly authorized menu staff to inspect
-- their full catalog (including unavailable products/options) in management UI.
DROP POLICY IF EXISTS categories_restaurant_manager_read ON public.categories;
CREATE POLICY categories_restaurant_manager_read
ON public.categories FOR SELECT TO authenticated
USING (private.can_manage_restaurant_menu(restaurant_id));

DROP POLICY IF EXISTS products_restaurant_manager_read ON public.products;
CREATE POLICY products_restaurant_manager_read
ON public.products FOR SELECT TO authenticated
USING (private.can_manage_restaurant_menu(restaurant_id));

DROP POLICY IF EXISTS product_options_restaurant_manager_read ON public.product_options;
CREATE POLICY product_options_restaurant_manager_read
ON public.product_options FOR SELECT TO authenticated
USING (
  EXISTS (
    SELECT 1 FROM public.products p
    WHERE p.id = product_options.product_id
      AND private.can_manage_restaurant_menu(p.restaurant_id)
  )
);
