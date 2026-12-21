-- REVIEW ONLY. Not a migration; do not run on the live project.
-- Proposed schema and coach confirmation RPCs. Paid access RLS + privileged
-- endpoint guards must be added and tested before any tenant is enabled.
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
    'today',today,'days_remaining',greatest(0,coalesce(m.expires_on-greatest(today,m.starts_on),0)));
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
-- No tenant is enabled here. Full RLS and privileged endpoint checks required.
