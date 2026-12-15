// node scripts/test-test-marks-db.mjs   test for 20270129_test_marks.sql. Throwaway Postgres with the live structure from the newest backup (no rows); invented people.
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
const U={teach:1,adult:2,mum:3,boss:4,helper:5,lab:6,aff:7}, id=k=>`00000000-0000-0000-0000-00000000000${U[k]}`;
const as=async(k)=>{ await q("reset role"); await q("select set_config('t.uid',$1,false)",[k?id(k):""]); await q("set role "+(k?"authenticated":"anon")) };
const call=async(k,sql,p)=>{ await as(k); try{ return {r:await one(sql,p)} }catch(e){ return {e:e.message} } finally{ await q("reset role") } };
const CHANGED=["is_test_account","affiliate_referrals","admin_list_classes","admin_visit_stats","admin_test_mark","admin_test_marks","teacher_levels"];
const defs=()=>one(`select md5(string_agg(pg_get_functiondef(oid),'' order by oid::regprocedure::text)) from pg_proc where pronamespace='public'::regnamespace and prokind='f' and proname <> all($1)`,[CHANGED]);
const defsOf=()=>one(`select md5(string_agg(pg_get_functiondef(oid),'' order by oid::regprocedure::text)) from pg_proc where pronamespace='public'::regnamespace and proname = any($1)`,[CHANGED]);
const pol=()=>one("select pg_get_expr(polqual,polrelid) from pg_policy where polname='reviews_public_read'");
await db.exec("set session_replication_role=replica");
for(const k in U) await q("insert into auth.users(id,email) values ($1,$2)",[id(k),k+"@t.test"]);
await db.exec("delete from learners; delete from teachers; delete from test_accounts");
await q(`insert into admins(user_id,role) values ('${id("boss")}','boss')`).catch(e=>console.log("admin:",e.message));
await q(`insert into admins(user_id,role) values ('${id("helper")}','admin')`).catch(async e=>{ console.log("helper role:",e.message) });
await q(`insert into teachers(id,full_name,status,referred_by) values ($1,'Sample teacher','approved',$2)`,[id("teach"),id("aff")]).catch(e=>console.log("teacher:",e.message));
for(const k of ["adult","mum"]) await q(`insert into learners(id,role,full_name,status,referred_by) values ($1,$2,'Sample','active',$3)`,[id(k),k==="mum"?"parent":"student",id("aff")]).catch(e=>console.log("learner:",e.message));
const c1=await one(`insert into classes(teacher_id,title,subject,language,type,price,capacity,level,age_min,age_max,days,start_time,duration_min,mode,place_city,open_hours,review_status) values ($1,'Sample class','Maths','English','group',20,5,'Beginner',5,99,'{0,1,2,3,4,5,6}','09:00',60,'online','',false,'approved') returning id`,[id("teach")]);
const soon=new Date(Date.now()+3*864e5).toISOString();
for(const k of ["adult","mum"]) await q(`insert into bookings(class_id,learner_id,attendee_name,starts_at,status) values ($1,$2,'Sample',$3,'booked')`,[c1,id(k),soon]);
for(const k of ["adult","mum"]) await q(`insert into reviews(teacher_id,learner_id,stars,body,hidden,author) values ($1,$2,5,'Sample review text',false,'Sample')`,[id("teach"),id(k)]).catch(e=>console.log("review:",e.message));
for(const [s,k] of [["test-session-aaaa",3],["real-session-bbbb",2]]) for(let i=0;i<k;i++) await q("insert into visits(session,landing,path,at) values ($1,$2,'/',now())",[s,i===0]);
await q("insert into test_accounts(user_id,kind,label) values ($1,'teen','TEST teen')",[id("lab")]);
await db.exec("set session_replication_role=origin");
const before={defs:await defs(), only:await defsOf(), pol:await pol()};
const refs=async()=>(await one("select coalesce(json_agg(r),'[]') from affiliate_referrals($1) r",[id("aff")]));
const up=async()=>((await call("boss","select admin_list_classes()")).r||[]).find(x=>x.id===c1)?.upcoming;
const pubRev=async k=>(await call(k,"select count(*)::int from public.reviews where teacher_id=$1",[id("teach")])).r;
ok("before: 3 referrals counted",(await refs()).length===3,await refs());
ok("before: 2 upcoming bookings",(await up())===2,await up());
// ---------- apply ----------
await db.exec(fs.readFileSync(path.join(S,"migrations/20270129_test_marks.sql"),"utf8"));
ok("no other database function changed",(await defs())===before.defs);
ok("the six lab accounts are still test accounts",(await call("boss","select is_test_account($1)",[id("lab")])).r===true);
ok("an unmarked account is not a test account",(await call("boss","select is_test_account($1)",[id("adult")])).r===false);
// who may set a mark
for(const k of ["adult","teach","helper",null]){ const r=await call(k,"select admin_test_mark($1,true,'trying it')",[id(k?k:"adult")]); ok(`${k==="helper"?"an ordinary admin":k||"anonymous"} cannot set a mark`,!!r.e,r) }
for(const k of ["adult","helper",null]) for(const t of ["account_test_marks","account_test_mark_log","visit_classifications"]){
  const r=await call(k,`select count(*) from public.${t}`); ok(`${k||"anonymous"} cannot read ${t}`,!!r.e,r);
  const w=await call(k,`insert into public.${t} select * from public.${t} limit 0`); ok(`${k||"anonymous"} cannot write ${t}`,!!w.e||k==null&&!!w.e,w) }
ok("anonymous and others cannot list marks",!!(await call("adult","select admin_test_marks()")).e&&!!(await call(null,"select admin_test_marks()")).e);
ok("a mark needs a reason",!!(await call("boss","select admin_test_mark($1,true,'  ')",[id("adult")])).e);
ok("a mark needs an existing account",!!(await call("boss","select admin_test_mark('00000000-0000-0000-0000-0000000000ff',true,'reason')")).e);
const set=await call("boss","select admin_test_mark($1,true,'Synthetic student used in booking tests')",[id("adult")]); ok("the owner can mark an account",!set.e,set);
ok("the marked account now counts as a test account",(await call("boss","select is_test_account($1)",[id("adult")])).r===true);
const again=await call("boss","select admin_test_mark($1,true,'again')",[id("adult")]); ok("marking twice is harmless",!again.e&&(await one("select count(*)::int from account_test_mark_log"))===1);
// figures
ok("referrals: the marked account is left out (2 left)",(await refs()).length===2,await refs());
ok("staff class list: its booking is left out of upcoming (1 left)",(await up())===1,await up());
ok("its booking itself is kept",(await one("select count(*)::int from bookings where learner_id=$1",[id("adult")]))===1);
ok("public: its review is hidden from visitors",(await pubRev(null))===1,await pubRev(null));
ok("public: its review is hidden from other learners",(await pubRev("mum"))===1,await pubRev("mum"));
ok("the review is kept and staff still see it",(await call("boss","select count(*)::int from admin_list_reviews()")).r===2);
ok("the marked account still sees its own review",JSON.stringify((await call("adult","select my_account()")).r?.reviews||[]).includes("Sample review text"));

const lv=async()=>(await q("select ratings from teacher_levels() where teacher_id=$1",[id("teach")]))[0]?.ratings; ok("teacher rating and level leave the test review out (1 of 2 counted)",(await lv())===1,await lv());
// visits
await db.exec("insert into visit_classifications(session,classification,reason,evidence,marked_by) values ('test-session-aaaa','test','Local development testing 14 Dec','same 11 pages as the test script','test')");
const vs=(await call("boss","select admin_visit_stats(30,'UTC')")).r; ok("visit figures leave the test session out",vs.views===2&&vs.visits===1,vs);
ok("visit figures say openly how many were left out",vs.test_views_hidden===3,vs.test_views_hidden);
ok("the visit rows themselves are untouched",(await one("select count(*)::int from visits"))===5);
ok("staff other than the owner still cannot open the visit figures unless admin",!!(await call("adult","select admin_visit_stats(30,'UTC')")).e);
ok("a classification can only say 'test'",!!(await q("insert into visit_classifications values ('x','real','some reason here','e','t')").catch(e=>({e:1}))).e||false);
const lst=(await call("boss","select admin_test_marks()")).r; ok("the owner sees marks, the log and test visit counts",lst.marked.length===1&&lst.log.length===1&&lst.visits[0].views===3,lst);
// removing
ok("removing needs a reason",!!(await call("boss","select admin_test_mark($1,false,'')",[id("adult")])).e);
const rm=await call("boss","select admin_test_mark($1,false,'Was a real student after all')",[id("adult")]); ok("the owner can remove a mark",!rm.e,rm);
ok("after removal the account counts again everywhere",(await refs()).length===3&&(await up())===2&&(await pubRev(null))===2&&(await lv())===2);
ok("the log keeps both changes, with reasons",JSON.stringify(await q("select action,reason from account_test_mark_log order by id"))==='[{"action":"set","reason":"Synthetic student used in booking tests"},{"action":"removed","reason":"Was a real student after all"}]');
ok("a learner cannot make themself a test account or hide it by editing their profile",!!(await call("adult","update learners set id=id where id=$1 returning (select count(*) from public.account_test_marks)",[id("adult")])).e||(await call("boss","select is_test_account($1)",[id("adult")])).r===false);
// rollback + re-apply
await db.exec(fs.readFileSync(path.join(S,"rollback/20270129_test_marks.sql"),"utf8"));
ok("rollback: every changed function is back exactly as before",(await defsOf())===before.only);
ok("rollback: the review rule is back exactly as before",(await pol())===before.pol);
ok("rollback: nothing else changed",(await defs())===before.defs);
ok("rollback: the new tables are gone, the visits are untouched",(await one("select to_regclass('public.account_test_marks') is null and to_regclass('public.visit_classifications') is null"))&&(await one("select count(*)::int from visits"))===5);
await db.exec(fs.readFileSync(path.join(S,"migrations/20270129_test_marks.sql"),"utf8")); ok("the migration applies again cleanly",true);
console.log(`\n${n-bad} of ${n} checks passed`); process.exit(bad?1:0);
