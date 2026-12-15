// node scripts/test-test-account-admin-db.mjs   test for 20270130_test_account_admin.sql (throwaway Postgres, live structure, invented people).
// Throwaway Postgres on this computer with the live structure from the newest backup (no rows). All people are invented.
import fs from "fs"; import path from "path"; import {PGlite} from "@electric-sql/pglite"; import { HOME, key, open } from "./backup-lib.mjs"; import { fileURLToPath } from "url";
const S=fileURLToPath(new URL("../supabase/",import.meta.url)), dir=path.join(HOME,"copies"), d=open(fs.readFileSync(path.join(dir,process.env.BACKUP||fs.readdirSync(dir).filter(f=>f.endsWith(".ssb")).sort().pop())),key(path.join(HOME,"keys/open.dpapi")));
const db=new PGlite(), q=async(s,p)=>(await db.query(s,p)).rows, one=async(s,p)=>Object.values((await q(s,p))[0]||{})[0];
await db.exec(`set timezone='UTC'; create role anon; create role authenticated; create role service_role; create schema auth; create schema storage; create schema extensions; create schema cron; create schema net; create schema vault;
 create function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('t.uid',true),'')::uuid $$; create function auth.jwt() returns jsonb language sql stable as $$ select '{"aal":"aal2"}'::jsonb $$; create function auth.role() returns text language sql stable as 'select null::text';
 create function storage.foldername(name text) returns text[] language sql immutable as 'select string_to_array(name,''/'')'; create function storage.filename(name text) returns text language sql immutable as 'select name'; create function storage.extension(name text) returns text language sql immutable as 'select name';
 create function net.http_post(url text,headers jsonb default '{}',body jsonb default '{}') returns bigint language sql as 'select 1::bigint'; create table cron.job(jobname text); create function cron.schedule(a text,b text,c text) returns bigint language sql as 'insert into cron.job values(a); select 1::bigint'; create function cron.unschedule(a text) returns boolean language sql as 'select true';
 create table auth.users(id uuid primary key,email text,email_confirmed_at timestamptz default now(),raw_user_meta_data jsonb default '{}',created_at timestamptz default now(),last_sign_in_at timestamptz); create table auth.mfa_factors(id uuid,user_id uuid,status text); create table auth.identities(id uuid,user_id uuid);
 create table storage.buckets(id text primary key); create table storage.objects(id uuid,bucket_id text,name text,owner uuid,owner_id text,metadata jsonb); alter table storage.objects enable row level security; grant usage on schema public,auth to anon,authenticated,service_role; set check_function_bodies=off;`);
for(const x of d.ddl) try{ await db.exec(x) }catch(e){ /* structure noise */ }
let bad=0,n=0; const ok=(t,c,x)=>{ n++; if(!c) bad++; console.log(c?"pass":"FAIL",t,c?"":String(JSON.stringify(x)).slice(0,300)) };
const U={boss:1,helper:2,teach:3,real:4,lab:5,newt:6}, id=k=>`00000000-0000-0000-0000-00000000000${U[k]}`;
const as=async(k)=>{ await q("reset role"); await q("select set_config('t.uid',$1,false)",[k?id(k):""]); await q("set role "+(k?"authenticated":"anon")) };
const call=async(k,sql,p)=>{ await as(k); try{ return {r:await one(sql,p)} }catch(e){ return {e:e.message} } finally{ await q("reset role") } };
const NEW=["admin_test_accounts","admin_test_account_set","admin_test_mark"];
const defs=()=>one(`select md5(string_agg(pg_get_functiondef(oid),'' order by oid::regprocedure::text)) from pg_proc where pronamespace='public'::regnamespace and prokind='f' and proname <> all($1)`,[NEW]);
await db.exec("set session_replication_role=replica");
for(const [k,e] of [["boss","boss@t.test"],["helper","helper@t.test"],["teach","teach@t.test"],["real","real@t.test"],["lab","lab@seastackschool.test"],["newt","test-adult-2@seastackschool.test"]]) await q("insert into auth.users(id,email) values ($1,$2)",[id(k),e]);
await q("alter table auth.users add column if not exists banned_until timestamptz").catch(()=>{});
await q("create table if not exists auth.sessions(id uuid default gen_random_uuid(), user_id uuid, not_after timestamptz)").catch(()=>{});
await db.exec("delete from learners; delete from teachers; delete from test_accounts; delete from admins");
await q(`insert into admins(user_id,role) values ($1,'boss'),($2,'admin')`,[id("boss"),id("helper")]);
await q(`insert into teachers(id,full_name,status) values ($1,'Sample teacher','approved')`,[id("teach")]);
for(const k of ["real","lab","newt"]) await q(`insert into learners(id,role,full_name,status) values ($1,'student',$2,'active')`,[id(k),k==="newt"?"TEST Adult Student 2":"Sample "+k]);
await q("insert into test_accounts(user_id,kind,label) values ($1,'adult','TEST adult student')",[id("lab")]);
await q("insert into auth.sessions(user_id) values ($1),($1)",[id("newt")]);
await db.exec("set session_replication_role=origin");
const before=await defs(), logBefore=await one("select count(*)::int from account_test_mark_log");
await db.exec(fs.readFileSync(path.join(S,"migrations/20270130_test_account_admin.sql"),"utf8"));
ok("no other database function changed",(await defs())===before);
// who may open the page
const L=await call("boss","select admin_test_accounts()"); ok("the owner sees the synthetic accounts",!L.e&&L.r.accounts.length===2,L);
const acc=k=>L.r.accounts.find(a=>a.id===id(k));
ok("the lab account shows as TEST (lab)",acc("lab")?.lab===true&&acc("lab")?.is_test===true,acc("lab"));
ok("the new .test account shows as pending (not marked)",acc("newt")?.is_test===false&&acc("newt")?.name==="TEST Adult Student 2"&&acc("newt")?.pilot===false,acc("newt"));
ok("real accounts are not listed",!L.r.accounts.some(a=>a.id===id("real")||a.id===id("teach")||a.id===id("boss")));
for(const k of ["helper","teach","real",null]){ const r=await call(k,"select admin_test_accounts()"); ok(`${k==="helper"?"an ordinary admin":k||"anonymous"} cannot open the list`,!!r.e,r) }
for(const k of ["helper","teach","real","newt",null]){ const r=await call(k,"select admin_test_account_set($1,'pilot','true'::jsonb,'try')",[id("lab")]); ok(`${k==="helper"?"an ordinary admin":k||"anonymous"} cannot change a test account`,!!r.e,r) }
// owner rules
ok("an unmarked account cannot get pilot access",!!(await call("boss","select admin_test_account_set($1,'pilot','true'::jsonb,'too early')",[id("newt")])).e);
ok("a real account cannot be changed",!!(await call("boss","select admin_test_account_set($1,'active','false'::jsonb,'nope')",[id("real")])).e);
ok("the owner's own (staff) account cannot be changed here",!!(await call("boss","select admin_test_account_set($1,'active','false'::jsonb,'nope')",[id("boss")])).e);
ok("a reason is required",!!(await call("boss","select admin_test_account_set($1,'pilot','true'::jsonb,' ')",[id("lab")])).e);
ok("unknown changes are refused",!!(await call("boss","select admin_test_account_set($1,'staff','true'::jsonb,'escalate')",[id("lab")])).e);
const mk=await call("boss","select admin_test_mark($1,true,'Booking concurrency tests')",[id("newt")]); ok("the owner marks the new account as TEST",!mk.e,mk);
const p1=await call("boss","select admin_test_account_set($1,'pilot','true'::jsonb,'Needed for booking tests')",[id("newt")]); ok("then pilot access can be given",!p1.e&&(await one("select count(*)::int from market_pilot where user_id=$1",[id("newt")]))===1,p1);
const ac=await call("boss","select admin_test_account_set($1,'activities','[\"marketplace_booking\",\"marketplace_booking\"]'::jsonb,'Booking only')",[id("newt")]); ok("allowed activities are recorded (duplicates removed)",!ac.e&&JSON.stringify(await one("select activities from account_test_marks where user_id=$1",[id("newt")]))==='["marketplace_booking"]',ac);
ok("an unknown activity is refused",!!(await call("boss","select admin_test_account_set($1,'activities','[\"payments\"]'::jsonb,'x y z')",[id("newt")])).e);
ok("activities are for owner-marked accounts only (not lab accounts)",!!(await call("boss","select admin_test_account_set($1,'activities','[]'::jsonb,'x y z')",[id("lab")])).e);
const de=await call("boss","select admin_test_account_set($1,'active','false'::jsonb,'Tests finished')",[id("newt")]);
ok("deactivating blocks sign-in and ends open sessions",!de.e&&(await one("select banned_until='infinity' from auth.users where id=$1",[id("newt")]))===true&&(await one("select count(*)::int from auth.sessions where user_id=$1",[id("newt")]))===0,de);
const re=await call("boss","select admin_test_account_set($1,'active','true'::jsonb,'Testing again')",[id("newt")]); ok("reactivating clears the block",!re.e&&(await one("select banned_until is null from auth.users where id=$1",[id("newt")]))===true);
ok("doing the same thing twice adds nothing",!(await call("boss","select admin_test_account_set($1,'active','true'::jsonb,'again')",[id("newt")])).e&&(await one("select count(*)::int from account_test_mark_log where action='activated'"))===1);
const p0=await call("boss","select admin_test_account_set($1,'pilot','false'::jsonb,'Tests finished')",[id("newt")]); ok("pilot access can be taken away",!p0.e&&(await one("select count(*)::int from market_pilot where user_id=$1",[id("newt")]))===0);
// unmarking: allowed only while the account has no activity at all
await q("reset role"); await q("insert into account_test_marks(user_id,reason) values ($1,'clean one')",[id("real")]);
await q("insert into account_test_mark_log(user_id,action,reason) values ($1,'set','clean one')",[id("real")]);
const busy=await one("select conrelid::regclass::text from pg_constraint where contype='f' and confrelid='public.learners'::regclass and conrelid='public.bookings'::regclass limit 1").catch(()=>null);
const bk=await q("select column_name from information_schema.columns where table_schema='public' and table_name='bookings' and column_name='learner_id'");
await db.exec("set session_replication_role=replica"); await q("insert into reviews(id,teacher_id,learner_id,stars,author) values (gen_random_uuid(),$2,$1,5,'TEST')",[id("newt"),id("teach")]).catch(e=>console.log('seed booking:',e.message)); await db.exec("set session_replication_role=origin");
const un=await call("boss","select admin_test_mark($1,false,'try to unmark')",[id("newt")]);
ok("an account with test activity cannot be unmarked (history stays test)",!!un.e&&/test activity/.test(un.e)&&(await one("select is_test_account($1)",[id("newt")]))===true,un);
const un2=await call("boss","select admin_test_mark($1,false,'never used')",[id("real")]); ok("an account that did nothing can still be unmarked",!un2.e,un2);
const H=(await call("boss","select admin_test_accounts()")).r; ok("the history shows every change with who and why",JSON.stringify(H.log.map(g=>g.action).reverse())==='["set","pilot_on","activities","deactivated","activated","pilot_off","set","removed"]'&&H.log.filter(g=>g.account!=="real@t.test").every(g=>g.by_whom==="boss@t.test"&&g.reason),H.log);
ok("nobody else can read the history table directly",!!(await call("helper","select count(*) from account_test_mark_log")).e&&!!(await call(null,"select count(*) from account_test_mark_log")).e);
ok("the new account never got AI School access or staff rights",H.accounts.find(a=>a.id===id("newt")).ai_access===false&&H.accounts.find(a=>a.id===id("newt")).staff===false);
// rollback and re-apply
await db.exec(fs.readFileSync(path.join(S,"rollback/20270130_test_account_admin.sql"),"utf8"));
ok("rollback: functions gone",(await one("select to_regprocedure('public.admin_test_accounts()') is null")));
ok("rollback: the mark and its 'set' history stay",(await one("select count(*)::int from account_test_mark_log where user_id=$1 and action='set'",[id("newt")]))===1&&(await one("select is_test_account($1)",[id("newt")]))===true);
await db.exec(fs.readFileSync(path.join(S,"migrations/20270130_test_account_admin.sql"),"utf8")); ok("the migration applies again cleanly",true);
console.log(`\n${n-bad} of ${n} checks passed`); process.exit(bad?1:0);
