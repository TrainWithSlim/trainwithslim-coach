-- REVIEW ONLY. Not a migration; do not run on the live project.
-- Proposed schema, coach RPCs and access restrictions. Validate on isolated database.
-- No tenant is enabled by this script.
create schema if not exists membership_private;

create table public.manual_membership_tenants (
  tenant_id uuid primary key references public.tenants(id) on delete cascade,
  enabled boolean not null default false,
  billing_timezone text not null default 'America/Chicago'
);
create table public.manual_memberships (
  client_id uuid primary key references public.clients(id) on delete cascade,
  starts_on date not null,
  expires_on date not null,
  paused boolean not null default false,
  check (expires_on > starts_on)
);
create table public.manual_membership_payments (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  client_id uuid not null references public.clients(id) on delete cascade,
  reference text not null check (length(reference) between 1 and 100),
  amount_cents integer not null check (amount_cents between 1 and 10000000),
  confirmed_by uuid not null,
  confirmed_at timestamptz not null default now(),
  paid_from date not null,
  expires_on date not null check (expires_on = paid_from + 28),
  unique (tenant_id, reference)
);

-- No browser DML. All payment changes must pass the locking coach RPC.
alter table public.manual_membership_tenants enable row level security;
alter table public.manual_memberships enable row level security;
alter table public.manual_membership_payments enable row level security;
revoke all on public.manual_membership_tenants, public.manual_memberships, public.manual_membership_payments from public, anon, authenticated;

-- Internal assertion: exact active coach, exact tenant. No anonymous/service
-- caller shortcut. Use fully qualified relations and locked search_path.
create function membership_private.coach_tenant(p_client_id uuid)
returns uuid language plpgsql stable security definer
set search_path = pg_catalog, pg_temp as $$
declare tid uuid;
begin
  select p.tenant_id into tid from public.profiles p
    join public.clients c on c.tenant_id=p.tenant_id
    where p.user_id=auth.uid() and p.role='coach' and c.id=p_client_id;
  if tid is null or public.tenant_is_suspended(tid) is not false then
    raise exception 'Active coach access required' using errcode='42501';
  end if;
  return tid;
end $$;
revoke all on function membership_private.coach_tenant(uuid) from public, anon, authenticated;

create function public.membership_status(p_client_id uuid)
returns jsonb language plpgsql stable security definer
set search_path = pg_catalog, pg_temp as $$
declare c public.clients; cfg public.manual_membership_tenants; m public.manual_memberships; today date; state text;
begin
  select * into c from public.clients where id=p_client_id;
  if c.id is null or auth.uid() is null or not exists (
    select 1 from public.profiles p where p.user_id=auth.uid() and p.tenant_id=c.tenant_id
      and (p.role='coach' or (p.role='client' and c.client_user_id=auth.uid()))
  ) then raise exception 'Not authorized' using errcode='42501'; end if;
  select * into cfg from public.manual_membership_tenants where tenant_id=c.tenant_id;
  if cfg.enabled is not true then return jsonb_build_object('enabled',false); end if;
  today := (now() at time zone cfg.billing_timezone)::date;
  select * into m from public.manual_memberships where client_id=c.id;
  state := case
    when c.status::text in ('archived','paused') or m.paused is true then 'paused'
    when m.client_id is null then 'awaiting_payment'
    when m.starts_on>today then 'scheduled'
    when m.expires_on<=today then 'expired'
    when m.expires_on-today<=7 then 'renewal_due'
    else 'active' end;
  return jsonb_build_object('enabled',true,'status',state,'starts_on',m.starts_on,'expires_on',m.expires_on,
    'today',today,'paused',coalesce(m.paused,false),'days_remaining',greatest(0,coalesce(m.expires_on-greatest(today,m.starts_on),0)));
end $$;

create function public.confirm_manual_membership_payment(p_client_id uuid,p_start date,p_reference text,p_amount_cents integer)
returns jsonb language plpgsql security definer
set search_path = pg_catalog, pg_temp as $$
declare tid uuid; cfg public.manual_membership_tenants; m public.manual_memberships; today date; paid_from date; new_expiry date; coverage_start date; payment_ref text;
begin
  tid := membership_private.coach_tenant(p_client_id);
  perform 1 from public.clients where id=p_client_id and tenant_id=tid and status::text<>'archived' for update;
  if not found then raise exception 'Client unavailable'; end if;
  select * into cfg from public.manual_membership_tenants where tenant_id=tid and enabled for share;
  if not found then raise exception 'Manual memberships not enabled'; end if;
  today := (now() at time zone cfg.billing_timezone)::date;
  payment_ref := upper(btrim(p_reference));
  if payment_ref is null or length(payment_ref) not between 1 and 100 or p_amount_cents is null or p_amount_cents not between 1 and 10000000 then
    raise exception 'Enter a valid payment reference and amount';
  end if;
  select * into m from public.manual_memberships where client_id=p_client_id;
  if m.expires_on>today then
    coverage_start := m.starts_on; paid_from := m.expires_on;
  else
    if p_start is null or p_start<today then raise exception 'Choose a current or future start date'; end if;
    coverage_start := p_start; paid_from := p_start;
  end if;
  new_expiry := paid_from+28;
  insert into public.manual_membership_payments(tenant_id,client_id,reference,amount_cents,confirmed_by,paid_from,expires_on)
    values(tid,p_client_id,payment_ref,p_amount_cents,auth.uid(),paid_from,new_expiry);
  insert into public.manual_memberships(client_id,starts_on,expires_on,paused)
    values(p_client_id,coverage_start,new_expiry,false)
    on conflict(client_id) do update set starts_on=excluded.starts_on,expires_on=excluded.expires_on;
  return public.membership_status(p_client_id);
exception when unique_violation then
  raise exception 'Payment already confirmed';
end $$;

create function public.set_manual_membership_paused(p_client_id uuid,p_paused boolean)
returns jsonb language plpgsql security definer
set search_path = pg_catalog, pg_temp as $$
declare tid uuid;
begin
  tid := membership_private.coach_tenant(p_client_id);
  perform 1 from public.clients where id=p_client_id and tenant_id=tid and status::text<>'archived' for update;
  if not found or p_paused is null then raise exception 'Client unavailable'; end if;
  if not exists(select 1 from public.manual_membership_tenants where tenant_id=tid and enabled) then raise exception 'Manual memberships not enabled'; end if;
  update public.manual_memberships set paused=p_paused where client_id=p_client_id;
  if not found then raise exception 'No confirmed membership'; end if;
  return public.membership_status(p_client_id);
end $$;

revoke all on function public.membership_status(uuid) from public, anon, authenticated;
revoke all on function public.confirm_manual_membership_payment(uuid,date,text,integer) from public, anon, authenticated;
revoke all on function public.set_manual_membership_paused(uuid,boolean) from public, anon, authenticated;
grant execute on function public.membership_status(uuid) to authenticated;
grant execute on function public.confirm_manual_membership_payment(uuid,date,text,integer) to authenticated;
grant execute on function public.set_manual_membership_paused(uuid,boolean) to authenticated;


-- The server is authoritative; disabled tenants retain their existing policies.
-- The opt-in row is created separately only after staging validation and approval.
create function membership_private.client_allowed(p_client_id uuid,p_tenant_id uuid)
returns boolean language sql stable security definer
set search_path = pg_catalog, pg_temp as $$
  select coalesce((
    select case when cfg.enabled is not true then true
      else c.status::text not in ('archived','paused')
        and m.client_id is not null and not m.paused
        and m.starts_on <= (now() at time zone cfg.billing_timezone)::date
        and m.expires_on > (now() at time zone cfg.billing_timezone)::date
      end
    from public.clients c
    left join public.manual_membership_tenants cfg on cfg.tenant_id=c.tenant_id
    left join public.manual_memberships m on m.client_id=c.id
    where c.id=p_client_id and c.tenant_id=p_tenant_id
  ),false)
$$;
revoke all on function membership_private.client_allowed(uuid,uuid) from public,anon,authenticated;
create function membership_private.actor_allowed()
returns boolean language sql stable security definer
set search_path = pg_catalog, pg_temp as $$
  -- Use persisted profile identity, not potentially stale JWT role/tenant claims.
  select case when p.role::text='client'
    then membership_private.client_allowed(
      (select c.id from public.clients c where c.client_user_id=a.uid and c.tenant_id=p.tenant_id),
      p.tenant_id)
    when p.role::text='coach' then true
    else not exists(select 1 from public.clients c where c.client_user_id=a.uid)
    end
  from (select auth.uid() as uid) a
  left join public.profiles p on p.user_id=a.uid
$$;
revoke all on function membership_private.actor_allowed() from public,anon,authenticated;
grant usage on schema membership_private to authenticated;
grant execute on function membership_private.actor_allowed() to authenticated;

create function public.manual_membership_service_allowed(p_client_id uuid,p_tenant_id uuid)
returns boolean language sql stable security definer
set search_path = pg_catalog, pg_temp as $$
  select membership_private.client_allowed(p_client_id,p_tenant_id)
$$;
revoke all on function public.manual_membership_service_allowed(uuid,uuid) from public,anon,authenticated;
grant execute on function public.manual_membership_service_allowed(uuid,uuid) to service_role;

create function public.list_manual_membership_payments(p_client_id uuid)
returns jsonb language plpgsql stable security definer
set search_path = pg_catalog,pg_temp as $$
declare tid uuid;
begin
  tid := membership_private.coach_tenant(p_client_id);
  return coalesce((select jsonb_agg(to_jsonb(p) order by p.confirmed_at desc)
    from public.manual_membership_payments p where p.tenant_id=tid and p.client_id=p_client_id),'[]'::jsonb);
end $$;
revoke all on function public.list_manual_membership_payments(uuid) from public,anon,authenticated;
grant execute on function public.list_manual_membership_payments(uuid) to authenticated;

-- Historical labels only: no program structure, future exercises, targets or prescriptions.
create function public.membership_history_labels(p_session_ids uuid[])
returns jsonb language plpgsql stable security definer
set search_path = pg_catalog,pg_temp as $$
declare cid uuid := public.current_client_id(); tid uuid := public.current_tenant_id();
begin
  if cid is null or tid is null or public.current_app_role() is distinct from 'client' or coalesce(cardinality(p_session_ids),0)>20 then
    raise exception 'History access not authorized' using errcode='42501';
  end if;
  return coalesce((
    select jsonb_object_agg(s.id::text,jsonb_build_object('day',d.value->>'label','exercises',
      coalesce((
        select jsonb_object_agg(ex.value->>'exercise_id',ex.value->>'name')
        from jsonb_array_elements(coalesce(d.value->'groups','[]'::jsonb)) g
        cross join lateral jsonb_array_elements(coalesce(g.value->'exercises','[]'::jsonb)) ex
        where exists(select 1 from public.workout_logs l where l.session_id=s.id and l.exercise_id::text=ex.value->>'exercise_id')
      ),'{}'::jsonb)))
    from public.workout_sessions s
    join public.assignments a on a.id=s.assignment_id and a.client_id=cid and a.tenant_id=tid
    join public.programs p on p.id=a.program_id
    cross join lateral jsonb_array_elements(coalesce(p.structure->'days','[]'::jsonb)) d
    where s.client_id=cid and s.tenant_id=tid and s.id=any(p_session_ids) and d.value->>'day_id'=s.day_id::text
  ),'{}'::jsonb);
end $$;
revoke all on function public.membership_history_labels(uuid[]) from public,anon,authenticated;
grant execute on function public.membership_history_labels(uuid[]) to authenticated;

-- Restrictive policies are ANDed with existing permissive tenant/ownership policies.
-- Historical logs/check-ins stay readable; no client data is removed.
create policy membership_paid_read on public.assignments as restrictive for select to authenticated using ((select membership_private.actor_allowed()));
create policy membership_paid_read on public.programs as restrictive for select to authenticated using ((select membership_private.actor_allowed()));
create policy membership_paid_read on public.meal_plans as restrictive for select to authenticated using ((select membership_private.actor_allowed()));
create policy membership_paid_read on public.client_meal_plans as restrictive for select to authenticated using ((select membership_private.actor_allowed()));
create policy membership_paid_read on public.client_meal_plan_slots as restrictive for select to authenticated using ((select membership_private.actor_allowed()));
create policy membership_paid_read on public.client_meal_plan_slot_options as restrictive for select to authenticated using ((select membership_private.actor_allowed()));
create policy membership_paid_read on public.resources as restrictive for select to authenticated using ((select membership_private.actor_allowed()));
create policy membership_paid_read on public.video_assignments as restrictive for select to authenticated using ((select membership_private.actor_allowed()));
create policy membership_paid_read on public.coach_videos as restrictive for select to authenticated using ((select membership_private.actor_allowed()));
create policy membership_paid_read on public.brief_slides as restrictive for select to authenticated using ((select membership_private.actor_allowed()));
create policy membership_paid_read on public.client_checkin_schedule as restrictive for select to authenticated using ((select membership_private.actor_allowed()));
create policy membership_paid_read on public.schedule_adjustments as restrictive for select to authenticated using ((select membership_private.actor_allowed()));
create policy membership_paid_read on public.community_posts as restrictive for select to authenticated using ((select membership_private.actor_allowed()));
create policy membership_paid_read on public.community_comments as restrictive for select to authenticated using ((select membership_private.actor_allowed()));
create policy membership_paid_read on public.community_reactions as restrictive for select to authenticated using ((select membership_private.actor_allowed()));
create policy membership_paid_read on public.client_documents as restrictive for select to authenticated using ((select membership_private.actor_allowed()));
create policy membership_paid_insert on public.workout_sessions as restrictive for insert to authenticated with check ((select membership_private.actor_allowed()));
create policy membership_paid_update on public.workout_sessions as restrictive for update to authenticated using ((select membership_private.actor_allowed())) with check ((select membership_private.actor_allowed()));
create policy membership_paid_delete on public.workout_sessions as restrictive for delete to authenticated using ((select membership_private.actor_allowed()));
create policy membership_paid_insert on public.workout_logs as restrictive for insert to authenticated with check ((select membership_private.actor_allowed()));
create policy membership_paid_update on public.workout_logs as restrictive for update to authenticated using ((select membership_private.actor_allowed())) with check ((select membership_private.actor_allowed()));
create policy membership_paid_delete on public.workout_logs as restrictive for delete to authenticated using ((select membership_private.actor_allowed()));
create policy membership_paid_insert on public.checkins as restrictive for insert to authenticated with check ((select membership_private.actor_allowed()));
create policy membership_paid_update on public.checkins as restrictive for update to authenticated using ((select membership_private.actor_allowed())) with check ((select membership_private.actor_allowed()));
create policy membership_paid_delete on public.checkins as restrictive for delete to authenticated using ((select membership_private.actor_allowed()));
create policy membership_paid_insert on public.messages as restrictive for insert to authenticated with check ((select membership_private.actor_allowed()));
create policy membership_paid_update on public.messages as restrictive for update to authenticated using ((select membership_private.actor_allowed())) with check ((select membership_private.actor_allowed()));
create policy membership_paid_delete on public.messages as restrictive for delete to authenticated using ((select membership_private.actor_allowed()));
create policy membership_paid_insert on public.meal_adherence_logs as restrictive for insert to authenticated with check ((select membership_private.actor_allowed()));
create policy membership_paid_update on public.meal_adherence_logs as restrictive for update to authenticated using ((select membership_private.actor_allowed())) with check ((select membership_private.actor_allowed()));
create policy membership_paid_delete on public.meal_adherence_logs as restrictive for delete to authenticated using ((select membership_private.actor_allowed()));
create policy membership_paid_insert on public.progress_photos as restrictive for insert to authenticated with check ((select membership_private.actor_allowed()));
create policy membership_paid_update on public.progress_photos as restrictive for update to authenticated using ((select membership_private.actor_allowed())) with check ((select membership_private.actor_allowed()));
create policy membership_paid_delete on public.progress_photos as restrictive for delete to authenticated using ((select membership_private.actor_allowed()));
create policy membership_paid_insert on public.progress_weights as restrictive for insert to authenticated with check ((select membership_private.actor_allowed()));
create policy membership_paid_update on public.progress_weights as restrictive for update to authenticated using ((select membership_private.actor_allowed())) with check ((select membership_private.actor_allowed()));
create policy membership_paid_delete on public.progress_weights as restrictive for delete to authenticated using ((select membership_private.actor_allowed()));
create policy membership_paid_insert on public.video_assignment_responses as restrictive for insert to authenticated with check ((select membership_private.actor_allowed()));
create policy membership_paid_update on public.video_assignment_responses as restrictive for update to authenticated using ((select membership_private.actor_allowed())) with check ((select membership_private.actor_allowed()));
create policy membership_paid_delete on public.video_assignment_responses as restrictive for delete to authenticated using ((select membership_private.actor_allowed()));
create policy membership_paid_insert on public.community_comments as restrictive for insert to authenticated with check ((select membership_private.actor_allowed()));
create policy membership_paid_update on public.community_comments as restrictive for update to authenticated using ((select membership_private.actor_allowed())) with check ((select membership_private.actor_allowed()));
create policy membership_paid_delete on public.community_comments as restrictive for delete to authenticated using ((select membership_private.actor_allowed()));
create policy membership_paid_insert on public.community_reactions as restrictive for insert to authenticated with check ((select membership_private.actor_allowed()));
create policy membership_paid_update on public.community_reactions as restrictive for update to authenticated using ((select membership_private.actor_allowed())) with check ((select membership_private.actor_allowed()));
create policy membership_paid_delete on public.community_reactions as restrictive for delete to authenticated using ((select membership_private.actor_allowed()));
create policy membership_paid_insert on public.meals as restrictive for insert to authenticated with check ((select membership_private.actor_allowed()));
create policy membership_paid_update on public.meals as restrictive for update to authenticated using ((select membership_private.actor_allowed())) with check ((select membership_private.actor_allowed()));
create policy membership_paid_delete on public.meals as restrictive for delete to authenticated using ((select membership_private.actor_allowed()));
create policy membership_paid_insert on public.notification_log as restrictive for insert to authenticated with check ((select membership_private.actor_allowed()));
create policy membership_paid_update on public.notification_log as restrictive for update to authenticated using ((select membership_private.actor_allowed())) with check ((select membership_private.actor_allowed()));
create policy membership_paid_delete on public.notification_log as restrictive for delete to authenticated using ((select membership_private.actor_allowed()));
create policy membership_paid_insert on public.connector_tokens as restrictive for insert to authenticated with check ((select membership_private.actor_allowed()));
create policy membership_paid_read on storage.objects as restrictive for select to authenticated using (bucket_id not in ('resources','client-documents') or (select membership_private.actor_allowed()));
create policy membership_paid_insert on storage.objects as restrictive for insert to authenticated with check (bucket_id <> 'progress-photos' or (select membership_private.actor_allowed()));

-- Existing privileged client RPCs otherwise bypass row-level restrictions.
CREATE OR REPLACE FUNCTION public.adjust_my_schedule(p_assignment_id uuid, p_new_order uuid[], p_reason_tag text DEFAULT NULL::text, p_reason_note text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  cid uuid := public.current_client_id();
  tid uuid := public.current_tenant_id();
  a public.assignments%rowtype;
  v_program_days jsonb;
  v_program_ids uuid[];
  v_old_order uuid[];
  v_program_count integer;
  v_new_count integer;
  v_distinct_count integer;
  i integer;
begin
  if cid is null or not membership_private.client_allowed(cid,tid) then
    raise exception 'Coaching membership required' using errcode='42501';
  end if;
  if cid is null then
    raise exception 'not a client';
  end if;

  select * into a from public.assignments where id = p_assignment_id;
  if a.id is null or a.client_id is distinct from cid then
    raise exception 'not your assignment';
  end if;
  if not a.active then
    raise exception 'this assignment is no longer active — adjustments only apply to your current block';
  end if;

  if public.tenant_is_suspended(tid) then
    raise exception 'This app is paused: its hosting subscription has lapsed. Existing data stays readable, but new changes are unavailable until it is reactivated.'
      using errcode = '42501';
  end if;

  select structure -> 'days' into v_program_days
    from public.programs where id = a.program_id;
  if v_program_days is null or jsonb_typeof(v_program_days) is distinct from 'array' then
    raise exception 'program has no days to reorder';
  end if;

  select array_agg((d ->> 'day_id')::uuid order by ord)
    into v_program_ids
    from jsonb_array_elements(v_program_days) with ordinality as t(d, ord);

  v_program_count := coalesce(array_length(v_program_ids, 1), 0);
  if v_program_count = 0 then
    raise exception 'program has no days to reorder';
  end if;
  if a.current_day_index < 0 or a.current_day_index > v_program_count then
    raise exception 'assignment day index is out of range for this program';
  end if;

  -- p_new_order must be an EXACT permutation of the program's day_ids: same
  -- length, no duplicates, every id drawn from the program. (Same length +
  -- all-distinct + all-members-of-a-same-size-set together force a bijection —
  -- no separate "every program id is present" check is needed.)
  v_new_count := coalesce(array_length(p_new_order, 1), 0);
  if v_new_count <> v_program_count then
    raise exception 'pass the full day order: % day(s) exist in this program, % given',
      v_program_count, v_new_count;
  end if;

  select count(distinct x) into v_distinct_count from unnest(p_new_order) as x;
  if v_distinct_count <> v_program_count then
    raise exception 'day order must name each of this program''s days exactly once';
  end if;

  if exists (select 1 from unnest(p_new_order) as x where x <> all (v_program_ids)) then
    raise exception 'day order references a day that is not part of this program''s current days';
  end if;

  -- The CURRENT effective order, re-derived from the database (never trusted from
  -- the caller) — same fallback rule as effectiveDays.js: a stale day_order (the
  -- coach edited the program since the last adjustment) is treated as if it were
  -- never set.
  if a.day_order is not null
     and array_length(a.day_order, 1) = v_program_count
     and (select count(distinct x) from unnest(a.day_order) as x) = v_program_count
     and not exists (select 1 from unnest(a.day_order) as x where x <> all (v_program_ids))
  then
    v_old_order := a.day_order;
  else
    v_old_order := v_program_ids;
  end if;

  -- Past days are immutable (decision 5): every position before current_day_index
  -- must be byte-identical between the current effective order and the requested
  -- one. Postgres arrays are 1-indexed; current_day_index is 0-based, so position
  -- k (0-based) is array index k+1 — the loop below covers indices 1..current_day_index,
  -- i.e. every 0-based position strictly before current_day_index.
  if a.current_day_index > 0 then
    for i in 1..a.current_day_index loop
      if v_old_order[i] is distinct from p_new_order[i] then
        raise exception 'day % has already passed and cannot be rearranged', i;
      end if;
    end loop;
  end if;

  insert into public.schedule_adjustments
    (tenant_id, client_id, assignment_id, old_order, new_order, reason_tag, reason_note)
  values (
    tid, cid, a.id,
    to_jsonb(v_old_order), to_jsonb(p_new_order),
    nullif(btrim(p_reason_tag), ''), nullif(btrim(p_reason_note), '')
  );

  update public.assignments
     set day_order = p_new_order, updated_at = now()
   where id = a.id;
end;
$function$;

CREATE OR REPLACE FUNCTION public.complete_session(p_session_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare cid uuid := public.current_client_id(); tid uuid := public.current_tenant_id(); s public.workout_sessions;
begin
  if cid is null or not membership_private.client_allowed(cid,tid) then
    raise exception 'Coaching membership required' using errcode='42501';
  end if;
  select * into s from public.workout_sessions where id = p_session_id;
  if s.id is null or s.client_id <> cid then raise exception 'not your session'; end if;
  if public.tenant_is_suspended(tid) then
    raise exception 'This app is paused: its hosting subscription has lapsed. Existing data stays readable, but new changes are unavailable until it is reactivated.'
      using errcode = '42501';
  end if;
  update public.workout_sessions set status = 'complete', completed_at = now(), updated_at = now() where id = p_session_id;
  update public.assignments set current_day_index = current_day_index + 1, updated_at = now() where id = s.assignment_id and client_id = cid;
end $function$;

CREATE OR REPLACE FUNCTION public.submit_checkin(p_weight numeric DEFAULT NULL::numeric, p_photo_urls jsonb DEFAULT '[]'::jsonb, p_answers jsonb DEFAULT '{}'::jsonb)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare cid uuid := public.current_client_id(); tid uuid := public.current_tenant_id(); ck uuid; ph jsonb;
begin
  if cid is null or not membership_private.client_allowed(cid,tid) then
    raise exception 'Coaching membership required' using errcode='42501';
  end if;
  if cid is null then raise exception 'not a client'; end if;
  if public.tenant_is_suspended(tid) then
    raise exception 'This app is paused: its hosting subscription has lapsed. Existing data stays readable, but new changes are unavailable until it is reactivated.'
      using errcode = '42501';
  end if;
  insert into public.checkins(tenant_id, client_id, weight, photo_urls, answers) values (tid, cid, p_weight, p_photo_urls, p_answers) returning id into ck;
  if p_weight is not null then
    insert into public.progress_weights(tenant_id, client_id, date, weight, source_checkin_id) values (tid, cid, (now() at time zone 'utc')::date, p_weight, ck);
  end if;
  for ph in select * from jsonb_array_elements(coalesce(p_photo_urls, '[]'::jsonb)) loop
    insert into public.progress_photos(tenant_id, client_id, photo_url, pose_tag, source_checkin_id) values (tid, cid, ph ->> 'url', ph ->> 'pose_tag', ck);
  end loop;
  return ck;
end $function$;

