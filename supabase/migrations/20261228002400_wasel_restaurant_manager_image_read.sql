DROP POLICY IF EXISTS product_images_restaurant_manager_read ON public.product_images;
CREATE POLICY product_images_restaurant_manager_read
ON public.product_images FOR SELECT TO authenticated
USING (
  EXISTS (
    SELECT 1 FROM public.products p
    WHERE p.id = product_images.product_id
      AND private.can_manage_restaurant_menu(p.restaurant_id)
  )
);
