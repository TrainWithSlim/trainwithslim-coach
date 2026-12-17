// Run with Node and @electric-sql/pglite installed. No remote connection.
import { PGlite } from '@electric-sql/pglite';
import {readFileSync} from 'node:fs';
import assert from 'node:assert/strict';
const db = new PGlite();
const sql = s => db.exec(s);
const id = n => "'00000000-0000-4000-8000-"+String(n).padStart(12,'0')+"'";
const tables = ['intake_forms','intake_submissions','program_drafts','client_allergies','client_dietary_restrictions','community_comments','community_reactions'];
await sql(`
 create role anon; create role authenticated;
 create schema auth;
 create function auth.uid() returns uuid language sql as $$select ${id(7)}::uuid$$;
 create function current_tenant_id() returns uuid language sql as $$select ${id(1)}::uuid$$;
 create function current_app_role() returns text language sql as $$select 'coach'::text$$;
 create function tenant_is_suspended(uuid) returns boolean language sql as $$select false$$;
 create table profiles(user_id uuid primary key,tenant_id uuid,role text);
 insert into profiles values(${id(7)},${id(1)},'coach');
 create table clients(id uuid primary key,tenant_id uuid,display_name text,email text,status text);
 create unique index clients_tenant_email_unique on clients(tenant_id,lower(email)) where email is not null;
 insert into clients values (${id(11)},${id(1)},'Demo','a@example.invalid','archived'),
 (${id(12)},${id(1)},'Demo','b@example.invalid','active'),
 (${id(13)},${id(2)},'Demo','a@example.invalid','archived');
`);
for(const t of tables) {
 const extra=t==='program_drafts'?', intake_id uuid references intake_forms(id)':t.startsWith('client_')?', submission_id uuid references intake_submissions(id) on delete cascade':'';
 await sql(`create table ${t}(id uuid primary key,tenant_id uuid,client_id uuid references clients(id)${extra});
 insert into ${t}(id,tenant_id,client_id) select id,tenant_id,id from clients;`);
}
await sql(`update program_drafts set intake_id=client_id;
 create table client_onboarding(tenant_id uuid,client_id uuid,submission_id uuid,program_draft_id uuid);
 create table health_screen_reviews(tenant_id uuid,client_id uuid,intake_id uuid);
 create table health_screen_attestations(tenant_id uuid,client_id uuid,intake_id uuid);
 create table blocker(client_id uuid references clients(id));
 insert into blocker values(${id(11)});`);
await sql(readFileSync(new URL('../migrations/20261217012416_delete_archived_client.sql',import.meta.url),'utf8'));
const call=(n=11,name='Demo')=>sql(`select delete_archived_client(${id(n)},'${name}')`);
const snapshot=async()=>Promise.all(['clients',...tables].map(async t=>(await db.query('select * from '+t+' order by id')).rows));
await sql(`
 create domain client_status as text;
 create table auth.users(id uuid primary key,email text);
 insert into auth.users values(${id(8)},'a@example.invalid');
 insert into profiles values(${id(8)},${id(1)},'client');
 alter table clients alter column id set default gen_random_uuid(),
 add column client_user_id uuid unique, add column joined_at timestamp default now(),
 add column updated_at timestamp, add column coaching_tier text, add column client_type text,
 add column show_date date, add column show_name text, add column origin text;
 update clients set client_user_id=${id(8)} where id=${id(11)};
`);
const migration = file => readFileSync(new URL('../migrations/'+file,import.meta.url),'utf8');
const create=migration('20260904100000_client_origin_and_system_conversion.sql');
const link=migration('20261112180000_link_by_email_completes_invite.sql');
await sql(create.slice(create.indexOf('create or replace function public.create_coach_client'),create.indexOf('end;\n$$;',create.indexOf('create or replace function public.create_coach_client'))+7));
await sql(link.slice(link.indexOf('create or replace function public.link_client_by_email'),link.indexOf('end;\n$function$;')+15));
await sql(migration('20261217015122_scope_returning_client.sql'));
const before=await snapshot();
const reuse=`insert into clients values(${id(14)},${id(1)},'New','A@example.invalid','invited')`;
await assert.rejects(sql(reuse),{code:'23505'});
await assert.rejects(sql(`delete from clients where id=${id(11)}`),{code:'23503'});
await sql('set role anon');
await assert.rejects(call(),{code:'42501'});
await sql("reset role;update profiles set role='client' where user_id=auth.uid();set role authenticated");
await assert.rejects(call(),{code:'42501'});
await sql("reset role;update profiles set role='coach' where user_id=auth.uid();set role authenticated");
for(const n of [12,13]) await assert.rejects(call(n),/Refresh/);
await assert.rejects(call(11,'Wrong'),/Refresh/);
await assert.rejects(call(),{code:'23503'});
await sql(`reset role;delete from blocker;insert into client_onboarding values(${id(1)},${id(12)},${id(11)},null);set role authenticated`);
await assert.rejects(call(),/Shared history/);
await sql('reset role;delete from client_onboarding');
assert.deepEqual(await snapshot(),before);
await sql('set role authenticated');
await call();
await assert.rejects(call(),/Refresh/);
await sql('reset role');
assert.deepEqual(await snapshot(),before.map(rows=>rows.slice(1)));
assert.equal((await db.query(`select link_client_by_email(${id(8)},'a@example.invalid') as linked`)).rows[0].linked,0);
await sql(`update clients set status='invited' where id=${id(13)}`);
assert.equal((await db.query(`select link_client_by_email(${id(8)},'a@example.invalid') as linked`)).rows[0].linked,0);
const add="select create_coach_client('Returning','  A@Example.invalid ')";
await sql(add);
await assert.rejects(sql(add), /already exists/);
await assert.rejects(sql("select create_coach_client('New','B@example.invalid')"), /already exists/);
const { buildSetupSql } = await import('../../scripts/build-setup-sql.mjs');
const setup=buildSetupSql();
const start=setup.indexOf('CREATE FUNCTION public.claim_my_client()');
await sql(setup.slice(start,setup.indexOf('end;\n$$;',start)+7));
await sql(`alter table auth.users add column email_confirmed_at timestamp;
 create or replace function auth.uid() returns uuid language sql as $$select ${id(8)}::uuid$$;`);
assert.equal((await db.query('select claim_my_client() as linked')).rows[0].linked,0);
await sql('update auth.users set email_confirmed_at=now()');
const result=await db.query('select claim_my_client() as linked');
assert.equal((await db.query('select claim_my_client() as linked')).rows[0].linked,0);
assert.equal(result.rows[0].linked,1);
assert.equal((await db.query(`select count(*)::int as n from clients c join auth.users u on c.client_user_id=u.id join profiles p on p.user_id=u.id and p.tenant_id=c.tenant_id where c.status='active' and c.email=u.email and c.display_name='Returning'`)).rows[0].n,1);
console.log("PASS: real creation and linking routines, retained auth user, duplicate rejection");
assert.equal((await db.query(`select client_user_id from clients where id=${id(13)}`)).rows[0].client_user_id,null);
assert.equal((await db.query(`select link_client_by_email(${id(7)},'b@example.invalid') as linked`)).rows[0].linked,0);
await db.close();
console.log('PASS: retained links, scope, rollback, shared references, repeat delete, unrelated rows and email reuse');
