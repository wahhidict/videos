CREATE OR REPLACE FUNCTION public.wasel_request_driver_topup(p_amount numeric, p_method text, p_proof_reference text, p_proof_file_url text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'private', 'auth', 'extensions'
AS $function$
DECLARE
  v_actor_id uuid := private.current_app_user_id();
  v_topup_id uuid;
  v_created_at timestamptz;
BEGIN
  IF auth.uid() IS NULL OR v_actor_id IS NULL OR NOT private.has_role('DRIVER') THEN
    RAISE EXCEPTION 'DRIVER_REQUIRED' USING ERRCODE = '42501';
  END IF;
  IF p_amount IS NULL OR p_amount <= 0 OR p_amount > 1000000000
     OR p_method IS NULL OR p_method NOT IN ('CASH_AT_OFFICE','BANK_OR_TRANSFER')
     OR p_proof_reference IS NULL OR length(btrim(p_proof_reference)) < 2
     OR length(p_proof_reference) > 160
     OR (p_proof_file_url IS NOT NULL AND length(p_proof_file_url) > 1024) THEN
    RAISE EXCEPTION 'INVALID_TOPUP_REQUEST' USING ERRCODE = '22023';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.driver_profiles dp
    JOIN public.users u ON u.id = dp.user_id
    WHERE dp.user_id = v_actor_id AND u.is_active AND u.is_verified
  ) THEN
    RAISE EXCEPTION 'DRIVER_NOT_VERIFIED_OR_ACTIVE' USING ERRCODE = '42501';
  END IF;

  IF p_proof_file_url IS NOT NULL AND NOT EXISTS (
    SELECT 1
      FROM storage.objects o
     WHERE o.bucket_id='wasel-user-attachments'
       AND o.name=p_proof_file_url
       AND (storage.foldername(o.name))[1]=v_actor_id::text
       AND (storage.foldername(o.name))[2]='topups'
  ) THEN
    RAISE EXCEPTION 'TOPUP_PROOF_FILE_NOT_OWNED_OR_NOT_UPLOADED' USING ERRCODE='42501';
  END IF;

  INSERT INTO public.topup_requests (driver_id, amount, method, status)
  VALUES (v_actor_id, round(p_amount,2), p_method, 'PENDING')
  RETURNING id, created_at INTO v_topup_id, v_created_at;

  INSERT INTO public.topup_proofs (topup_request_id, proof_reference, proof_file_url)
  VALUES (v_topup_id, btrim(p_proof_reference), NULLIF(btrim(COALESCE(p_proof_file_url,'')), ''));

  RETURN jsonb_build_object(
    'id', v_topup_id,
    'driver_id', v_actor_id,
    'amount', round(p_amount,2),
    'method', p_method,
    'status', 'PENDING',
    'created_at', v_created_at
  );
END
$function$
