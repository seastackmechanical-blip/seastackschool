// node scripts/backup-fetch.mjs   fetches today's encrypted backup, proves it opens and is complete, keeps 14 daily, 8 weekly and 12 monthly copies.
// Result of the last run: STATUS.txt in the backup folder. Nothing personal is printed.
import fs from "fs"; import path from "path"; import { createSign } from "crypto"; import { HOME, key, open } from "./backup-lib.mjs";
const URL_="https://xzmamfglxmjjxjsetuaa.supabase.co/functions/v1/db-backup", dir=path.join(HOME,"copies"), status=path.join(HOME,"STATUS.txt");
const tell=(ok,t)=>{ const line=`${ok?"OK":"FAILED"}  ${new Date().toLocaleString("en-CA")}  ${t}`; fs.writeFileSync(status,line+"\n"); fs.appendFileSync(path.join(HOME,"log.txt"),line+"\n"); console.log(line); process.exitCode=ok?0:1 };
// tells the school how it went, so it can warn the owner when a day is missed. A failed report never spoils a good copy.
const report=async x=>{ try{ const at=Date.now(), t=JSON.stringify(x), s=createSign("SHA256"); s.update(`seastackschool-backup:${at}:${t}`); const sig=s.sign({key:key(path.join(HOME,"keys/sign.dpapi")),dsaEncoding:"ieee-p1363"}).toString("base64");
  const r=await fetch(URL_,{method:"POST",headers:{"Content-Type":"application/json"},body:JSON.stringify({at,sig,report:t}),signal:AbortSignal.timeout(30000)}); if(!r.ok) throw Error(r.status) }catch(e){ console.log("The school was not told: "+e.message) } };
try{
  fs.mkdirSync(dir,{recursive:true}); const at=Date.now(), s=createSign("SHA256"); s.update("seastackschool-backup:"+at);
  const sig=s.sign({key:key(path.join(HOME,"keys/sign.dpapi")),dsaEncoding:"ieee-p1363"}).toString("base64");
  const r=await fetch(URL_,{method:"POST",headers:{"Content-Type":"application/json"},body:JSON.stringify({at,sig}),signal:AbortSignal.timeout(120000)});
  if(!r.ok) throw Error("the school answered "+r.status+" "+(await r.text()).slice(0,120));
  const buf=Buffer.from(await r.arrayBuffer()), d=open(buf,key(path.join(HOME,"keys/open.dpapi")));
  const t=Object.entries(d.tables), rows=t.reduce((n,x)=>n+x[1].count,0); if(t.some(([,x])=>JSON.parse(x.rows).length!==x.count)||!d.tables["auth.users"]?.count||d.ddl.length<100) throw Error("the copy is not complete");
  const name=`school-${new Date(at).toISOString().slice(0,10)}.ssb`, tmp=path.join(dir,name+".part"); fs.writeFileSync(tmp,buf); fs.renameSync(tmp,path.join(dir,name));
  // which copies to keep: the newest of each day, week and month
  const all=fs.readdirSync(dir).filter(f=>/^school-\d{4}-\d\d-\d\d\.ssb$/.test(f)).sort().reverse(), keep=new Set(), pick=(n,f)=>{ const seen=new Set(); for(const x of all){ const k=f(new Date(x.slice(7,17)+"T00:00Z")); if(!seen.has(k)&&seen.size<n){ seen.add(k); keep.add(x) } } };
  pick(14,x=>+x); pick(8,x=>Math.floor((x/864e5+3)/7)); pick(12,x=>x.toISOString().slice(0,7)); all.filter(f=>!keep.has(f)).forEach(f=>fs.unlinkSync(path.join(dir,f)));
  tell(true,`${name}: ${t.length} tables, ${rows} rows, ${d.files.length-d.missing_files.length} files, ${(buf.length/1e6).toFixed(2)} MB. ${keep.size} copies kept.${d.missing_files.length?` ${d.missing_files.length} FILES MISSING.`:""}`);
  await report({ok:!d.missing_files.length,tables:t.length,rows,mb:+(buf.length/1e6).toFixed(2),note:d.missing_files.length?d.missing_files.length+" files missing":""});
}catch(e){ tell(false,e.message); await report({ok:false,note:String(e.message).slice(0,160)}) }
