/* ---------- Examinations: the student's paper, results and appeals, and the staff desk ----------
   One page for every course: #/exam/<course>. Hidden with the rest of Seastack AI School until SC_LIVE.
   The AI teacher is not on this page. It only marks, after the paper is handed in (functions/ai-tutor/exam.js).
   Every rule (time, attempts, who may see what) is enforced in the database; this file only draws. */
var X = { slug:"", st:null, paper:null, i:0, ask:"", sure:false, busy:false, saved:"", open:"" };
const xDay = x => x?new Date(/^\d{4}-\d\d-\d\d$/.test(x)?x+"T12:00":x).toLocaleDateString(undefined,{day:"numeric",month:"short",year:"numeric"}):"";
const xKey = (id,pos) => `exam:${id}:${pos}`;
const xHere = () => routeName()==="exam";
const xDraw = () => { if(xHere()) render() };

async function xLoad(slug){
  X.slug=slug; X.st=null; X.paper=null;
  const r=await sb.rpc("exam_state",{p_tutor:slug});
  X.st=r.error?{error:r.error.message}:r.data;
  const now=((X.st||{}).sittings||[]).find(s=>["open","marking","review"].includes(s.status));
  if(now) await xOpen(now.id); else xDraw();
}
async function xOpen(id){
  const r=await sb.rpc("exam_paper",{p_sitting:id}); if(r.error) return toast(r.error.message);
  X.paper=r.data; X.i=0; X.sure=false; X.ask=""; X.saved=""; X.end=Date.now()+r.data.left*1000;
  // answers typed while the connection was down are still on this device
  if(r.data.status==="open") for(const a of r.data.answers){ const k=scMem(xKey(id,a.pos)); if(k){ a.answer=k; xSave(a.pos) } }
  xDraw(); scrollTo(0,0);
  if(r.data.status==="open"&&!r.data.left) xHand();
}
async function xStart(kind,project){
  if(X.busy) return; X.busy=true;
  const r=await sb.rpc("exam_start",{p_tutor:X.slug,p_kind:kind,p_project:project||null}); X.busy=false;
  if(r.error) return toast(r.error.message); await xLoad(X.slug);
}
let xTimers={};
function xType(pos,v){
  const a=X.paper.answers.find(x=>x.pos===pos); a.answer=v; scMem(xKey(X.paper.id,pos),v);
  clearTimeout(xTimers[pos]); xTimers[pos]=setTimeout(()=>xSave(pos),900); xSay("Saving…");
}
function xSay(t){ X.saved=t; const e=document.querySelector("[data-xsaved]"); if(e) e.textContent=t }
async function xSave(pos){
  clearTimeout(xTimers[pos]); delete xTimers[pos];
  const p=X.paper, a=p.answers.find(x=>x.pos===pos), v=a.answer, r=await sb.rpc("exam_save",{p_sitting:p.id,p_pos:pos,p_answer:v});
  if(r.error){ xSay(/closed|long/.test(r.error.message)?r.error.message:"Not saved yet. Your answer is kept on this device."); return false }
  if(a.answer===v) scMem(xKey(p.id,pos),""); xSay("Saved"); return true;
}
async function xHand(){
  if(X.busy) return; X.busy=true; const p=X.paper;
  for(const a of p.answers) if(xTimers[a.pos]||scMem(xKey(p.id,a.pos))) if(!await xSave(a.pos)&&Date.now()<X.end){ X.busy=false; return toast("One answer is not saved yet. Check your connection and try again.") }
  const r=await sb.rpc("exam_submit",{p_sitting:p.id}); X.busy=false;
  if(r.error) return toast("Not handed in yet. Check your connection and try again.");
  p.answers.forEach(a=>scMem(xKey(p.id,a.pos),"")); p.status="marking"; xDraw(); xMark();
}
async function xMark(){
  if(X.busy) return; X.busy=true; X.err=""; xDraw(); const id=X.paper.id;
  const r=await sb.functions.invoke(SC_FN,{body:{action:"exam_mark",sitting:id}}); X.busy=false;
  if(r.error||!r.data||!r.data.ok) X.err=(r.data&&(r.data.blocked||r.data.error))||"We could not mark it just now. Your answers are safe.";
  if(X.slug&&xHere()){ const e=X.err; await xLoad(X.slug); X.err=e; if(!X.paper) { const s=X.st.sittings.find(s=>s.id===id); if(s) await xOpen(id) } else xDraw() }
}
async function xAppeal(e,kind,id){
  e.preventDefault(); const r=await sb.rpc("grade_appeal",{p_kind:kind,p_target:id,p_reason:new FormData(e.target).get("why")});
  if(r.error) return toast(r.error.message); toast("Sent. A person will check this mark.");
  X.ask=""; if(kind==="exam") xOpen(X.paper.id); else scRecord(SC.rec.slug);
}
const xAppealForm = (kind,id) => `<form class="stack" style="gap:8px;max-width:620px" onsubmit="xAppeal(event,'${kind}','${id}')"><label for="xw">What do you think is wrong with this mark?</label><textarea id="xw" name="why" rows="3" required minlength="10" maxlength="1000" style="width:100%;font:inherit;padding:12px;border:1px solid var(--edge);border-radius:12px"></textarea><p class="sub sm">It is free, and it never lowers your mark.</p><button class="b s" style="align-self:flex-start">Ask a person to check</button></form>`;
const xAppealNote = a => `<p class="sub"><b>${{open:"A person is checking this mark.",upheld:"Checked: your mark was changed.",partly:"Checked: part of your mark was changed.",declined:"Checked: the mark stays."}[a.status]}</b>${a.reply?` ${esc(a.reply)}`:""}</p>`;
const xAgain = (a,id) => X.ask===id?xAppealForm("exam",id):`${xAppealNote(a)}${a.again?`<button type="button" class="b s g" style="align-self:flex-start" onclick="X.ask='${id}';xDraw()">Ask a different person to check</button>`:""}`;

// one clock for the page: it changes only the time, so typing is never disturbed
setInterval(()=>{
  const p=X.paper, e=document.querySelector("[data-xclock]"); if(!p||p.status!=="open"||p.kind!=="exam"||!xHere()) return;
  const s=Math.max(0,Math.round((X.end-Date.now())/1000)), h=Math.floor(s/3600);
  if(e){ e.textContent=(h?h+" h ":"")+Math.floor(s%3600/60)+" min"+(s<300?" "+s%60+" s":"")+" left"; e.style.color=s<300?"#a3273f":"" }
  if(!s&&!X.busy) xHand();
},1000);

function xTask(t){ return `<p style="white-space:pre-wrap;max-width:70ch">${esc(t)}</p>` }
function xPaper(c){
  const p=X.paper, n=p.answers.length, a=p.answers[Math.min(X.i,n-1)], blank=p.answers.filter(x=>!x.answer.trim()).length, ex=p.kind==="exam", max=ex?3000:8000;
  return `<section class="band" style="padding-block:32px"><div class="in" style="gap:22px;max-width:860px">
    <div class="row" style="justify-content:space-between"><h1 style="font-size:clamp(1.6rem,3.4vw,2.3rem)">${ex?"Final examination":"Practical project"}</h1><b data-xclock role="timer">${ex?"":`Hand in by ${xDay(p.deadline)}`}</b></div>
    ${p.practice?`<span class="note"><b>Staff practice.</b> This does not count for a certificate.</span>`:""}
    ${n>1?`<nav class="row" style="gap:6px" aria-label="Questions">${p.answers.map((x,i)=>`<button type="button" class="b s ${i===X.i?"":"g"}" style="min-width:44px;padding:0 10px" ${i===X.i?'aria-current="step"':""} aria-label="Question ${i+1}${x.answer.trim()?", answered":""}" onclick="X.i=${i};X.sure=false;xDraw()">${i+1}${x.answer.trim()?" ✓":""}</button>`).join("")}</nav>`:""}
    <div class="card stack" style="gap:16px"><div class="row" style="justify-content:space-between"><h2 style="font-size:1.35rem">${n>1?`Question ${X.i+1} of ${n}`:"Your project"}</h2><span class="sub">${a.points} points</span></div>${xTask(a.task)}
      ${a.criteria?`<div><b>It is marked on these points</b><ul class="need">${a.criteria.map(x=>`<li>${esc(x)}</li>`).join("")}</ul></div>`:""}
      <label class="sub" for="xa">Your answer</label><textarea id="xa" data-k="x${a.pos}" rows="${ex?9:18}" maxlength="${max}" oninput="xType(${a.pos},this.value)" style="width:100%;font:inherit;padding:14px;border:1px solid var(--edge);border-radius:14px;resize:vertical">${esc(a.answer)}</textarea>
      <div class="row" style="justify-content:space-between"><span class="sub sm" data-xsaved role="status">${esc(X.saved||"Saved to your account as you type.")}</span><div class="row">${X.i>0?`<button type="button" class="b s g" onclick="X.i--;xDraw()">Back</button>`:""}${X.i<n-1?`<button type="button" class="b s" onclick="X.i++;xDraw()">Next question</button>`:""}</div></div></div>
    ${X.sure?`<div class="card stack" role="alertdialog" aria-label="Hand in" style="gap:12px;border-color:var(--purple)"><b>${blank?`${blank} of ${n} ${n>1?"questions have":"has"} no answer. Hand in anyway?`:"Hand in now? You cannot change your answers after this."}</b><div class="row"><button type="button" class="b s" ${X.busy?"disabled":""} onclick="xHand()">Yes, hand in</button><button type="button" class="b s g" onclick="X.sure=false;xDraw()">Keep working</button></div></div>`:`<button type="button" class="b g" style="align-self:flex-start" onclick="X.sure=true;xDraw()">Finish and hand in</button>`}
    <p class="sub sm">${ex?"Work alone and write your own answers. Your notes, a calculator and a dictionary are fine. Do not use an AI. Your AI teacher is closed until you hand in.":"You may use AI for your project. Say what it did and what you did."}</p></div></section>`;
}
function xResult(c){
  const p=X.paper, r=p.result, pass=r.decision==="pass", weak=r.skills.filter(s=>s.pct<100).sort((a,b)=>a.pct-b.pct).slice(0,3), can=new Date(p.appeal_until)>new Date();
  return `<section class="band" style="padding-block:40px"><div class="in" style="gap:28px;max-width:860px"><a class="txt" href="#/exam/${c.slug}" onclick="X.paper=null;xDraw();return false">All results</a>
    <div class="stack"><h1 style="font-size:clamp(2rem,4.6vw,3.2rem)">${pass?"Passed":"Further study"}: ${r.score}%</h1><p class="sub">${p.kind==="exam"?"Final examination":"Practical project"}${p.practice?". Staff practice, it does not count for a certificate":""}. An AI marked it twice. A person can correct any mark.</p></div>
    <div class="cols" style="--n:${p.kind==="exam"?3:1}">${r.skills.map(s=>`<div class="card stack" style="gap:6px"><h3>${esc(s.name)}</h3><p>${s.met} of ${s.points} points</p></div>`).join("")}</div>
    ${pass||!weak.length?"":`<div><b>Study next</b><ul class="need">${weak.map(s=>`<li>${esc(s.name)}: ${(s.lessons||[]).map(l=>`<a href="#/classroom/${c.slug}/${l}">lesson ${l}</a>`).join(", ")}</li>`).join("")}</ul></div>`}
    <h2 style="font-size:1.6rem">Your answers</h2>
    ${p.answers.map(a=>`<details class="q"><summary>${p.kind==="exam"?`Question ${a.pos}`:"Your project"}: ${a.marks.filter(m=>m.met).length} of ${a.marks.length} points${a.corrected?", corrected by a person":""}</summary><div class="stack" style="margin-top:12px">${xTask(a.task)}<div style="background:var(--sand);border-radius:12px;padding:14px;white-space:pre-wrap">${a.answer.trim()?esc(a.answer):"No answer"}</div>
      <ul class="need">${a.marks.map(m=>`<li>${m.met?"Met":"Not met"}: ${esc(m.name)}</li>`).join("")}</ul>${a.comment?`<p class="sub">${esc(a.comment)}</p>`:""}
      ${a.appeal?xAgain(a.appeal,a.id):a.marks.every(m=>m.met)||!can?"":X.ask===a.id?xAppealForm("exam",a.id):`<button type="button" class="b s g" style="align-self:flex-start" onclick="X.ask='${a.id}';xDraw()">I think this mark is wrong</button>`}</div></details>`).join("")}</div></section>`;
}
function xHome(c){
  const s=X.st, r=s.rules, past=k=>s.sittings.filter(x=>x.kind===k&&x.status==="decided"), passed=k=>past(k).some(x=>!x.practice&&x.result.decision==="pass"), can=s.staff||(s.open&&s.lessons_done), handed=past("exam").some(x=>!x.practice);
  const rows=k=>past(k).map(x=>`<li><button type="button" class="txt" style="border:0;background:none;font:inherit;color:#5a3bb0;font-weight:700;cursor:pointer;min-height:44px;padding:0" onclick="xOpen('${x.id}')">${xDay(x.decided_at)}: ${x.result.decision==="pass"?"Passed":"Further study"}, ${x.result.score}%${x.practice?" (staff practice)":""}</button></li>`).join("");
  return `<section class="band lav" style="padding-block:clamp(36px,5vw,64px)"><div class="in" style="gap:18px"><a class="txt" href="#/course/${c.slug}">${esc(c.subject)}</a><h1 style="font-size:clamp(2.2rem,5vw,3.8rem)">Final examination and project</h1><p class="big sub">Show what you can do in situations you have not seen before. Your AI teacher cannot help during the examination.</p>${s.open?"":`<span class="note"><b>Not open to students yet.</b> ${s.staff?"You can try it as staff.":""}</span>`}</div></section>
  <section class="band" style="padding-block:clamp(36px,5vw,64px)"><div class="in"><div class="cols" style="--n:2">
    <div class="card stack"><h2 style="font-size:1.6rem">Examination</h2><ul class="need"><li>${r.questions} written questions, ${r.time_limit_min} minutes</li><li>Pass mark ${r.pass_mark}%, and at least ${r.min_per_skill}% in every skill</li><li>Up to ${r.max_attempts} attempts, ${r.retake_wait_days} days apart, with new questions</li></ul>${rows("exam")?`<ul style="list-style:none;margin:0;padding:0">${rows("exam")}</ul>`:""}
      ${passed("exam")&&!s.staff?`<b>You have passed this.</b>`:can?X.sure?`<p><b>The clock starts now and does not stop. Start?</b></p><div class="row"><button type="button" class="b s" onclick="X.sure=false;xStart('exam')">Start the examination</button><button type="button" class="b s g" onclick="X.sure=false;xDraw()">Not now</button></div>`:`<button type="button" class="b" style="align-self:flex-start" onclick="X.sure=true;xDraw()">Start the examination</button>`:`<p class="sub">${s.lessons_done?"Opens when the school opens.":"Pass every exercise in all lessons first."}</p>`}</div>
    ${r.project_required?`<div class="card stack"><h2 style="font-size:1.6rem">Project</h2><ul class="need"><li>Choose one of ${(s.projects||[]).length||"several"} projects</li><li>${r.project_days} days to finish</li><li>${r.project_pass_mark===100?"Every marking point must be met":`Pass mark ${r.project_pass_mark}%`}. You can send it again</li></ul>${rows("project")?`<ul style="list-style:none;margin:0;padding:0">${rows("project")}</ul>`:""}
      ${passed("project")&&!s.staff?`<b>You have passed this.</b>`:can&&(handed||s.staff)?(s.projects||[]).map((p,i)=>`<details class="q"><summary>Project ${i+1}</summary><div class="stack" style="margin-top:10px">${xTask(p.task)}<div><b>Marking points</b><ul class="need">${p.criteria.map(x=>`<li>${esc(x)}</li>`).join("")}</ul></div><button type="button" class="b s" style="align-self:flex-start" onclick="xStart('project','${esc(p.code)}')">Choose this project</button></div></details>`).join(""):`<p class="sub">Opens after you hand in the examination.</p>`}</div>`:""}</div>
    <div class="stack"><h2 style="font-size:1.9rem">What is tested</h2><ul class="need">${s.skills.map(k=>`<li><b>${esc(k.name)}.</b> ${esc(k.can_do)}</li>`).join("")}</ul></div>
    <div class="stack"><h2 style="font-size:1.9rem">Your certificate</h2><ul class="need">${s.certificate.conditions.map(k=>`<li>${esc(k.label)}: <b>${k.ok?"done":"not yet"}</b></li>`).join("")}</ul><p class="sub">It says you completed this course at Seastack AI School. It is not a degree or an accredited qualification.</p></div></div></section>`;
}
function scExam(slug){
  const c=scCourse(slug); if(!c) return scMsg("Course not found","This course is not open.");
  if(!SC.st.state.signed_in) return scMsg("Sign in first","Your examination is saved to your account.",`<a class="b" href="#/account">Sign in</a>`);
  if(X.slug!==slug){ xLoad(slug); }
  const wrap=h=>`<div class="sc">${scHead()}${h}${X.paper&&X.paper.status==="open"?"":scFoot()}</div>`, s=X.st, p=X.paper;
  if(!s) return wrap(`<section class="band"><div class="in"><p>Loading…</p></div></section>`);
  if(s.error||!s.ready) return scMsg("No examination yet",s.error?esc(s.error):"The examination for this course is being prepared.",`<a class="b" href="#/course/${esc(slug)}">Back to the course</a>`);
  if(!p) return wrap(xHome(c));
  if(p.status==="open") return wrap(xPaper(c));
  if(p.status==="decided") return wrap(xResult(c));
  return wrap(`<section class="band"><div class="in"><h1 style="font-size:clamp(2rem,4.6vw,3.2rem)">${p.status==="review"?"A person is checking your paper":"Handed in"}</h1><p class="big sub" role="status">${p.status==="review"?"The marking was not certain enough to decide by itself. Your answers are safe, and your result will appear here.":X.busy?"Your paper is being marked. This takes a minute or two.":esc(X.err||"Your paper is waiting to be marked.")}</p>${p.status==="marking"&&!X.busy?`<button type="button" class="b" style="align-self:flex-start" onclick="xMark()">Mark my paper</button>`:""}</div></section>`);
}

/* ---------- the academic reviewer's page: one course, no students ---------- */
const X_CHECKS = [["accurate","The content is correct"],["outcome","It teaches what it promises"],["exercises","The exercises and marking points are fair"],["age","It suits the age group"],["clear","It is clear"]];
async function xRev(){ const r=await sb.rpc("reviewer_home"); X.rev=r.error?{error:r.error.message}:r.data; render() }
async function xPack(slug){ X.pack={slug}; const r=await sb.rpc("reviewer_pack",{p_tutor:slug}); X.pack={slug,...(r.error?{error:r.error.message}:r.data)}; render() }
async function xReviewSend(e,n,v){
  e.preventDefault(); const f=new FormData(e.target), r=await sb.rpc("reviewer_decide",{p_tutor:X.pack.slug,p_lesson:n,p_version:v,p:{decision:f.get("decision"),notes:f.get("notes"),checks:f.getAll("c")}});
  if(r.error) return toast(r.error.message); toast("Decision saved"); xPack(X.pack.slug);
}
function xReview(slug){
  const wrap=h=>`<div class="sc">${scHead()}${h}</div>`, wait=wrap(`<section class="band"><div class="in"><p>Loading…</p></div></section>`), v=X.rev;
  if(!A.user) return scMsg("Sign in first","This page is for an academic reviewer.",`<a class="b" href="#/account">Sign in</a>`);
  if(X.revWho!==A.user.id){ X.revWho=A.user.id; X.rev=X.pack=null; xRev(); return wait }
  if(!v) return wait;
  if(v.error||!v.courses.length) return scMsg("Nothing to review",v.error?esc(v.error):"This page is for an academic reviewer who was given access.");
  if(!v.two_step) return twoStepPage();
  if(!slug) return wrap(`<section class="band"><div class="in"><h1 style="font-size:clamp(2rem,4.6vw,3.2rem)">Academic review</h1><p class="big sub">Read a course and record your decision. You never see a student here.</p>${v.courses.map(c=>`<div class="card stack"><h3>${esc(c.subject)}</h3><p class="sub">${esc(c.teacher)}, AI teacher.${c.until?` Your access ends on ${xDay(c.until)}.`:""}</p><a class="b s" style="align-self:flex-start" href="#/review/${esc(c.slug)}">Open the course</a></div>`).join("")}</div></section>`);
  if(!X.pack||X.pack.slug!==slug){ xPack(slug); return wait }
  const p=X.pack; if(p.error) return scMsg("Not open to you",esc(p.error)); if(!p.lessons) return wait;
  const mine=!!(v.courses.find(c=>c.slug===slug)||{}).until, li=a=>`<ul class="need">${a.map(x=>`<li>${esc(x)}</li>`).join("")}</ul>`, note=t=>t?`<p class="sub"><b>Note for markers:</b> ${esc(t)}</p>`:"";
  const was=w=>`<p><b>${!w?"Not reviewed":!w.current?"Changed since the last review":w.decision==="approved"?`Approved by ${esc(w.reviewer)}, ${xDay(w.on)}`:`Changes asked for by ${esc(w.reviewer)}, ${xDay(w.on)}`}</b>${w&&w.notes?`: ${esc(w.notes)}`:""}</p>`;
  const form=(n,ver,checks)=>mine?`<form class="stack" onsubmit="xReviewSend(event,${n},'${esc(ver)}')">${checks?X_CHECKS.map(([k,t])=>`<label style="display:flex;gap:10px;min-height:44px;align-items:center"><input type="checkbox" name="c" value="${k}"> ${t}</label>`).join(""):""}<label class="f">Notes<textarea name="notes" rows="3" maxlength="2000" style="width:100%;box-sizing:border-box"></textarea></label><label class="f">Decision<select name="decision" style="width:100%;box-sizing:border-box;min-height:48px;font:inherit"><option value="changes">Changes needed</option><option value="approved">Approved</option></select></label><button class="b s" style="align-self:flex-start">Save my decision</button></form>`:`<p class="sub">Only the appointed reviewer can record a decision here.</p>`;
  const word=x=>typeof x==="string"?`<p style="white-space:pre-wrap;max-width:70ch">${esc(x)}</p>`:x?`<pre class="code" style="white-space:pre-wrap">${esc(JSON.stringify(x,null,1))}</pre>`:"";
  return wrap(`<section class="band" style="padding-block:40px"><div class="in" style="max-width:860px;gap:24px"><a class="txt" href="#/review">All courses</a><h1 style="font-size:clamp(2rem,4.6vw,3.2rem)">${esc(p.subject)}</h1><p class="sub">Please do not copy or share the questions. Opening this page is recorded.</p>
    <h2 style="font-size:1.7rem">What students must be able to do</h2><ul class="need">${p.skills.map(k=>`<li><b>${esc(k.name)}.</b> ${esc(k.can_do)} Lessons ${k.lessons.join(", ")}</li>`).join("")}</ul>
    <h2 style="font-size:1.7rem">Lessons</h2>${p.lessons.map(l=>`<details class="q"><summary>Lesson ${l.pos}: ${esc(l.title)}${l.review&&l.review.current?l.review.decision==="approved"?" (approved)":" (changes asked for)":""}</summary><div class="stack" style="margin-top:12px">${was(l.review)}<b>What the AI teacher is told to teach</b>${word(l.teach)}<b>On the board</b>${word((l.steps||{}).explain)}${scShow((l.steps||{}).show)}
      <b>Exercises</b>${(l.exercises||[]).concat(l.steps&&l.steps.improve?[l.steps.improve]:[]).map(x=>`<div>${word(x.task)}${li(x.criteria)}</div>`).join("")}<b>New situations, given after a hard start</b>${l.challenges.map(x=>`<div>${word(x.task)}${li(x.criteria)}${note(x.note)}</div>`).join("")||`<p class="sub">None yet.</p>`}${form(l.n,l.version,true)}</div></details>`).join("")}
    <h2 style="font-size:1.7rem">Examination and projects</h2>${was(p.review)}<p>${p.rules.time_limit_min} minutes. Pass mark ${p.rules.pass_mark}%, and ${p.rules.min_per_skill}% in each skill. Up to ${p.rules.max_attempts} attempts, ${p.rules.retake_wait_days} days apart.</p>
    ${p.questions.map(q=>`<details class="q"><summary>${q.kind==="project"?"Project":"Question"} ${esc(q.code)}</summary><div class="stack" style="margin-top:12px">${word(q.task)}${li(q.criteria)}${note(q.note)}</div></details>`).join("")}${form(null,p.version,false)}</div></section>`);
}

/* ---------- transcript and memory: shown with the student's record on the course page ---------- */
async function xTranscript(){ const r=await sb.rpc("my_transcript"); if(r.error) return toast(r.error.message); SC.trans=r.data; render() }
function xTranscriptView(j){
  return j.courses.length?j.courses.map(c=>`<div class="card stack" style="gap:8px"><h3>${esc(c.course)}</h3><p class="sub">Taught by ${esc(c.teacher)}, an AI teacher. Course version ${esc(c.studied_version)}</p><p>Lessons completed: ${c.completed} of ${c.lessons}. Understanding shown: ${c.shown} of ${c.lessons}.</p>
    ${c.results.map(r=>`<p><b>${r.kind==="exam"?"Examination":"Project"}, ${xDay(r.on)}:</b> ${r.decision==="pass"?"Passed":"Further study"}, ${r.score}%${r.practice?" (staff practice, does not count)":""}</p>${r.kind==="exam"?`<p class="sub sm">${r.skills.map(s=>`${esc(s.name)} ${s.pct}%`).join(" · ")}</p>`:""}`).join("")||`<p class="sub">No examination results yet.</p>`}
    <p>${c.certificate?c.certificate.withdrawn?"Certificate withdrawn":`Certificate issued ${xDay(c.certificate.on)}: <a href="#/certificate/${c.certificate.id}">check it here</a>`:"No certificate yet"}</p></div>`).join("")+`<p class="sub sm">A record of study at Seastack AI School. It is not a degree or an accredited qualification.</p>`:`<p class="sub">Nothing to show yet.</p>`;
}
async function xCopy(){
  const r=await sb.rpc("my_learning_data"); if(r.error) return toast(r.error.message);
  const a=document.createElement("a"); a.href=URL.createObjectURL(new Blob([JSON.stringify(r.data,null,2)],{type:"application/json"})); a.download="my-seastack-ai-school-data.json"; document.body.append(a); a.click(); a.remove(); setTimeout(()=>URL.revokeObjectURL(a.href),9e3); toast("Saved to your downloads");
}
async function xForget(slug){
  const r=await sb.rpc("tutor_forget",{p_tutor:slug}); if(r.error) return toast(r.error.message);
  Object.keys(localStorage).filter(k=>k.startsWith(`sc:${(A.user&&A.user.id)||"-"}:`)&&!k.includes(":exam:")).forEach(k=>localStorage.removeItem(k));
  SC.draft={}; SC.key=""; SC.step=0; X.open=""; toast("Cleared"); scRecord(slug);
}
function xRecordExtras(slug){
  const c=scCourse(slug), nm=esc(c.teacher.name);
  return `<div class="row"><a class="b s" href="#/exam/${slug}">Examination and project</a><button type="button" class="b s g" onclick="SC.trans?(SC.trans=null,render()):xTranscript()">${SC.trans?"Hide transcript":"See my transcript"}</button></div>${SC.trans?xTranscriptView(SC.trans):""}
    <details class="more"><summary>Your privacy: what ${nm} remembers, and your data</summary><div class="stack" style="margin-top:10px"><p>To fit the lessons to you, ${nm} keeps your place in each lesson, unfinished answers, private notes, and how well each lesson is going. Clearing this does not delete your results.</p>${X.open==="forget"?`<p><b>Clear your unfinished answers, notes and place in every lesson of this course? This cannot be undone.</b></p><div class="row"><button type="button" class="b s" onclick="xForget('${slug}')">Yes, clear it</button><button type="button" class="b s g" onclick="X.open='';render()">Keep it</button></div>`:`<button type="button" class="b s g" style="align-self:flex-start" onclick="X.open='forget';render()">Clear what ${nm} remembers</button>`}<p>You can also take a copy of everything the AI School keeps about your learning: chats, marks, notes, results and certificates. It comes as one file that any text program can open.</p><button type="button" class="b s g" style="align-self:flex-start" onclick="xCopy()">Download my learning data</button></div></details>`;
}

/* ---------- staff: the examinations desk and teaching quality (Manage accounts, AI teachers) ---------- */
async function xDeskLoad(){ const r=await sb.rpc("staff_exam_office"), w=r.error?{}:await sb.rpc("staff_pass_removals"); T.desk=r.error?{error:r.error.message}:{...r.data,removals:w.data||[]}; render() }
async function xDo(f,a,ok){ const r=await sb.rpc(f,a); if(r.error){ toast(r.error.message); return false } toast(r.data&&r.data.second_person?"Nothing changed yet. This would take away a pass, so a second person has to agree.":ok); T.papers=null; xDeskLoad(); return true }
async function xBank(slug){ if(T.bank&&T.bank.slug===slug){ T.bank=null; return render() } const r=await sb.rpc("staff_exam_bank",{p_tutor:slug}); if(r.error) return toast(r.error.message); T.bank={slug,q:r.data}; render() }
async function xFind(e){ e.preventDefault(); const f=new FormData(e.target), r=await sb.rpc("staff_exam_find",{p_email:f.get("email"),p_reason:f.get("reason")}); if(r.error) return toast(r.error.message); T.papers=r.data; render() }
const xMet = f => f.getAll("i").map(i=>!!f.get("m"+i));
function xFix(e,id){ e.preventDefault(); const f=new FormData(e.target); xDo("staff_grade_correct",{p_kind:"exam",p_target:id,p_met:xMet(f),p_reason:f.get("reason")},"Mark corrected") }
function xDecide(e,id){ e.preventDefault(); const f=new FormData(e.target); xDo("staff_appeal_decide",{p_id:id,p_outcome:f.get("outcome"),p_met:xMet(f),p_reply:f.get("reply")},"Decision saved") }
const xBoxes = (marks,ai) => marks.map((m,i)=>`<label class="small" style="display:flex;gap:8px;align-items:flex-start;padding:4px 0"><input type="hidden" name="i" value="${i}"><input type="checkbox" name="m${i}" ${m.met?"checked":""}><span>${esc(m.name)}${ai&&ai[i]&&ai[i].first!==ai[i].second?` <b>(the two markings disagree)</b>`:""}</span></label>`).join("");
const xShow = a => `<p class="small" style="white-space:pre-wrap"><b>Task:</b> ${esc(a.task||"")}</p><div class="small" style="background:#f3edf7;border-radius:8px;padding:10px;white-space:pre-wrap"><b>The student wrote</b><br>${esc(a.answer||"Not kept (the chat was deleted)")}</div>${a.note?`<p class="small muted"><b>Note for markers:</b> ${esc(a.note)}</p>`:""}`;
const xPaperCard = p => `<details style="border-top:1px solid #e2d9e9;padding:8px 0"><summary style="min-height:44px;cursor:pointer"><b>${esc(p.course)}</b>, ${p.kind==="exam"?"examination":"project"}${p.practice?" (staff practice)":""}: ${p.status==="decided"||!p.status?"":esc(p.status)+", "}${p.result?`${p.result.score==null?"no score":p.result.score+"%"}${p.result.unmarked?", needs marking by a person":""}${p.result.odd?", unusual text in an answer":""}${p.result.concern?", <b>the student may need help</b>":""}`:"not marked"}</summary>
  ${(p.answers||[]).map(a=>`<form onsubmit="xFix(event,'${a.id}')" style="border-top:1px dashed #e2d9e9;padding:10px 0"><b class="small">Answer ${a.pos}</b>${xShow(a)}${a.marks?xBoxes(a.marks,a.ai)+`<label class="field">Reason for a correction<input name="reason" required minlength="10" maxlength="500"></label><button class="btn ghost sm">Save corrected mark</button>`:""}</form>`).join("")}
  ${p.status&&p.status!=="review"?"":`<form onsubmit="event.preventDefault();xDo('staff_exam_confirm',{p_sitting:'${p.id}',p_reason:this.reason.value},'Result given')"><label class="field">What you checked<input name="reason" required minlength="10" maxlength="500"></label><button class="btn sm">Give the result with these marks</button></form>`}
  <form onsubmit="event.preventDefault();xDo('staff_exam_void',{p_sitting:'${p.id}',p_reason:this.reason.value},'This paper no longer counts')" style="margin-top:8px"><label class="field">Set this paper aside (something broke, or another attempt was agreed). Reason<input name="reason" required minlength="10" maxlength="500"></label><button class="btn ghost sm">Set aside</button></form></details>`;
function examBox(){
  const head=`<div class="box" style="margin-top:16px"><h3 style="margin-top:0">Examinations</h3>`;
  if(!T.desk){ xDeskLoad(); return head+`<p class="small muted">Loading…</p></div>` }
  const d=T.desk; if(d.error) return /staff only/i.test(d.error)?"":head+`<div class="notice">${esc(d.error)}</div></div>`;
  const h=t=>`<h4 style="margin:16px 0 6px">${t}</h4>`;
  if(A.boss&&!T.rev) sb.rpc("reviewer_home").then(x=>{ T.rev=x.data||{reviewers:[]}; render() });
  return head+(d.courses.map(c=>{ const r=c.review; return `<div style="border:1px solid #e2d9e9;border-radius:10px;padding:12px;margin-bottom:10px"><b>${esc(c.subject)}</b> <span class="tag ${c.open?"ok":""}">${c.open?"Open to students":"Closed to students"}</span> <span class="tag">${!r?"Not reviewed":!r.current?"Changed since review":r.decision==="approved"?"Approved":"Changes asked for"}</span>
      <p class="small">${c.skills.map(s=>`${esc(s.name)}: ${s.questions}`).join(" · ")} questions. Projects: ${c.projects}. ${c.time_limit_min} minutes, pass mark ${c.pass_mark}%, ${c.min_per_skill}% in each skill, ${c.max_attempts} attempts, ${c.retake_wait_days} days between. Version ${esc(c.version)}</p>
      <p class="small muted">It cannot be opened until a qualified person has approved the examination and every lesson.</p><button class="btn ghost sm" onclick="xBank('${esc(c.slug)}')">${T.bank&&T.bank.slug===c.slug?"Hide":"Read"} the question bank</button>
      ${A.boss?`<details style="margin-top:8px"><summary style="min-height:44px;cursor:pointer" class="small">Record a finished review</summary><form onsubmit="event.preventDefault();const f=new FormData(this);xDo('boss_course_review',{p_tutor:'${esc(c.slug)}',p_version:'${esc(c.version)}',p:Object.fromEntries(f)},'Review saved')" style="display:grid;gap:8px;max-width:560px"><p class="small">Record only a review that a real, qualified person has done.</p><label class="field" style="margin:0">Reviewer's full name<input name="reviewer" required maxlength="80"></label><label class="field" style="margin:0">Their qualification<input name="qualification" required maxlength="200"></label><label class="field" style="margin:0">Date<input name="on" type="date" required></label><label class="field" style="margin:0">Notes<textarea name="notes" maxlength="2000"></textarea></label><label class="field" style="margin:0">Decision<select name="decision"><option value="changes">Changes needed</option><option value="approved">Approved</option></select></label><button class="btn sm" style="justify-self:start">Save review</button></form></details>`:""}
      ${T.bank&&T.bank.slug===c.slug?T.bank.q.map(q=>`<details style="border-top:1px solid #e2d9e9;padding:8px 0"><summary class="small" style="cursor:pointer;min-height:36px">${esc(q.code)}, version ${q.version}, ${esc(q.skill)}</summary><p class="small" style="white-space:pre-wrap">${esc(q.task)}</p><ul class="small">${q.criteria.map(x=>`<li>${esc(x)}</li>`).join("")}</ul><p class="small muted">${esc(q.note)}</p></details>`).join(""):""}</div>` }).join("")||`<p class="small muted">No course has an examination yet.</p>`)
    +(A.boss?h("Academic reviewer")+`<p class="small">${((T.rev||{}).reviewers||[]).map(v=>`<b>${esc(v.name)}</b>, ${esc(v.qualification)}. Course: ${esc(v.course)}. Access until ${xDay(v.until)}. <button class="btn ghost sm" onclick="T.rev=null;xDo('boss_reviewer',{p_email:'${esc(v.email)}',p_tutor:'${esc(v.course)}',p_name:'',p_qualification:'',p_ends_on:null},'Access ended')">End access</button>`).join("<br>")||"Pending appointment. No one has access."} <a href="#/review">See the reviewer's page</a></p>
      <details><summary class="small" style="cursor:pointer;min-height:44px">Give a reviewer access</summary><form onsubmit="event.preventDefault();const f=Object.fromEntries(new FormData(this));T.rev=null;xDo('boss_reviewer',{p_email:f.email,p_tutor:f.tutor,p_name:f.name,p_qualification:f.q,p_ends_on:f.until},'Access given')" style="display:grid;gap:8px;max-width:560px"><p class="small">They need a SeastackSchool account and two-step sign-in. They see the lessons and examinations of one course, and never a student.</p><label class="field" style="margin:0">Email of their account<input name="email" type="email" required></label><label class="field" style="margin:0">Course<select name="tutor">${d.courses.map(c=>`<option value="${esc(c.slug)}">${esc(c.subject)}</option>`).join("")}</select></label><label class="field" style="margin:0">Full name<input name="name" required minlength="2" maxlength="80"></label><label class="field" style="margin:0">Qualification you have checked<input name="q" required minlength="2" maxlength="200"></label><label class="field" style="margin:0">Access ends on<input name="until" type="date" required></label><button class="btn sm" style="justify-self:start">Give access</button></form></details>`:"")
    +(d.removals.length?h(`Waiting for a second person (${d.removals.length})`)+`<p class="small">Somebody asked to take away a pass or a certificate. Nothing has changed for the student. A different person has to agree.</p>`+d.removals.map(g=>`<form onsubmit="event.preventDefault();xDo('staff_pass_removal_decide',{p_id:'${g.id}',p_ok:event.submitter.value==='1',p_note:this.note.value},'Decision saved')" style="border-top:1px solid #e2d9e9;padding:10px 0"><b class="small">${esc(g.course)}, ${g.kind==="paper"?"set a passed paper aside":g.kind==="exam"?"examination mark":"exercise mark"}, ${xDay(g.at)}</b><p class="small"><b>Reason given:</b> ${esc(g.reason)}</p>${g.kind==="paper"?"":xShow(g)+`<ul class="small">${(g.before||[]).map((m,i)=>`<li>${esc(m.name)}: ${m.met?"met":"not met"}${!!m.met!==!!g.met[i]?` <b>would become ${g.met[i]?"met":"not met"}</b>`:""}</li>`).join("")}</ul>`}<label class="field">What you checked<input name="note" required minlength="10" maxlength="500"></label>${g.mine?`<p class="small muted">You asked for this, so another person has to agree.</p><button class="btn ghost sm" value="0">Take my request back</button>`:`<div style="display:flex;gap:8px;flex-wrap:wrap"><button class="btn sm" value="1">Agree: take it away</button><button class="btn ghost sm" value="0">Refuse: leave it as it is</button></div>`}</form>`).join(""):"")
    +h(`Students asking for a check (${d.appeals.length})`)+(d.appeals.map(g=>`<form onsubmit="xDecide(event,'${g.id}')" style="border-top:1px solid #e2d9e9;padding:10px 0"><b class="small">${esc(g.course)}, ${g.kind==="exam"?"examination":"exercise"}, ${xDay(g.at)}</b><p class="small"><b>They say:</b> ${esc(g.reason)}</p>${g.round===2?`<div class="notice"><b>Second and last check.</b> The first answer was: ${esc(g.first.reply)} ${g.first.mine?"You gave that answer, so a different person has to decide this one.":""}</div>`:""}${xShow(g)}${xBoxes(g.marks)}
      <label class="field">Decision<select name="outcome"><option value="declined">The mark stays</option><option value="partly">Part of the mark changes</option><option value="upheld">The mark changes</option></select></label><label class="field">Reply to the student<textarea name="reply" required minlength="10" maxlength="1000"></textarea></label><button class="btn sm">Save decision</button></form>`).join("")||`<p class="small muted">None.</p>`)
    +h(`Papers that need a person (${d.papers.length})`)+(d.papers.map(xPaperCard).join("")||`<p class="small muted">None.</p>`)
    +h("Open one student's papers")+`<form onsubmit="xFind(event)" style="display:flex;gap:8px;flex-wrap:wrap;align-items:end"><label class="field" style="margin:0">Student email<input name="email" type="email" required></label><label class="field" style="margin:0">Reason (saved in the log)<input name="reason" required minlength="5" maxlength="300"></label><button class="btn sm">Open</button></form>${T.papers?T.papers.map(xPaperCard).join("")||`<p class="small muted">No papers.</p>`:""}`
    +h("Extra time for a student")+`<form onsubmit="event.preventDefault();xDo('staff_exam_extra',{p_email:this.email.value,p_tutor:this.tutor.value,p_percent:+this.pc.value,p_reason:this.reason.value},'Saved')" style="display:flex;gap:8px;flex-wrap:wrap;align-items:end"><label class="field" style="margin:0">Student email<input name="email" type="email" required></label><label class="field" style="margin:0">Course<select name="tutor">${d.courses.map(c=>`<option value="${esc(c.slug)}">${esc(c.subject)}</option>`).join("")}</select></label><label class="field" style="margin:0">Extra time (%)<input name="pc" type="number" min="0" max="200" value="25" required style="width:90px"></label><label class="field" style="margin:0">Reason<input name="reason" required minlength="5" maxlength="300"></label><button class="btn ghost sm">Save</button></form></div>`;
}
// the smallest counts before a rate is shown are the AI Faculty department's (faculty-measures.md)
async function xQualityLoad(){ const [r,u]=await Promise.all([sb.rpc("staff_faculty_quality",{p_days:90,p_tests:!!T.qtests}),sb.rpc("staff_lesson_usage",{p_days:90,p_staff:!!T.qtests})]); T.usage=u.data; T.quality=r.error?{error:r.error.message}:r.data; render() }
function qualityBox(){
  const head=`<div class="box" style="margin-top:16px"><h3 style="margin-top:0">Teaching quality, last 90 days</h3>`;
  if(!T.quality){ xQualityLoad(); return head+`<p class="small muted">Loading…</p></div>` }
  if(T.quality.error) return "";
  const rate=(a,b,min)=>b<min?`Not enough yet (${b} of ${min})`:`${(100*a/b).toFixed(1)}% (${a} of ${b})`;
  const rows=[["Marks corrected by a person",t=>rate(t.corrected,t.marks,100)],["Appeals where the mark changed",t=>rate(t.upheld,t.appeals,10)],["Answers marked the same both times",t=>rate(t.pairs-t.differ,t.pairs,50)],["Replies reported as wrong",t=>rate(t.reports,t.replies,1000)],["Lessons where the student stays stuck",t=>rate(t.stuck,t.lessons,30)],["AI cost",t=>"$"+Number(t.cost).toFixed(2)]];
  return head+`<p class="small muted">${T.qtests?"Our own tests only. These are not students.":"Students only. Our own tests are left out."} A percentage appears only when there are enough to trust it. <button class="btn ghost sm" onclick="T.qtests=!T.qtests;T.quality=null;render()">${T.qtests?"Show students":"Show our tests"}</button></p>
    <div style="overflow-x:auto"><table class="small" style="border-collapse:collapse;min-width:560px;width:100%"><thead><tr><th style="text-align:left;padding:8px">Measure</th>${T.quality.map(t=>`<th style="text-align:left;padding:8px">${esc(t.name)}</th>`).join("")}</tr></thead><tbody>${rows.map(([n,f])=>`<tr style="border-top:1px solid #e2d9e9"><td style="padding:8px">${n}</td>${T.quality.map(t=>`<td style="padding:8px">${f(t)}</td>`).join("")}</tr>`).join("")}</tbody></table></div>${xUsage()}</div>`;
}
// real lessons only: one person in one lesson for 10 minutes or more
function xUsage(){ const u=T.usage; return u?`<p class="small"><b>Messages in a real lesson:</b> ${u.sittings?`usually ${Math.round(u.usual)}, in long lessons ${Math.round(u.high)}, most ${u.most}. A usual lesson lasts ${u.minutes} minutes. That is about ${u.per45} messages in 45 minutes. Based on ${u.sittings} lesson${u.sittings===1?"":"s"}${u.sittings<30?", too few to set limits yet":""}.`:"none of 10 minutes or more yet."}</p>`:"" }
