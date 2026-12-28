
DROP POLICY IF EXISTS restaurants_owner_update ON public.restaurants;

CREATE OR REPLACE FUNCTION public.wasel_update_restaurant_profile(
  p_restaurant_id uuid,
  p_name_ar text,
  p_description_ar text,
  p_address_text text,
  p_logo_path text,
  p_cover_path text,
  p_working_hours jsonb,
  p_holiday_notes text,
  p_min_order_amount numeric,
  p_delivery_fee numeric,
  p_delivery_fee_paid_by text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, auth, extensions
AS $function$
DECLARE
  v_actor uuid := private.current_app_user_id();
  v_restaurant public.restaurants%ROWTYPE;
  v_is_admin boolean := private.is_admin();
BEGIN
  IF auth.uid() IS NULL OR v_actor IS NULL
     OR NOT (v_is_admin OR private.has_role('RESTAURANT_OWNER')) THEN
    RAISE EXCEPTION 'RESTAURANT_OWNER_OR_ADMIN_REQUIRED' USING ERRCODE='42501';
  END IF;

  IF p_restaurant_id IS NULL
     OR p_name_ar IS NULL OR length(btrim(p_name_ar))<2 OR length(p_name_ar)>160
     OR p_description_ar IS NULL OR length(p_description_ar)>2000
     OR p_address_text IS NULL OR length(btrim(p_address_text))<3 OR length(p_address_text)>500
     OR p_working_hours IS NULL OR jsonb_typeof(p_working_hours)<>'object'
     OR (p_working_hours->>'open') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
     OR (p_working_hours->>'close') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
     OR p_min_order_amount IS NULL OR p_min_order_amount<0 OR p_min_order_amount>1000000000
     OR p_delivery_fee IS NULL OR p_delivery_fee<0 OR p_delivery_fee>1000000000
     OR p_delivery_fee_paid_by IS NULL
     OR p_delivery_fee_paid_by NOT IN ('CUSTOMER','RESTAURANT')
     OR (p_holiday_notes IS NOT NULL AND length(p_holiday_notes)>500) THEN
    RAISE EXCEPTION 'INVALID_RESTAURANT_PROFILE' USING ERRCODE='22023';
  END IF;

  SELECT * INTO v_restaurant
    FROM public.restaurants
   WHERE id=p_restaurant_id AND deleted_at IS NULL
   FOR UPDATE;

  IF v_restaurant.id IS NULL THEN
    RAISE EXCEPTION 'RESTAURANT_NOT_FOUND' USING ERRCODE='P0002';
  END IF;
  IF NOT v_is_admin AND v_restaurant.owner_user_id<>v_actor THEN
    RAISE EXCEPTION 'RESTAURANT_OWNER_REQUIRED' USING ERRCODE='42501';
  END IF;

  IF p_logo_path IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM storage.objects o
     WHERE o.bucket_id='wasel-restaurant-assets'
       AND o.name=p_logo_path
       AND (storage.foldername(o.name))[1]=p_restaurant_id::text
  ) THEN
    RAISE EXCEPTION 'RESTAURANT_LOGO_NOT_UPLOADED' USING ERRCODE='22023';
  END IF;
  IF p_cover_path IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM storage.objects o
     WHERE o.bucket_id='wasel-restaurant-assets'
       AND o.name=p_cover_path
       AND (storage.foldername(o.name))[1]=p_restaurant_id::text
  ) THEN
    RAISE EXCEPTION 'RESTAURANT_COVER_NOT_UPLOADED' USING ERRCODE='22023';
  END IF;

  UPDATE public.restaurants
     SET name_ar=btrim(p_name_ar),
         description_ar=btrim(p_description_ar),
         address_text=btrim(p_address_text),
         logo_url=p_logo_path,
         cover_image_url=p_cover_path,
         working_hours_json=p_working_hours,
         holiday_notes=NULLIF(btrim(COALESCE(p_holiday_notes,'')),''),
         min_order_amount=p_min_order_amount,
         delivery_fee=p_delivery_fee,
         delivery_fee_paid_by=p_delivery_fee_paid_by
   WHERE id=p_restaurant_id;

  RETURN jsonb_build_object('restaurantId',p_restaurant_id,'updated',true);
END
$function$;

REVOKE ALL ON FUNCTION public.wasel_update_restaurant_profile(uuid,text,text,text,text,text,jsonb,text,numeric,numeric,text)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.wasel_update_restaurant_profile(uuid,text,text,text,text,text,jsonb,text,numeric,numeric,text)
  TO authenticated;
