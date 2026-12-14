DO $patch$
DECLARE
  target regprocedure := 'public.rm_source_health()'::regprocedure;
  definition text;
BEGIN
  IF (SELECT md5(prosrc) FROM pg_proc WHERE oid = target) = 'eeca8ce204d696792d5b13febd414496' THEN
    RETURN; -- Already applied in the production SQL editor.
  END IF;
  IF (SELECT md5(prosrc) FROM pg_proc WHERE oid = target) IS DISTINCT FROM '8e2965b44611c1e8de857d09ee79b71b'
     OR (SELECT md5(prosrc) FROM pg_proc WHERE pronamespace = 'public'::regnamespace AND proname='rm__classify_source') IS DISTINCT FROM 'dd1aa680123ee1c474c471da80ad4913' THEN
    RAISE EXCEPTION 'Dashboard functions differ from tested versions. No changes applied.';
  END IF;
  definition := pg_get_functiondef(target);
  definition := replace(definition, 'v_v28, v_active > 0, true,', 'v_v28, v_active > 0 and (v_active >= 4 or v_v7 = 0), true,');
  definition := replace(definition, 'v_v28, v_last is not null, v_msg_on,', 'v_v28, v_last is not null and v_v7 = 0, v_msg_on,');
  EXECUTE definition;
  IF (SELECT md5(prosrc) FROM pg_proc WHERE oid = target) IS DISTINCT FROM 'eeca8ce204d696792d5b13febd414496' THEN
    RAISE EXCEPTION 'Verification failed. Change rolled back.';
  END IF;
END
$patch$;

SELECT 'Dashboard fix verified' AS result
FROM pg_proc
WHERE oid = 'public.rm_source_health()'::regprocedure
AND md5(prosrc) = 'eeca8ce204d696792d5b13febd414496';
