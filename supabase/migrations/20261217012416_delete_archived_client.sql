-- Only the explicit, confirmed archive operation may remove retained rows.
-- Do not broaden normal DELETE cascades or touch auth accounts or shared files.
create function public.delete_archived_client(p_client_id uuid, p_confirm_name text)
returns uuid language plpgsql security definer set search_path = pg_catalog, pg_temp
as $$
declare
  tid uuid;
  removed uuid;
begin
  select p.tenant_id into tid from public.profiles p
    where p.user_id = auth.uid() and p.role = 'coach' for share;
  if tid is null or tid is distinct from public.current_tenant_id()
     or public.current_app_role() is distinct from 'coach'
     or public.tenant_is_suspended(tid) is not false then
    raise exception 'Active coach access required.' using errcode='42501';
  end if;
  perform 1 from public.clients c
    where c.id=p_client_id and c.tenant_id=tid and c.status='archived'
      and nullif(btrim(p_confirm_name),'')=btrim(c.display_name)
    for update;
  if not found then
    raise exception 'Refresh the roster and confirm the archived client name again.';
  end if;

  -- Stop if a submission is shared with a different record. Its dependent
  -- restrictions cascade and onboarding references would otherwise be cleared.
  perform 1 from public.intake_submissions where tenant_id=tid and client_id=p_client_id for update;
  perform 1 from public.program_drafts where tenant_id=tid and client_id=p_client_id for update;
  perform 1 from public.intake_forms where tenant_id=tid and client_id=p_client_id for update;
  if exists (
    select 1 from (
      select tenant_id, client_id, submission_id from public.client_allergies
      union all select tenant_id, client_id, submission_id from public.client_dietary_restrictions
      union all select tenant_id, client_id, submission_id from public.client_onboarding
    ) r join public.intake_submissions s on s.id=r.submission_id
    where s.tenant_id=tid and s.client_id=p_client_id
      and (r.tenant_id,r.client_id) is distinct from (tid,p_client_id)
  ) or exists (
    select 1 from public.client_onboarding o join public.program_drafts d on o.program_draft_id=d.id
    where d.tenant_id=tid and d.client_id=p_client_id
      and (o.tenant_id,o.client_id) is distinct from (tid,p_client_id)
  ) or exists (
    select 1 from (
      select tenant_id,client_id,intake_id from public.health_screen_reviews
      union all select tenant_id,client_id,intake_id from public.health_screen_attestations
    ) r join public.intake_forms f on r.intake_id=f.id
    where f.tenant_id=tid and f.client_id=p_client_id
      and (r.tenant_id,r.client_id) is distinct from (tid,p_client_id)
  ) then
    raise exception 'Shared history needs review. Nothing was deleted.';
  end if;

  delete from public.client_allergies where tenant_id=tid and client_id=p_client_id;
  delete from public.client_dietary_restrictions where tenant_id=tid and client_id=p_client_id;
  delete from public.community_comments where tenant_id=tid and client_id=p_client_id;
  delete from public.community_reactions where tenant_id=tid and client_id=p_client_id;
  delete from public.program_drafts where tenant_id=tid and client_id=p_client_id;
  delete from public.intake_forms where tenant_id=tid and client_id=p_client_id;
  delete from public.intake_submissions where tenant_id=tid and client_id=p_client_id;
  delete from public.clients where tenant_id=tid and id=p_client_id and status='archived'
    returning id into strict removed;
  return removed;
end;
$$;
revoke all on function public.delete_archived_client(uuid,text) from public, anon, authenticated;
grant execute on function public.delete_archived_client(uuid,text) to authenticated;
