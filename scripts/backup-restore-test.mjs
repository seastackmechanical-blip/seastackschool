// node scripts/backup-restore-test.mjs [file.ssb] [recovery-key.pem]   rebuilds the school from a backup in a throwaway Postgres on this computer and
// compares every table and function with the original. Never touches the live database. First: npm i --no-save @electric-sql/pglite
import fs from "fs"; import path from "path"; import {PGlite} from "@electric-sql/pglite"; import { HOME, key, open } from "./backup-lib.mjs";
const dir=path.join(HOME,"copies"), file=process.argv[2]||path.join(dir,fs.readdirSync(dir).filter(f=>f.endsWith(".ssb")).sort().pop()), d=open(fs.readFileSync(file),key(process.argv[3]||path.join(HOME,"keys/open.dpapi")));
const db=new PGlite(), T=d.tables; for(const v of Object.values(T)){ v.text=v.rows; v.rows=JSON.parse(v.rows) }
const  one=async s=>Object.values((await db.query(s)).rows[0])[0]; let bad=0; const no=(...a)=>{ bad++; console.log("PROBLEM",...a) };
// what a new Supabase project already has (here only small stand-ins)
const guess=(n,v)=>n==="id"||/_id$/.test(n)&&/^[0-9a-f-]{36}$/.test(v)?"uuid":typeof v==="boolean"?"boolean":typeof v==="number"?"numeric":v&&typeof v==="object"?"jsonb":/^\d{4}-\d\d-\d\dT/.test(v)?"timestamptz":"text";
const stand=t=>{ const all=[...new Set([...T[t].columns,...T[t].rows.flatMap(Object.keys)])]; return `create table ${t}(${all.map(c=>`"${c}" ${t==="storage.buckets"&&c==="id"?"text primary key":guess(c,T[t].rows.map(r=>r[c]).find(x=>x!=null))+(c==="id"?" primary key":"")}`).join(",")})`; };
await db.exec(`set timezone='UTC'; create role anon; create role authenticated; create role service_role; create schema auth; create schema storage; create schema extensions; create schema cron; create schema net; create schema vault;
 create function auth.uid() returns uuid language sql stable as 'select null::uuid'; create function auth.jwt() returns jsonb language sql stable as 'select null::jsonb'; create function auth.role() returns text language sql stable as 'select null::text';
 create function storage.foldername(name text) returns text[] language sql immutable as 'select string_to_array(name,''/'')'; create function storage.filename(name text) returns text language sql immutable as 'select name'; create function storage.extension(name text) returns text language sql immutable as 'select name'; set check_function_bodies=off;`);
for(const t of Object.keys(T).filter(x=>!x.startsWith("public."))) await db.exec(stand(t));
await db.exec(`create table storage.objects(id uuid,bucket_id text,name text,owner uuid,owner_id text,metadata jsonb); alter table storage.objects enable row level security;`);
// rows go in after the tables and before keys between tables, and before the triggers, so nothing is sent or changed on the way in
const late=d.ddl.findIndex(x=>/add constraint .* FOREIGN KEY/.test(x)), run=async x=>{ try{ await db.exec(x) }catch(e){ no(x.slice(0,110).replace(/\s+/g," "),"=>",e.message) } };
for(const x of d.ddl.slice(0,late)) await run(x);
for(const [t,v] of Object.entries(T)){ if(!v.count) continue; const [s,n]=t.split("."), cols=(s==="public"?v.columns:[...new Set([...v.columns,...v.rows.flatMap(Object.keys)])]).map(c=>`"${c}"`).join(",");
  try{ await db.query(`insert into ${s}."${n}"(${cols}) overriding system value select ${cols} from jsonb_populate_recordset(null::${s}."${n}",$1)`,[v.text]) }catch(e){ no("rows of",t,e.message) } }
for(const x of d.ddl.slice(late)) await run(x);
for(const x of (await db.query(`select table_name t,column_name c from information_schema.columns where table_schema='public' and is_identity='YES'`)).rows) await db.exec(`select setval(pg_get_serial_sequence('public."${x.t}"','${x.c}'),coalesce((select max("${x.c}") from public."${x.t}"),0)+1,false)`);
let rows=0; for(const [t,v] of Object.entries(T)){ const [s,n]=t.split("."); const h=await one(`select md5(coalesce(string_agg(j::text,',' order by j::text collate "C"),'')) from (select to_jsonb(x) j from ${s}."${n}" x) z`); rows+=v.count; if(h!==v.md5) no("table differs",t) }
await db.exec('set search_path to pg_catalog'); const fns=d.ddl.filter(x=>/^CREATE OR REPLACE FUNCTION/.test(x)), now=new Set((await db.query("select pg_get_functiondef(oid) d from pg_proc where pronamespace='public'::regnamespace and prokind='f'")).rows.map(r=>r.d)); fns.filter(f=>!now.has(f)).forEach(f=>no("function differs",f.slice(0,80)));
const pol=d.ddl.filter(x=>/^create policy/.test(x)).length, polNow=await one("select count(*)::int from pg_policies"); if(pol!==polNow) no("policies",pol,polNow);
const open1=await one("select count(*)::int from pg_class where relnamespace='public'::regnamespace and relkind='r' and not relrowsecurity"); if(open1) no(open1,"tables without row security");
for(const f of d.files) if(!f.data||Buffer.from(f.data,"base64").length!==f.size) no("file missing",f.bucket);
console.log(`${path.basename(file)}: ${Object.keys(T).length} tables, ${rows} rows, ${fns.length} functions, ${pol} access rules, ${d.files.length} files, ${(d.jobs||[]).length} timed jobs. ${bad?bad+" PROBLEMS":"RESTORED, EVERYTHING THE SAME"}`); process.exit(bad?1:0);
