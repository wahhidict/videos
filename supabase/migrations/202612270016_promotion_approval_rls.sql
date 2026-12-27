-- Promotion lifecycle: restaurants submit for approval; only approved offers
-- are visible publicly. Admin approval remains server-side only.
DROP POLICY IF EXISTS promotions_public_read ON public.promotions;
CREATE POLICY promotions_public_read ON public.promotions
FOR SELECT TO anon
USING (status = 'APPROVED' AND starts_at <= now() AND ends_at >= now()
  AND EXISTS (
    SELECT 1 FROM public.restaurants r WHERE r.id = promotions.restaurant_id
      AND r.status = 'ACTIVE' AND r.deleted_at IS NULL
  ));

DROP POLICY IF EXISTS promotions_tenant_manage ON public.promotions;
CREATE POLICY promotions_tenant_insert ON public.promotions
FOR INSERT TO authenticated
WITH CHECK (
  private.is_restaurant_member(restaurant_id)
  AND created_by_user_id = (SELECT private.current_app_user_id())
  AND status IN ('DRAFT','PENDING_APPROVAL')
);

CREATE POLICY promotions_tenant_update ON public.promotions
FOR UPDATE TO authenticated
USING (
  private.is_restaurant_member(restaurant_id)
  AND created_by_user_id = (SELECT private.current_app_user_id())
)
WITH CHECK (
  private.is_restaurant_member(restaurant_id)
  AND created_by_user_id = (SELECT private.current_app_user_id())
  AND status IN ('DRAFT','PENDING_APPROVAL')
);

CREATE POLICY promotions_admin_all ON public.promotions
FOR ALL TO authenticated
USING ((SELECT private.is_admin()))
WITH CHECK ((SELECT private.is_admin()));
