-- Restaurant promotions remain pending until an administrator approves them.
ALTER TABLE public.promotions
  ADD COLUMN IF NOT EXISTS reviewed_by_user_id uuid REFERENCES public.users(id);
ALTER TABLE public.promotions DROP CONSTRAINT IF EXISTS promotions_status_check;
ALTER TABLE public.promotions
  ADD CONSTRAINT promotions_status_check
  CHECK (status IN ('DRAFT', 'PENDING_APPROVAL', 'APPROVED', 'REJECTED'));

DROP POLICY IF EXISTS promotions_tenant_manage ON public.promotions;
DROP POLICY IF EXISTS promotions_public_read ON public.promotions;
DROP POLICY IF EXISTS promotions_admin_all ON public.promotions;
DROP POLICY IF EXISTS promotions_tenant_insert ON public.promotions;
DROP POLICY IF EXISTS promotions_tenant_update ON public.promotions;

CREATE POLICY promotions_admin_all
ON public.promotions FOR ALL TO authenticated
USING ((SELECT private.is_admin()))
WITH CHECK ((SELECT private.is_admin()));

CREATE POLICY promotions_tenant_insert
ON public.promotions FOR INSERT TO authenticated
WITH CHECK (
  private.is_restaurant_member(restaurant_id)
  AND created_by_user_id = (SELECT private.current_app_user_id())
  AND status IN ('DRAFT', 'PENDING_APPROVAL')
);

CREATE POLICY promotions_tenant_update
ON public.promotions FOR UPDATE TO authenticated
USING (
  private.is_restaurant_member(restaurant_id)
  AND created_by_user_id = (SELECT private.current_app_user_id())
)
WITH CHECK (
  private.is_restaurant_member(restaurant_id)
  AND created_by_user_id = (SELECT private.current_app_user_id())
  AND status IN ('DRAFT', 'PENDING_APPROVAL')
);

CREATE POLICY promotions_public_read
ON public.promotions FOR SELECT TO anon
USING (
  status = 'APPROVED'
  AND starts_at <= now()
  AND ends_at >= now()
  AND EXISTS (
    SELECT 1 FROM public.restaurants r
    WHERE r.id = promotions.restaurant_id
      AND r.status = 'ACTIVE'
      AND r.deleted_at IS NULL
  )
);
