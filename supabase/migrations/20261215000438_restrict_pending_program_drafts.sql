ALTER VIEW public.v_pending_program_drafts SET (security_invoker = true);
REVOKE ALL PRIVILEGES ON public.v_pending_program_drafts FROM anon, PUBLIC;
DO $guard$
BEGIN
  IF has_table_privilege('anon','public.v_pending_program_drafts','SELECT')
     OR NOT has_table_privilege('authenticated','public.v_pending_program_drafts','SELECT') THEN
    RAISE EXCEPTION 'Unexpected draft view permissions';
  END IF;
END
$guard$;
