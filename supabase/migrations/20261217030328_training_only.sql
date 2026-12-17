create or replace function public.publish_program_draft(p_draft_id uuid)
 returns uuid
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare
  d public.program_drafts%rowtype;
  cli public.clients%rowtype;
  new_program_id uuid;
  v_meal_plan jsonb;
  v_live_name text;
begin
  select * into d from public.program_drafts where id = p_draft_id;
  if not found then raise exception 'draft % not found', p_draft_id; end if;
  if d.status = 'published' and d.published_program_id is not null then
    return d.published_program_id;  -- idempotent
  end if;
  if jsonb_array_length(coalesce(d.training->'days','[]'::jsonb)) = 0 then
    raise exception 'refusing to publish an empty training plan (draft %)', p_draft_id;
  end if;

  -- A coach-built program that is live for this client is never replaced as a side effect.
  select p.name into v_live_name
    from public.assignments a
    join public.programs p on p.id = a.program_id
   where a.client_id = d.client_id and a.active and p.source_draft_id is null
   order by a.assigned_at desc
   limit 1;
  if v_live_name is not null then
    raise exception 'This client already has a live program you built ("%"). Approving this draft would replace it. To use the generated plan instead, unassign or archive your program in Programs first, then approve.', v_live_name
      using errcode = 'P0001', hint = 'live_coach_program';
  end if;

  select * into cli from public.clients where id = d.client_id for update;

  -- A hold marker is not a nutrition plan. Never let one reach a live program.
  v_meal_plan := case
    when cli.nutrition_declined_at is not null then null
    when jsonb_typeof(d.meal_plan) = 'object'
     and (d.meal_plan ? 'held_for_medical_review' or d.meal_plan ? 'held_for_missing_metrics')
    then null
    else d.meal_plan
  end;

  insert into public.programs (tenant_id, name, structure, meal_plan, source_draft_id, is_default)
  values (d.tenant_id,
          'Plan — ' || coalesce(cli.display_name,'Client') || ' — ' || to_char(now(),'YYYY-MM-DD'),
          d.training, v_meal_plan, d.id, false)
  returning id into new_program_id;

  -- one active assignment per client
  update public.assignments set active = false, updated_at = now()
    where client_id = d.client_id and active = true;
  insert into public.assignments (tenant_id, client_id, program_id, active)
  values (d.tenant_id, d.client_id, new_program_id, true);

  update public.program_drafts
    set status = 'published', published_program_id = new_program_id,
        decided_at = coalesce(decided_at, now())
    where id = d.id;

  update public.clients set status = 'active', updated_at = now()
    where id = d.client_id and status <> 'active';

  return new_program_id;
end;
$function$;

create or replace function public.release_client(p_client_id uuid, p_no_nutrition boolean default false)
returns jsonb
language plpgsql security definer
set search_path = public as $fn$
declare
  cli          public.clients%rowtype;
  chk          jsonb;
  v_draft_id   uuid;
  v_program_id uuid;
  v_program    jsonb;
  v_nutrition  jsonb;
  v_plan_id    uuid;
  v_token      text;
  v_expires    timestamptz;
begin
  -- release_checklist() carries the role + tenant checks; a refusal there is a refusal here.
  chk := public.release_checklist(p_client_id);
  -- Serialise concurrent releases of the same client: the second waits, then re-reads.
  select * into cli from public.clients where id = p_client_id for update;
  chk := public.release_checklist(p_client_id);
  if public.tenant_is_suspended(cli.tenant_id) then
    raise exception 'This app is paused: its hosting subscription has lapsed. Existing data stays readable, but new changes are unavailable until it is reactivated.'
      using errcode = '42501';
  end if;

  -- Checklist, first missing item named. p_no_nutrition satisfies item 2 only when nothing
  -- else does; it never overrides a plan that exists.
  if not (chk->'program'->>'ok')::boolean then
    raise exception 'release refused: %', chk->'program'->>'detail' using errcode = 'P0001', hint = 'program';
  end if;
  -- The D6 tick only stands in for NOTHING. An empty draft is a draft to fix, not a decline.
  if not (chk->'nutrition'->>'ok')::boolean and not (p_no_nutrition and chk->'nutrition'->>'state' = 'none') then
    raise exception 'release refused: %', chk->'nutrition'->>'detail' using errcode = 'P0001', hint = 'nutrition';
  end if;
  if not (chk->'email'->>'ok')::boolean then
    raise exception 'release refused: %', chk->'email'->>'detail' using errcode = 'P0001', hint = 'email';
  end if;
  if not (chk->'health'->>'ok')::boolean then
    raise exception 'release refused: %', chk->'health'->>'detail' using errcode = 'P0001', hint = 'health';
  end if;

  -- Save before publishing in the same transaction, including for older clients.
  if p_no_nutrition and chk->'nutrition'->>'state' = 'none' then
    update public.clients set nutrition_declined_at = now(), updated_at = now() where id = cli.id;
  end if;
  -- 1. program: publish through the existing path, or leave a live assignment alone.
  if chk->'program'->>'state' = 'live' then
    select a.program_id into v_program_id from public.assignments a where a.client_id = cli.id and a.active limit 1;
    v_program := jsonb_build_object('action', 'already_live', 'program_id', v_program_id);
  else
    v_draft_id := (chk->'program'->>'draft_id')::uuid;
    update public.program_drafts
       set status = 'approved', decided_at = coalesce(decided_at, now()), decided_by = coalesce(decided_by, auth.uid()),
           decision_note = coalesce(decision_note, 'released via release_client')
     where id = v_draft_id and status = 'draft';
    v_program_id := public.publish_program_draft(v_draft_id);
    v_program := jsonb_build_object('action', 'published', 'program_id', v_program_id, 'draft_id', v_draft_id);
  end if;

  -- 2. nutrition
  if chk->'nutrition'->>'state' in ('assigned', 'declined') then
    v_nutrition := jsonb_build_object('action', 'already_' || (chk->'nutrition'->>'state'));
  elsif chk->'nutrition'->>'state' = 'draft' then
    v_plan_id := (chk->'nutrition'->>'plan_id')::uuid;
    if chk->'nutrition'->>'source' = 'structured' then
      -- releaseStructuredPlan(): two columns, status-guarded, never nulls an assigned_at.
      update public.client_meal_plans set status = 'assigned', assigned_at = now(), updated_at = now()
       where id = v_plan_id and status = 'draft';
    else
      -- releaseMealPlan(): the legacy table, same two-column write.
      update public.meal_plans set status = 'assigned', assigned_at = now(), updated_at = now()
       where id = v_plan_id and assigned_at is null;
    end if;
    if not found then raise exception 'release: nutrition plan % was not in draft state', v_plan_id; end if;
    v_nutrition := jsonb_build_object('action', 'assigned', 'plan_id', v_plan_id, 'source', chk->'nutrition'->>'source');
  else
    -- Recorded before publishing.

    v_nutrition := jsonb_build_object('action', 'declined');
  end if;

  -- 3. invite token (client-invite's minting; the SPA calls that function next for the auth account).
  v_token := replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');
  v_expires := now() + interval '14 days';
  update public.clients
     set invite_token = v_token, invite_expires_at = v_expires, updated_at = now()
   where id = cli.id;

  return jsonb_build_object(
    'status', 'released',
    'client_id', cli.id,
    'program', v_program,
    'nutrition', v_nutrition,
    'invite', jsonb_build_object('token_minted', true, 'expires_at', v_expires,
                                 'claim_path', '/claim?token=' || v_token,
                                 'already_claimed', cli.client_user_id is not null),
    'needs_account', cli.client_user_id is null,
    'email', cli.email);
end $fn$;

-- Save the coach's choice independently of release so Home also respects it.
create or replace function public.set_training_only(p_client_id uuid, p_enabled boolean)
returns jsonb language plpgsql security definer set search_path = public as $body$
declare
  chk jsonb;
  tenant uuid;
begin
  perform public.release_checklist(p_client_id); -- existing coach and tenant checks
  select tenant_id into strict tenant from public.clients where id=p_client_id for update;
  chk := public.release_checklist(p_client_id);
  if public.tenant_is_suspended(tenant) or p_enabled is null
     or coalesce(chk->'nutrition'->>'state','') not in ('none','declined')
     or chk->'program'->>'state' = 'live' then
    raise exception 'Cannot change training only. Refresh and check the existing plans.';
  end if;
  update public.clients set nutrition_declined_at =
    case when p_enabled then coalesce(nutrition_declined_at, now()) end,
    updated_at=now() where id=p_client_id;
  return public.release_checklist(p_client_id);
end $body$;
revoke all on function public.set_training_only(uuid,boolean) from public, anon;
grant execute on function public.set_training_only(uuid,boolean) to authenticated;
