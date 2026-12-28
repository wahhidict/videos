-- Allow restaurant owners to correct their contact phone before submitting an application.
CREATE OR REPLACE FUNCTION public.wasel_update_my_phone(p_phone text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'private', 'auth'
AS $function$
DECLARE
  v_actor_id uuid := private.current_app_user_id();
  v_digits text := regexp_replace(coalesce(p_phone, ''), '[^0-9]', '', 'g');
  v_previous text;
BEGIN
  IF auth.uid() IS NULL OR v_actor_id IS NULL
     OR NOT private.has_role('RESTAURANT_OWNER') THEN
    RAISE EXCEPTION 'RESTAURANT_OWNER_REQUIRED' USING ERRCODE = '42501';
  END IF;
  IF length(v_digits) < 7 OR length(v_digits) > 15 THEN
    RAISE EXCEPTION 'INVALID_CONTACT_PHONE' USING ERRCODE = '22023';
  END IF;

  SELECT phone INTO v_previous FROM public.users WHERE id = v_actor_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'USER_PROFILE_NOT_FOUND' USING ERRCODE = 'P0002';
  END IF;

  UPDATE public.users SET phone = btrim(p_phone), updated_at = now()
   WHERE id = v_actor_id;

  INSERT INTO public.audit_logs
    (actor_user_id, action_type, entity_type, entity_id, previous_value,
     new_value, reason, request_reference)
  VALUES
    (v_actor_id, 'RESTAURANT_OWNER_PHONE_UPDATED', 'users', v_actor_id::text,
     v_previous, btrim(p_phone), 'تحديث رقم التواصل قبل طلب انضمام المطعم',
     gen_random_uuid()::text);

  RETURN jsonb_build_object('updated', true);
END
$function$;

REVOKE ALL ON FUNCTION public.wasel_update_my_phone(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.wasel_update_my_phone(text) TO authenticated;
