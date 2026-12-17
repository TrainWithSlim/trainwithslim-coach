// Isolated PGlite regression test. Requires @electric-sql/pglite. Checklist is stubbed.
import { PGlite } from '@electric-sql/pglite'
import {readFileSync} from 'node:fs'
const db=new PGlite()
try {
await db.exec(`
create role anon; create role authenticated; create schema auth;
create function auth.uid() returns uuid language sql as 'select null::uuid';
create function tenant_is_suspended(uuid) returns boolean language sql as 'select false';
create table clients(id uuid primary key,tenant_id uuid,display_name text,status text,nutrition_declined_at timestamptz,updated_at timestamptz,invite_token text,invite_expires_at timestamptz,client_user_id uuid,email text);
create table assignments(client_id uuid,active boolean,program_id uuid,tenant_id uuid,assigned_at timestamptz,updated_at timestamptz);
create table programs(id uuid default gen_random_uuid(),tenant_id uuid,name text,structure jsonb,meal_plan jsonb,source_draft_id uuid,is_default boolean);
create table program_drafts(id uuid,tenant_id uuid,client_id uuid,status text,training jsonb,meal_plan jsonb,published_program_id uuid,decided_at timestamptz,decided_by uuid,decision_note text);
create function release_checklist(uuid) returns jsonb language sql stable as $$
select jsonb_build_object('nutrition',jsonb_build_object('state',case when nutrition_declined_at is null then 'none' else 'declined' end,'ok',nutrition_declined_at is not null),'program',jsonb_build_object('state','draft','ok',true,'draft_id',id),'email','{"ok":true}'::jsonb,'health','{"ok":true}'::jsonb) from clients where id=$1
$$;
insert into clients(id,tenant_id,status) select md5(i::text)::uuid,gen_random_uuid(),'new' from generate_series(1,4) i;
insert into program_drafts(id,client_id,tenant_id,status,training,meal_plan) select id,id,tenant_id,'draft','{"days":[1]}','{"calories":2000}' from clients;
`)
await db.exec(readFileSync(new URL('../migrations/20261217030328_training_only.sql',import.meta.url),'utf8'))
await db.exec(`
do $$
declare a uuid:=md5('1')::uuid; b uuid:=md5('2')::uuid; c uuid:=md5('3')::uuid;
begin
assert set_training_only(a,true)#>>'{nutrition,state}'='declined';
perform publish_program_draft(a);
perform release_client(b,true);
perform set_training_only(c,true);
perform set_training_only(c,false);
perform publish_program_draft(c);
assert (select count(*)=2 from programs where source_draft_id in(a,b) and meal_plan is null and structure='{"days":[1]}'::jsonb);
assert (select meal_plan='{"calories":2000}'::jsonb from programs where source_draft_id=c);
assert (select count(*)=1 from program_drafts where status='draft');
assert not has_function_privilege('anon','set_training_only(uuid,boolean)','execute');
end $$;
`)
console.log('PASS')
} catch(e){console.log(e.message,e.where);process.exitCode=1}
await db.close()
