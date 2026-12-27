-- WASEL Storage ownership model.
-- Path conventions:
-- wasel-menu-images:       <restaurant_id>/<product_id>/<uuid>.<ext>
-- wasel-restaurant-assets: <restaurant_id>/<uuid>.<ext>
-- wasel-user-attachments:  <app_user_id>/<category>/<uuid>.<ext>
-- All application buckets remain PRIVATE; clients use signed URLs.

DROP POLICY IF EXISTS wasel_menu_images_public_read ON storage.objects;
CREATE POLICY wasel_menu_images_public_read
  ON storage.objects FOR SELECT TO anon, authenticated
  USING (
    bucket_id = 'wasel-menu-images'
    AND cardinality(storage.foldername(name)) >= 2
    AND (storage.foldername(name))[1] ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
    AND (storage.foldername(name))[2] ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
    AND EXISTS (
      SELECT 1 FROM public.products p
      JOIN public.restaurants r ON r.id = p.restaurant_id
      WHERE p.id = ((storage.foldername(name))[2])::uuid
        AND p.restaurant_id = ((storage.foldername(name))[1])::uuid
        AND p.is_available = true AND p.is_deleted = false
        AND r.status = 'ACTIVE' AND r.deleted_at IS NULL
    )
  );

DROP POLICY IF EXISTS wasel_menu_images_owner_insert ON storage.objects;
CREATE POLICY wasel_menu_images_owner_insert
  ON storage.objects FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'wasel-menu-images'
    AND cardinality(storage.foldername(name)) >= 2
    AND (storage.foldername(name))[1] ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
    AND (storage.foldername(name))[2] ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
    AND (
      private.is_admin()
      OR private.is_restaurant_owner(((storage.foldername(name))[1])::uuid)
      OR EXISTS (
        SELECT 1 FROM public.restaurant_staff s
        WHERE s.restaurant_id = ((storage.foldername(name))[1])::uuid
          AND s.user_id = private.current_app_user_id()
          AND s.is_active = true
          AND s.permissions_json @> '["MENU_MANAGE"]'::jsonb
      )
    )
    AND EXISTS (
      SELECT 1 FROM public.products p
      WHERE p.id = ((storage.foldername(name))[2])::uuid
        AND p.restaurant_id = ((storage.foldername(name))[1])::uuid
    )
  );

DROP POLICY IF EXISTS wasel_menu_images_owner_update ON storage.objects;
CREATE POLICY wasel_menu_images_owner_update
  ON storage.objects FOR UPDATE TO authenticated
  USING (
    bucket_id = 'wasel-menu-images'
    AND cardinality(storage.foldername(name)) >= 2
    AND (storage.foldername(name))[1] ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
    AND (
      private.is_admin()
      OR private.is_restaurant_owner(((storage.foldername(name))[1])::uuid)
      OR EXISTS (
        SELECT 1 FROM public.restaurant_staff s
        WHERE s.restaurant_id = ((storage.foldername(name))[1])::uuid
          AND s.user_id = private.current_app_user_id()
          AND s.is_active = true
          AND s.permissions_json @> '["MENU_MANAGE"]'::jsonb
      )
    )
  )
  WITH CHECK (
    bucket_id = 'wasel-menu-images'
    AND cardinality(storage.foldername(name)) >= 2
    AND (storage.foldername(name))[1] ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
    AND (storage.foldername(name))[2] ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
    AND (
      private.is_admin()
      OR private.is_restaurant_owner(((storage.foldername(name))[1])::uuid)
      OR EXISTS (
        SELECT 1 FROM public.restaurant_staff s
        WHERE s.restaurant_id = ((storage.foldername(name))[1])::uuid
          AND s.user_id = private.current_app_user_id()
          AND s.is_active = true
          AND s.permissions_json @> '["MENU_MANAGE"]'::jsonb
      )
    )
    AND EXISTS (
      SELECT 1 FROM public.products p
      WHERE p.id = ((storage.foldername(name))[2])::uuid
        AND p.restaurant_id = ((storage.foldername(name))[1])::uuid
    )
  );

DROP POLICY IF EXISTS wasel_menu_images_owner_delete ON storage.objects;
CREATE POLICY wasel_menu_images_owner_delete
  ON storage.objects FOR DELETE TO authenticated
  USING (
    bucket_id = 'wasel-menu-images'
    AND cardinality(storage.foldername(name)) >= 2
    AND (storage.foldername(name))[1] ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
    AND (
      private.is_admin()
      OR private.is_restaurant_owner(((storage.foldername(name))[1])::uuid)
      OR EXISTS (
        SELECT 1 FROM public.restaurant_staff s
        WHERE s.restaurant_id = ((storage.foldername(name))[1])::uuid
          AND s.user_id = private.current_app_user_id()
          AND s.is_active = true
          AND s.permissions_json @> '["MENU_MANAGE"]'::jsonb
      )
    )
  );

DROP POLICY IF EXISTS wasel_restaurant_assets_public_read ON storage.objects;
CREATE POLICY wasel_restaurant_assets_public_read
  ON storage.objects FOR SELECT TO anon, authenticated
  USING (
    bucket_id = 'wasel-restaurant-assets'
    AND (storage.foldername(name))[1] ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
    AND EXISTS (
      SELECT 1 FROM public.restaurants r
      WHERE r.id = ((storage.foldername(name))[1])::uuid
        AND r.status = 'ACTIVE' AND r.deleted_at IS NULL
    )
  );

DROP POLICY IF EXISTS wasel_restaurant_assets_owner_insert ON storage.objects;
CREATE POLICY wasel_restaurant_assets_owner_insert
  ON storage.objects FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'wasel-restaurant-assets'
    AND (storage.foldername(name))[1] ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
    AND (private.is_admin() OR private.is_restaurant_owner(((storage.foldername(name))[1])::uuid))
  );

DROP POLICY IF EXISTS wasel_restaurant_assets_owner_update ON storage.objects;
CREATE POLICY wasel_restaurant_assets_owner_update
  ON storage.objects FOR UPDATE TO authenticated
  USING (
    bucket_id = 'wasel-restaurant-assets'
    AND (storage.foldername(name))[1] ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
    AND (private.is_admin() OR private.is_restaurant_owner(((storage.foldername(name))[1])::uuid))
  )
  WITH CHECK (
    bucket_id = 'wasel-restaurant-assets'
    AND (storage.foldername(name))[1] ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
    AND (private.is_admin() OR private.is_restaurant_owner(((storage.foldername(name))[1])::uuid))
  );

DROP POLICY IF EXISTS wasel_restaurant_assets_owner_delete ON storage.objects;
CREATE POLICY wasel_restaurant_assets_owner_delete
  ON storage.objects FOR DELETE TO authenticated
  USING (
    bucket_id = 'wasel-restaurant-assets'
    AND (storage.foldername(name))[1] ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
    AND (private.is_admin() OR private.is_restaurant_owner(((storage.foldername(name))[1])::uuid))
  );

DROP POLICY IF EXISTS wasel_user_attachments_owner_read ON storage.objects;
CREATE POLICY wasel_user_attachments_owner_read
  ON storage.objects FOR SELECT TO authenticated
  USING (
    bucket_id = 'wasel-user-attachments'
    AND (storage.foldername(name))[1] ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
    AND (
      ((storage.foldername(name))[1])::uuid = private.current_app_user_id()
      OR private.is_admin()
    )
  );

DROP POLICY IF EXISTS wasel_user_attachments_owner_insert ON storage.objects;
CREATE POLICY wasel_user_attachments_owner_insert
  ON storage.objects FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'wasel-user-attachments'
    AND cardinality(storage.foldername(name)) >= 2
    AND (storage.foldername(name))[1] ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
    AND ((storage.foldername(name))[1])::uuid = private.current_app_user_id()
    AND (storage.foldername(name))[2] IN ('profile','topups','verification','support')
  );

DROP POLICY IF EXISTS wasel_user_attachments_owner_delete ON storage.objects;
CREATE POLICY wasel_user_attachments_owner_delete
  ON storage.objects FOR DELETE TO authenticated
  USING (
    bucket_id = 'wasel-user-attachments'
    AND (storage.foldername(name))[1] ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
    AND ((storage.foldername(name))[1])::uuid = private.current_app_user_id()
    AND (storage.foldername(name))[2] IN ('profile','topups','verification','support')
  );
