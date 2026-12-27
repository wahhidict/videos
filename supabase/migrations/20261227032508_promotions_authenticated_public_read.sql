-- Authenticated customers must see approved public promotions too.
DROP POLICY IF EXISTS promotions_authenticated_read ON public.promotions;
CREATE POLICY promotions_authenticated_read
ON public.promotions
FOR SELECT TO authenticated
USING (
  (
    status = 'APPROVED'
    AND starts_at <= now()
    AND ends_at >= now()
    AND EXISTS (
      SELECT 1 FROM public.restaurants r
      WHERE r.id = promotions.restaurant_id
        AND r.status = 'ACTIVE'
        AND r.deleted_at IS NULL
    )
  )
  OR private.is_restaurant_member(restaurant_id)
  OR (SELECT private.is_admin())
);
CREATE INDEX IF NOT EXISTS idx_promotions_public_active_window
ON public.promotions (status, starts_at, ends_at, restaurant_id);
