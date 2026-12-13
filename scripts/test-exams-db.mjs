// node scripts/test-exams-db.mjs   runs every AI School migration in a throwaway Postgres on this computer, then tests examinations, retakes,
// appeals, corrections, certificates, access and the undo file. Never touches the live database. First: npm i --no-save @electric-sql/pglite
// All names, questions and answers are invented for the test.
import {PGlite} from "@electric-sql/pglite"; import fs from "fs";
import { fileURLToPath } from "url";
const M=fileURLToPath(new URL("../supabase/migrations/",import.meta.url));
// small stand-ins for the parts of the live database that are not in this folder
const STUBS=`set check_function_bodies=off;
alter table auth.users add raw_user_meta_data jsonb default '{}';
create table public.admins(user_id uuid primary key references auth.users on delete cascade, role text not null default 'admin', created_at timestamptz default now());
create table public.admin_emails(email text, role text);
create table public.learners(id uuid primary key references auth.users on delete cascade, role text, full_name text, referred_by uuid, referred_at timestamptz, birth_year int, status text default 'active', created_at timestamptz default now());
create table public.teachers(id uuid primary key, full_name text, timezone text, status text, referred_by uuid, referred_at timestamptz, school_id uuid);
create table public.classes(id uuid primary key); create table public.children(id uuid primary key, parent_id uuid); create table public.bookings(id uuid primary key); create table public.schools(id uuid primary key);
create table public.staff_audit(id bigserial, actor uuid, actor_email text, actor_role text, action text, target_kind text, target_id text, target_label text, reason text, detail jsonb, at timestamptz default now());
create table public.told(t text);
create function public.is_admin() returns boolean language sql stable security definer as $$ select exists(select 1 from public.admins where user_id=auth.uid()) $$;
create function public.is_boss() returns boolean language sql stable security definer as $$ select exists(select 1 from public.admins where user_id=auth.uid() and role='boss') $$;
create function public.audit(p_action text,p_kind text,p_id text,p_label text,p_reason text,p_detail jsonb default null) returns void language sql security definer as $$ insert into public.staff_audit(actor,action,target_kind,target_id,target_label,reason,detail) values (auth.uid(),p_action,p_kind,p_id,p_label,p_reason,p_detail) $$;
create function public.notify(u uuid,k text,t text,b text,l text,d text default null) returns void language sql security definer as $$ insert into public.told values (t) $$;
create function public.notify_admins(p_kind text,p_title text,p_body text,p_link text,p_dedup text default null) returns void language sql security definer as $$ insert into public.told values (p_title) $$;
create function public.notify_bosses(a text,b text,c text,d text,e text default null) returns void language sql as $$ $$;
create function cron.schedule(a text,b text,c text) returns bigint language sql as $$ select 1::bigint $$;
grant usage on schema public, auth to authenticated, service_role, anon;
create function public.age_from_year(y int) returns int language sql as $$ select extract(year from now())::int - y $$;
`;
const db=new PGlite(); 
await db.exec(`create role anon; create role authenticated; create role service_role; create schema auth; create schema extensions; create schema cron;
create table auth.users(id uuid primary key, email text, email_confirmed_at timestamptz default now()); create table auth.mfa_factors(user_id uuid, status text);
create function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('t.uid',true),'')::uuid $$; create function auth.jwt() returns jsonb language sql stable as $$ select '{"aal":"aal2"}'::jsonb $$;`);
await db.exec(STUBS);
for(const f of fs.readdirSync(M).sort()){ if(/1218/.test(f)) await db.exec("create schema backup_20261213b; create table backup_20261213b._functions as select p.oid::regprocedure::text signature, p.proname, pg_get_functiondef(p.oid) definition from pg_proc p where p.pronamespace='public'::regnamespace and p.prokind='f'; create table backup_20261213b.cols as select table_name,column_name,data_type from information_schema.columns where table_schema='public'"); try{ await db.exec(fs.readFileSync(M+f,"utf8").replace(/\r\n/g,"\n")); console.log("ok",f) }catch(e){ console.log("FAIL",f,e.message,(e.where||"").slice(0,200)); if(!/1218/.test(f)) break } }
// ---------- behaviour ----------
const q=async(s,p)=>(await db.query(s,p)).rows, one=async(s,p)=>Object.values((await q(s,p))[0]||{})[0];
let bad=0; const ok=(n,c,x)=>{ if(!c) bad++; console.log(c?"pass":"FAIL",n,c?"":JSON.stringify(x)) };
const ids={boss:"00000000-0000-0000-0000-0000000000b0",exa:"00000000-0000-0000-0000-0000000000e0",a:"00000000-0000-0000-0000-0000000000a1",b:"00000000-0000-0000-0000-0000000000b1"};
for(const [k,v] of Object.entries(ids)) await q("insert into auth.users(id,email) values ($1,$2)",[v,k+"@t.test"]);
await db.exec(`insert into admins values ('${ids.boss}','boss'),('${ids.exa}','admin'); insert into school_roles(user_id,department) values ('${ids.exa}','examinations') on conflict do nothing;`);
await db.exec(`update tutor_settings set enabled=true,paused=false;`);
for(const u of ["a","b"]){ await q("insert into learners(id,role,full_name,birth_year,birth_date) values ($1,'student',$2,1990,'1990-01-01') on conflict do nothing",[ids[u],u]); await q("insert into tutor_access(user_id,accepted_terms_at) values ($1,now()) on conflict (user_id) do update set accepted_terms_at=now()",[ids[u]]) }
await db.exec(`update tutors set enabled=true, free_lessons=2 where slug='echo'; delete from tutor_lessons where tutor='echo' and pos>2;`);
const as=u=>q("select set_config('t.uid',$1,false)",[ids[u]||""]);
const tryq=async(s,p)=>{ try{ return {r:await one(s,p)} }catch(e){ return {e:e.message} } };
const crit=["p1","p2"]; const sk=["aa","bb"];
const bank=(v="")=>({rules:{pass_mark:70,min_per_skill:50,questions_per_skill:2,max_attempts:2,retake_wait_days:7,project_required:true},skills:sk.map(c=>({code:c,name:"Skill "+c,can_do:"x",lessons:[1]})),questions:[...sk.flatMap(c=>[1,2,3,4].map(i=>({code:c+i,skill:c,kind:"question",task:"T "+c+i+v,criteria:crit,marker_note:"SECRETNOTE"}))),{code:"pr1",skill:"aa",kind:"project",task:"P",criteria:crit,marker_note:"SECRETNOTE"}]});
await as("a"); ok("student cannot load",(await tryq("select boss_course_load('echo',$1)",[bank()])).e);
await as("boss"); let x=await tryq("select boss_course_load('echo',$1)",[bank()]); ok("load",x.r&&x.r.new_or_changed===9,x);
x=await tryq("select boss_course_load('echo',$1)",[bank()]); ok("load again changes nothing",x.r&&x.r.new_or_changed===0,x);
ok("question cannot be edited",(await tryq("update exam_questions set task='z' where code='aa1'")).e);
ok("open refused without approval",/approve/.test((await tryq("select boss_exam_open('echo',true)")).e));
await as("a"); ok("closed",/not open/.test((await tryq("select exam_start('echo','exam')")).e));
ok("no early project/criteria",(await one("select exam_state('echo')")).projects===null);
// approve all and open
await as("boss"); const ver=await one("select course_bank_version('echo')"); await q("select boss_course_review('echo',$1,$2)",[ver,{reviewer:"Test",qualification:"Test",on:"2026-12-01",decision:"approved"}]);
for(const l of await q("select n,tutor_lesson_version(n) v from tutor_lessons where tutor='echo'")) await q("select boss_lesson_review($1,$2,$3)",[l.n,l.v,{reviewer:"Test",qualification:"Test",on:"2026-12-01",decision:"approved",checks:["accurate","outcome","exercises","age","clear"]}]);
x=await tryq("select boss_exam_open('echo',true)"); ok("opens with approvals",!x.e,x);
await as("a"); ok("needs lessons",/Pass every/.test((await tryq("select exam_start('echo','exam')")).e));
await db.exec(`insert into tutor_progress(user_id,lesson,exercise) select u.id,l.n,e->>'id' from tutor_lessons l, jsonb_array_elements(l.exercises) e, (values ('${ids.a}'::uuid),('${ids.b}'::uuid)) u(id) where l.tutor='echo' on conflict do nothing`);
ok("project waits for exam",/after you hand/.test((await tryq("select exam_start('echo','project','pr1')")).e));
x=await tryq("select exam_start('echo','exam')"); ok("start",x.r,x); const s1=x.r; ok("same paper on 2nd start",(await one("select exam_start('echo','exam')"))===s1);
let p=await one("select exam_paper($1)",[s1]); ok("4 questions, no points or note",p.answers.length===4&&!/SECRETNOTE|"p1"/.test(JSON.stringify(p)),p);
const begin=(u,t,f=null,k="lesson")=>one("select tutor_begin($1,null,(select min(n) from tutor_lessons where tutor='echo'),$2,false,$3,$4)",[ids[u],t,f,k]);
x=await begin("a","hi"); ok("teacher closed during exam",/examination open/.test(x.blocked),x); x=await begin("a","help","urgent"); ok("urgent still heard",!x.blocked,x); x=await begin("b","hi"); ok("others not affected",!x.blocked,x);
await as("b"); ok("b cannot read",(await tryq("select exam_paper($1)",[s1])).e); ok("b cannot save",(await tryq("select exam_save($1,1,'x')",[s1])).e); ok("b cannot submit",(await tryq("select exam_submit($1)",[s1])).e);
await as("a"); for(const i of [1,2,3,4]) await q("select exam_save($1,$2,'my answer')",[s1,i]); await q("select exam_submit($1)",[s1]); ok("no save after",(await tryq("select exam_save($1,1,'x')",[s1])).e);
const mark=async(u,s,f,g,c=false,o=false,skip=0)=>{ const m=await one("select exam_mark_begin($1,$2)",[ids[u],s]); if(m.blocked) return m; let i=0; for(const a of m.answers.slice(skip)) { await q("select exam_mark_save($1,$2,$3::jsonb,$4::jsonb,'ok',$5,'claude-sonnet-5-5',100,50,0,0)",[ids[u],a.id,JSON.stringify(f(i)),JSON.stringify(g(i)),{engine:"t"}]); i++ } return one("select exam_mark_end($1,$2,$3,$4)",[ids[u],s,c,o]) };
const T=()=>[true,true],F=()=>[false,false],H=()=>[true,false];
ok("not decided until all marked",(await mark("a",s1,F,F,true,false,1))==="marking"); x=await mark("a",s1,F,F); ok("concern kept across retry: person",x==="review",x);
ok("told admins",(await q("select * from told where t like 'A student may%'")).length===1); ok("cost recorded",(await one("select count(*)::int from tutor_messages m join tutor_conversations c on c.id=m.conversation_id where c.kind='exam' and m.cost_usd>0"))===4); ok("cost chat not listed",!(await one("select tutor_state()")).conversations.some(c=>c.kind==="exam"));
p=await one("select exam_paper($1)",[s1]); ok("student sees no marks in review",p.result===null&&p.answers[0].marks===null);
ok("student cannot confirm",(await tryq("select staff_exam_confirm($1,'checked by me now')",[s1])).e);
await as("exa"); x=await one("select staff_exam_office()"); ok("desk lists paper with answers",x.papers.length===1&&x.papers[0].answers.length===4,x.papers); await q("select staff_exam_confirm($1,'checked by me now')",[s1]);
await as("a"); p=await one("select exam_paper($1)",[s1]); ok("result further study 0",p.result.score===0&&p.result.decision==="further_study",p.result); ok("wait enforced",/try again from/.test((await tryq("select exam_start('echo','exam')")).e));
// retake with new questions
await q("update exam_sittings set submitted_at=now()-interval '8 days' where id=$1",[s1]); const s2=await one("select exam_start('echo','exam')");
ok("retake all new",(await one("select count(*)::int from exam_answers x join exam_answers y on x.question=y.question where x.sitting=$1 and y.sitting=$2",[s1,s2]))===0);
ok("old paper hidden during retake",(await tryq("select exam_paper($1)",[s1])).e); await q("select exam_submit($1)",[s2]);
x=await mark("a",s2,i=>i===3?[false,false]:T(),i=>T()); ok("disagreement changes decision? 75 v 100 both pass",x==="decided"||x==="review",x);
p=await one("select exam_paper($1)",[s2]); console.log("   s2",x,p.result&&JSON.stringify(p.result.skills.map(k=>k.pct)),p.result&&p.result.decision);
const an=p.answers.find(a=>a.marks.some(m=>!m.met)); ok("third attempt refused",/already passed|used all/.test((await tryq("select exam_start('echo','exam')")).e));
// project
const pj=await one("select exam_start('echo','project','pr1')"); p=await one("select exam_paper($1)",[pj]); ok("project shows points not note",p.answers[0].criteria.length===2&&!/SECRETNOTE/.test(JSON.stringify(p))); x=await begin("a","hi"); ok("teacher open during project and told",x.project==="P"&&!x.blocked,x);
ok("no certificate yet",/examination and the project/.test((await tryq("select tutor_certificate_claim('echo','Ann')")).e));
await q("select exam_submit($1)",[pj]); x=await mark("a",pj,H,H); ok("project needs every point",(await one("select result->>'decision' from exam_sittings where id=$1",[pj]))==="further_study",x);
const pa=(await one("select exam_paper($1)",[pj])).answers[0].id;
// appeal
await as("b"); ok("b cannot appeal a's",(await tryq("select grade_appeal('exam',$1,'this is wrong I think')",[pa])).e); await as("a"); await q("select grade_appeal('exam',$1,'this is wrong I think')",[pa]); ok("one appeal",/already/.test((await tryq("select grade_appeal('exam',$1,'this is wrong I think')",[pa])).e));
ok("student cannot correct",(await tryq("select staff_grade_correct('exam',$1,'[true,true]','because I want to')",[pa])).e);
await as("exa"); const g=(await one("select staff_exam_office()")).appeals[0]; ok("appeal never lowers",/never takes/.test((await tryq("select staff_appeal_decide($1,'partly','[false,true]','we looked at it again')",[g.id])).e)); x=await tryq("select staff_appeal_decide($1,'upheld','[true,true]','we looked at it again')",[g.id]); ok("appeal upheld gives pass",x.r&&x.r.decision==="pass",x);
await as("a"); x=await tryq("select tutor_certificate_claim('echo','Ann')"); ok("certificate now",x.r,x); const cert=x.r;
await as("exa"); ok("only boss takes away a pass",/admin boss/.test((await tryq("select staff_grade_correct('exam',$1,'[true,false]','we made a mistake here')",[pa])).e));
await as("boss"); x=await tryq("select staff_grade_correct('exam',$1,'[true,false]','we made a mistake here')",[pa]); ok("certificate withdrawn",x.r&&x.r.certificate==="withdrawn",x); ok("public view says withdrawn",(await one("select tutor_certificate_view($1)",[cert])).withdrawn===true);
x=await tryq("select staff_grade_correct('exam',$1,'[true,true]','it was right after all')",[pa]); ok("certificate restored",x.r&&x.r.certificate==="restored",x);
if(an){ x=await tryq("select staff_grade_correct('exam',$1,'[true,true]','it was right after all')",[an.id]); ok("other correction leaves certificate",x.r&&!x.r.certificate&&x.r.score===100,x) }
// exercise correction
const L=await q("select n,exercises->0->>'id' ex from tutor_lessons where tutor='echo' order by pos limit 1"); const cv=await one("insert into tutor_conversations(user_id,lesson,kind) values ($1,$2,'lesson') returning id",[ids.b,L[0].n]);
await q("delete from tutor_progress where user_id=$1 and lesson=$2",[ids.b,L[0].n]);
const say=async(t,met)=>{ await q("insert into tutor_messages(conversation_id,user_id,role,body) values ($1,$2,'user',$3)",[cv,ids.b,t]); await q("select tutor_finish($1,$2,'r',false,$3,'claude-sonnet-5-5',1,1,0,0)",[ids.b,cv,{exercise:L[0].ex,passed:met.every(Boolean),criteria:met.map((m,i)=>({name:"c"+i,met:m}))}]) };
await say("right in odd words",[true,false]); await as("b"); let rec=await one("select tutor_my_record('echo')"); const h=rec.history[0]; ok("history has id",h&&h.id,rec); await q("select grade_appeal('exercise',$1,'my answer does say this')",[h.id]);
await as("exa"); const g2=(await one("select staff_exam_office()")).appeals[0]; ok("exercise appeal shows answer and task",g2.answer==="right in odd words"&&g2.task,g2); x=await tryq("select staff_appeal_decide($1,'upheld','[true,true]','yes your words say it')",[g2.id]); ok("level recalculated",x.r&&(await one("select misses from tutor_levels where user_id=$1 and lesson=$2",[ids.b,L[0].n]))===0,x); ok("progress added",(await one("select count(*)::int from tutor_progress where user_id=$1 and lesson=$2",[ids.b,L[0].n]))===1);
await as("boss"); x=await tryq("select staff_grade_correct('exercise',$1,'[true,false]','we made a mistake here')",[h.id]); ok("wrong pass removed",x.r&&(await one("select count(*)::int from tutor_progress where user_id=$1 and lesson=$2",[ids.b,L[0].n]))===0,x);
// understanding is never proved by the same answer again (a fresh lesson of student b)
{ const l2=(await q("select n,exercises from tutor_lessons where tutor='echo' order by pos offset 1 limit 1"))[0], c2=await one("insert into tutor_conversations(user_id,lesson,kind) values ($1,$2,'lesson') returning id",[ids.b,l2.n]); await q("delete from tutor_progress where user_id=$1 and lesson=$2",[ids.b,l2.n]);
  const send=async(t,ex,met)=>{ await q("insert into tutor_messages(conversation_id,user_id,role,body) values ($1,$2,'user',$3)",[c2,ids.b,t]); await q("select tutor_finish($1,$2,'r',false,$3,'claude-sonnet-5-5',1,1,0,0)",[ids.b,c2,ex?{exercise:ex,passed:met,criteria:[{name:"c",met}]}:{learner:"lost"}]) }, st=()=>one("select tutor_lesson_status($1,$2)",[ids.b,l2.n]);
  const E=l2.exercises.map(e=>e.id); for(const e of E) await send("Exercise "+e+". My answer:\nright "+e,e,true); ok("all passed: shown",await st()==="shown",await st());
  await send("I am lost"); ok("lost: completed only",await st()==="completed"); await send("Right "+E[0]+"!",E[0],true); ok("old answer in the chat: still completed",await st()==="completed",await st()); await send("Exercise "+E[0]+". My answer:\nright "+E[0],E[0],true); ok("old answer in the box: still completed",await st()==="completed"); await send("a new way to say it",E[0],true); ok("new right answer: shown again",await st()==="shown",await st()); }
// changing one AI limit leaves the others alone
{ await as("boss"); const now=()=>one("select (to_jsonb(s)-'updated_at')::text from tutor_settings s"), was=await now(), cap=await one("select staff_daily_cap from tutor_settings");
  await q("select boss_tutor_settings('{\"paused\":false}')"); ok("pause alone changes no limit",await now()===was,await now()); await q("select boss_tutor_settings('{\"staff_daily_cap\":600}')"); ok("one limit changes",await one("select staff_daily_cap from tutor_settings")===600);
  await q("select boss_tutor_settings($1)",[JSON.stringify({staff_daily_cap:cap})]); ok("others stayed",await now()===was); await as(null); }
// message limits: an enrolled student can finish a started lesson, nothing more; own data copy; lesson usage; removed chats stay
{ const L=(await q("select n,exercises from tutor_lessons where tutor='echo' order by pos limit 2")), go=(c,l,k="lesson")=>one("select tutor_begin($1,$2,$3,'hello',false,null,$4)",[ids.b,c,l,k]), keep=await one("select row_to_json(s) from tutor_settings s"), enr=await q("select * from tutor_enrolments where user_id=$1",[ids.b]);
  await q("delete from tutor_conversations where user_id=$1",[ids.b]); await q("delete from tutor_attempts where user_id=$1",[ids.b]); await q("delete from tutor_progress where user_id=$1",[ids.b]);
  await q("update tutor_settings set daily_cap=3,monthly_cap=300"); await q("insert into tutor_enrolments(user_id,tutor,version) values ($1,'echo','anytime') on conflict (user_id,tutor) do update set version='anytime'",[ids.b]);
  let r=await go(null,L[0].n); const c=r.conversation; await go(c,null); await go(c,null); r=await go(c,null); ok("limit reached: started lesson goes on",r.conversation===c,r);
  ok("limit: another lesson is stopped",/today/.test((await go(null,L[1].n)).blocked)); ok("limit: open question is stopped",/today/.test((await go(null,L[0].n,"question")).blocked)); ok("limit: new chat in the same lesson",(await go(null,L[0].n)).conversation);
  await as("b"); const lim=await one("select tutor_limits()"); ok("page is told",lim.day_left===0&&lim.finish[0]===L[0].n,lim);
  await q("update tutor_access set paused_at=now() where user_id=$1",[ids.b]); ok("paused access stays paused",/paused/.test((await go(c,null)).blocked)); await q("update tutor_access set paused_at=null where user_id=$1",[ids.b]);
  await q("update tutor_enrolments set version=version where user_id=$1",[ids.b]); await q("create temp table enr as select * from tutor_enrolments where user_id='"+ids.b+"'"); await q("delete from tutor_enrolments where user_id=$1",[ids.b]); ok("not enrolled: stopped",/today/.test((await go(c,null)).blocked)); await q("insert into tutor_enrolments select * from enr");
  await q("insert into tutor_messages(conversation_id,user_id,role,body) select $1,$2,'user','x' from generate_series(1,40)",[c,ids.b]); ok("40 extra is the end",/today/.test((await go(c,null)).blocked));
  await q("update tutor_settings set daily_cap=200"); ok("a long chat goes on",(await go(c,null)).conversation===c); await q("update tutors set course_cap=5 where slug='echo'"); ok("course allowance: started lesson goes on only within 40",/included/.test((await go(c,null)).blocked)); await q("update tutors set course_cap=20 where slug='echo'"); ok("course allowance: started lesson",(await go(c,null)).conversation===c,1); ok("course allowance: other lesson",/included/.test((await go(null,L[1].n)).blocked)); await q("update tutors set course_cap=600 where slug='echo'");
  await as("b"); const d=await one("select my_learning_data()"); ok("data copy has chats",d.chats.length>0&&d.chats[0].messages.length>3); ok("data copy hides exam questions",!/SECRETNOTE|"task"|T aa1/.test(JSON.stringify(d))); await as("a"); ok("data copy is only your own",!JSON.stringify(await one("select my_learning_data()")).includes(c)); ok("usage: staff only",/Staff only/.test((await tryq("select staff_lesson_usage(90,false)")).e));
  await q("delete from tutor_messages where conversation_id=$1",[c]); await q("insert into tutor_messages(conversation_id,user_id,role,body,created_at) select $1,$2,'user','x',now()-interval '3 hours'+i*interval '3 minutes' from generate_series(0,15) i",[c,ids.b]); await as("boss"); const u=await one("select staff_lesson_usage(90,false)"); ok("usage: 16 messages in 45 minutes",u.sittings===1&&u.usual===16&&u.per45===16,u);
  await as("b"); await q("select tutor_delete_conversation($1)",[c]); await q("select tutor_cleanup()"); ok("removed chat stays as a record",(await one("select count(*)::int from tutor_messages where conversation_id=$1",[c]))===16);
  await q("delete from tutor_conversations where user_id=$1",[ids.b]); if(!enr.length) await q("delete from tutor_enrolments where user_id=$1",[ids.b]); await q("update tutor_settings set daily_cap=$1,monthly_cap=$2",[keep.daily_cap,keep.monthly_cap]); }
// extra time, void, unmarked, odd
await as("exa"); await q("select staff_exam_extra('b@t.test','echo',50,'needs more time')"); await db.exec(`insert into tutor_progress(user_id,lesson,exercise) select '${ids.b}',l.n,e->>'id' from tutor_lessons l, jsonb_array_elements(l.exercises) e where l.tutor='echo' on conflict do nothing`);
await as("b"); const b1=await one("select exam_start('echo','exam')"); ok("extra time 135 min",Math.abs((await one("select exam_paper($1)",[b1])).left-8100)<5); await q("update exam_sittings set deadline=now()-interval '2 minutes' where id=$1",[b1]); ok("time over",/closed/.test((await tryq("select exam_save($1,1,'late')",[b1])).e)); await q("select exam_submit($1)",[b1]);
for(let i=0;i<5;i++) await one("select exam_mark_begin($1,$2)",[ids.b,b1]); x=await one("select exam_mark_begin($1,$2)",[ids.b,b1]); ok("5 failures go to a person",x.blocked&&(await one("select status from exam_sittings where id=$1",[b1]))==="review",x);
await as("exa"); ok("cannot confirm unmarked",/Mark every/.test((await tryq("select staff_exam_confirm($1,'looks fine to me')",[b1])).e)); p=(await one("select staff_exam_office()")).papers[0]; for(const a of p.answers){ x=await tryq("select staff_grade_correct('exam',$1,'[true,true]','marked by a person')",[a.id]); if(x.e) ok("hand marking",false,x) } x=await tryq("select staff_exam_confirm($1,'looks fine to me')",[b1]); ok("marked by hand: pass",x.r&&x.r.decision==="pass"&&!x.r.unmarked,x);
ok("void a pass: boss only",/admin boss/.test((await tryq("select staff_exam_void($1,'the internet failed')",[b1])).e)); await as("boss"); await q("select staff_exam_void($1,'the internet failed')",[b1]); await as("b"); const b2=await one("select exam_start('echo','exam')"); ok("void does not count",b2&&b2!==b1); await q("select exam_submit($1)",[b2]); ok("odd text goes to a person",(await mark("b",b2,T,T,false,true))==="review");
ok("transcript",(await one("select my_transcript()")).courses.length===1); ok("forget",!(await tryq("select tutor_forget('echo')")).e);
await as("boss"); ok("quality",(await tryq("select staff_faculty_quality(90,false)")).r); x=await one("select staff_faculty_quality(90,false)"); console.log("   ",JSON.stringify(x[0])); x=await one("select exam_start('echo','exam')"); ok("staff is practice",await one("select practice from exam_sittings where id=$1",[x]));
x=await one("select boss_course_load('echo',$1)",[bank(" v2")]); ok("change closes exam and keeps versions",x.new_or_changed===9-0&&(await one("select open from course_exams"))===false||x.new_or_changed===8,x); ok("old paper keeps its words",(await one("select count(*)::int from exam_answers a join exam_questions q on q.id=a.question where q.version=1"))>0);
ok("versions kept",(await one("select count(*)::int from kept_versions where kind='course' and ref='echo'"))>=3);
// direct access as a signed-in student
await as("a"); await db.exec("set role authenticated"); for(const t of ["exam_questions","exam_answers","exam_sittings","grade_appeals","grade_corrections","course_exams","kept_versions","exam_extra_time","course_reviews","course_skills"]) ok("no direct "+t,(await tryq("select count(*) from public."+t)).e);
for(const f of ["staff_exam_office()","staff_exam_bank('echo')","staff_exam_find('b@t.test','because why')","staff_transcript('b@t.test','because why')","staff_faculty_quality(90,false)","exam_mark_begin(null,null)","grade_set('exam',null,null,'x')","course_load('echo','{}')","student_transcript('"+ids.b+"')","exam_result(null,'now')","certificate_check('"+ids.b+"','echo')"]) ok("refused "+f,(await tryq("select public."+f)).e); await db.exec("reset role");
await q("delete from auth.users where id=$1",[ids.a]); ok("account deletion removes it",(await one("select count(*)::int from exam_sittings where user_id=$1",[ids.a]))===0);
await db.exec(fs.readFileSync(M+"../rollback/20261218_academic_framework.sql","utf8")); ok("undo: functions the same",(await one(`select count(*)::int from (select signature,definition from backup_20261213b._functions full join (select p.oid::regprocedure::text sig, pg_get_functiondef(p.oid) d from pg_proc p where p.pronamespace='public'::regnamespace and p.prokind='f') n on n.sig=signature where d is distinct from definition and coalesce(signature,sig) !~ '^(boss_tutor_settings|tutor_cleanup|tutor_finish_lessons|tutor_limits|staff_lesson_usage|my_learning_data)') z`))===0); ok("undo: tables the same",(await one(`select count(*)::int from backup_20261213b.cols c full join (select table_name t,column_name k from information_schema.columns where table_schema='public') n on t=table_name and k=column_name where t is null or table_name is null`))===0);
console.log(bad?bad+" FAILED":"ALL PASSED"); process.exit(bad?1:0);
