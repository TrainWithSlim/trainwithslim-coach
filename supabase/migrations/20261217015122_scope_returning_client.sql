create or replace function public.link_client_by_email(p_user_id uuid, p_email text)
 returns integer
 language plpgsql
 security definer
 set search_path to pg_catalog, public, pg_temp
as $function$
declare
  existing public.profiles%rowtype;
  v_linked int;
  v_tenant uuid;
begin
  if p_email is null or p_user_id is null then return 0; end if;
  -- A retained client profile anchors re-enrollment to its original roster.
  select * into existing from public.profiles where user_id=p_user_id for share;
  if found and (existing.role is distinct from 'client' or existing.tenant_id is null) then
    return 0;
  end if;
  if exists (select 1 from public.clients where client_user_id = p_user_id) then
    return 0;
  end if;

  update public.clients c
     set client_user_id    = p_user_id,
         status            = case when c.status = 'invited' then 'active'::client_status else c.status end,
         updated_at        = now()
   where c.client_user_id is null and c.id = (
     select id from public.clients
      where client_user_id is null and lower(email) = lower(p_email)
        and status <> 'archived'
        and (existing.user_id is null or tenant_id=existing.tenant_id)
      order by joined_at asc, id limit 1 for update
   );
  get diagnostics v_linked = row_count;

  if v_linked > 0 and not exists (select 1 from public.profiles where user_id = p_user_id) then
    select tenant_id into v_tenant
      from public.clients where client_user_id = p_user_id limit 1;
    insert into public.profiles (user_id, role, tenant_id)
    values (p_user_id, 'client', v_tenant)
    on conflict (user_id) do nothing;
  end if;
  return v_linked;
end;
$function$;
