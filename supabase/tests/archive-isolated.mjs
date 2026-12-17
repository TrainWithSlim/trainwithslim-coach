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
const before=await snapshot();
const reuse=`insert into clients values(${id(14)},${id(1)},'New','A@example.invalid','invited')`;
await assert.rejects(sql(reuse),{code:'23505'});
await assert.rejects(sql(`delete from clients where id=${id(11)}`),{code:'23503'});
await sql('set role anon');
await assert.rejects(call(),{code:'42501'});
await sql("reset role;update profiles set role='client';set role authenticated");
await assert.rejects(call(),{code:'42501'});
await sql("reset role;update profiles set role='coach';set role authenticated");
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
await sql(reuse);
await db.close();
console.log('PASS: retained links, scope, rollback, shared references, repeat delete, unrelated rows and email reuse');
