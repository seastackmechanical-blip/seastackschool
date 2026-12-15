/* ---------- The AI classroom: one room for every AI teacher (staff only while SC_LIVE is false) ----------
   Loaded before school.js, which holds the data, the routes and the shared drawings.
   The teacher controls the board: each reply can carry a drawing (check_result.board) and the step the lesson is on.
   Boards are data, from the lesson (steps.board, steps.lab) or from the AI after the checks in functions/ai-tutor/board.js.
   Text from a lesson or an AI is always escaped. Nothing here is written for one teacher or one lesson. */
const SC_FN = "ai-tutor-next";          // the staff copy of the AI teacher function; "ai-tutor" when the classroom opens
const scNarrow = matchMedia("(max-width:900px)");
scNarrow.addEventListener("change",()=>{ if(routeName()==="classroom") render() });

/* ---------- small memory on this device: the step, unfinished answers, own notes and switches ---------- */
const scMem = (k,v) => { const key=`sc:${(A.user&&A.user.id)||"-"}:${k}`; try{ if(v===undefined) return localStorage.getItem(key)||""; v?localStorage.setItem(key,v):localStorage.removeItem(key) }catch(e){} return "" };
const scDraft = k => SC.draft[k]??(SC.draft[k]=scMem("draft:"+k));
function scKeep(k,v){ SC.draft[k]=v; scMem("draft:"+k,v); const [at,id]=k.split(":"); scQueue(at,{drafts:{[id]:v}}) }
function scPlace(at,i){ scMem("step:"+at,String(i)); scQueue(at,{step:i}) }
function scNote(v){ scMem("note:"+SC.key,v); scQueue(SC.key,{note:v}) }

/* ---------- the same work on every device ----------
   Every change is kept on this device first, then sent to the account. What could not be sent waits here ("sync:<lesson>") until there is a connection. */
let scTimer=0, scBusy=false;
const scLessonAt = at => { const [slug,pos]=at.split("/"); return ((SC.st&&SC.st.state.lessons)||[]).find(l=>l.tutor===slug&&l.pos===+pos) };
const scWaiting = n => { try{ return JSON.parse(scMem("sync:"+n)||"null") }catch(e){ return null } };
const scSaved = () => SC.offline?"Saved on this device. It goes to your account when you are online again.":"Saved to your account as you type.";
const scShowSaved = () => document.querySelectorAll("[data-saved]").forEach(e=>{ const t=scSaved(); if(e.textContent!==t) e.textContent=t });
function scQueue(at,part){
  const l=scLessonAt(at); if(!l||!A.user) return; const w=scWaiting(l.n)||{};
  scMem("sync:"+l.n,JSON.stringify({...w,...part,drafts:{...w.drafts,...part.drafts}})); scLater(1200);
}
function scLater(ms){ clearTimeout(scTimer); scTimer=setTimeout(scSync,ms) }
async function scSync(){
  if(scBusy||!A.user) return; scBusy=true; let again=0;
  const pre=`sc:${A.user.id}:sync:`; let keys=[]; try{ keys=Object.keys(localStorage).filter(k=>k.startsWith(pre)) }catch(e){}
  for(const key of keys){
    const n=key.slice(pre.length), sent=scMem("sync:"+n); let r;
    try{ r=await sb.rpc("tutor_work_save",{p_lesson:+n,p:JSON.parse(sent)}) }catch(e){ r={error:{}} }
    SC.offline=!!(r.error&&!r.error.code);                                   // no code: the database was not reached
    if(SC.offline){ again=20000; break }
    if(scMem("sync:"+n)===sent) scMem("sync:"+n,""); else again=1200;       // the learner typed on while this was being sent
  }
  scBusy=false; scShowSaved(); if(again) scLater(again);
}
// bring the account's copy to this device; a change still waiting here is newer and stays
async function scPull(l,at){
  let r; try{ r=await sb.rpc("tutor_work_get",{p_lesson:l.n}) }catch(e){ return }
  if(r.error||!r.data||SC.key!==at) return; const w=r.data.work, wait=scWaiting(l.n)||{}; let moved=false;
  if(JSON.stringify(SC.level)!==JSON.stringify(r.data.level)){ SC.level=r.data.level; moved=true }
  if((SC.scene||{}).id!==(r.data.challenge||{}).id||SC.proof!==!!r.data.proof){ SC.scene=r.data.challenge; SC.proof=!!r.data.proof; moved=true }
  if(w){
    Object.entries(w.drafts||{}).forEach(([id,v])=>{ const k=at+":"+id; if((wait.drafts||{})[id]===undefined&&scDraft(k)!==v){ SC.draft[k]=v; scMem("draft:"+k,v); moved=true } });
    if(wait.note===undefined&&w.note&&w.note!==scMem("note:"+at)){ scMem("note:"+at,w.note); moved=true }
    if(wait.step===undefined&&!SC.moved&&w.step!==SC.step){ SC.step=w.step; scMem("step:"+at,String(w.step)); moved=true }
  }
  if(moved) render();
}
addEventListener("online",()=>{ if(routeName()!=="classroom") return; scLater(0); if(T.err&&!T.sending) SC.key="", render() });   // an answer may have arrived while the connection was lost
addEventListener("pagehide",()=>{ if(A.user) scSync() });
// light classroom: no 3D, no natural voice, no moving drawings. On by the student, or at first by a device that asks to save data or has very little memory ("0" = the student switched it off).
const scLite = () => { const v=scMem("light"); return v?v==="1":!!(navigator.connection&&navigator.connection.saveData)||(navigator.deviceMemory||8)<=1 };
function scLightTurn(){ scMem("light",scLite()?"0":"1"); if(scLite()&&LV.d3) lv3Off(); render() }
function scSwitch(k){ scMem(k,scMem(k)?"":"1"); if(k==="voice"&&!scMem(k)) scHush(); render() }
function scHush(){ if(window.speechSynthesis){ speechSynthesis.cancel(); T.speaking=null } }

/* ---------- drawings ---------- */
const scMark = (t,m) => { let h=esc(t); [...new Set(m||[])].forEach(x=>{ const e=esc(x); if(e.length>1) h=h.split(e).join(`<mark>${e}</mark>`) }); return h };
const SC_DRAW = {
  map:r=>`<div class="tree"><b class="root">${esc(r[0][0])}</b><ul style="--n:${r.length-1}">${r.slice(1).map(([a,b],i)=>`<li class="draw" style="--i:${i+1}"><div class="kt${i%4}"><b>${esc(a)}</b>${b?`<span>${esc(b)}</span>`:""}</div></li>`).join("")}</ul></div>`,
  parts:r=>scParts(r),
  compare:r=>`<div class="duo">${r.map(([a,b],i)=>`<div class="draw ${i?"yes":"no"}" style="--i:${i}"><b>${esc(a)}</b><p>${esc(b)}</p></div>`).join("")}</div>`,
  steps:r=>`<ol class="flow">${r.map((x,i)=>`<li class="draw" style="--i:${i}"><span>${esc(x.filter(Boolean).join(": "))}</span></li>`).join("")}</ol>`,
  sum:r=>`<div class="sum">${r.map((x,i)=>`<p class="draw" style="--i:${i}">${esc(x.join(" "))}</p>`).join("")}</div>`,
  bars:r=>{ const m=Math.max(...r.map(x=>+x[1])); return `<div class="bars" role="img" aria-label="${esc(r.map(x=>x.join(" ")).join(", "))}">${r.map(([l,v])=>`<div><span>${esc(v)}</span><i style="height:${(v/m*180).toFixed(0)}px"></i><b>${esc(l)}</b></div>`).join("")}</div>` },
  table:(r,m)=>`<div class="scroll"><table class="sheet"><thead><tr>${r[0].map(x=>`<th scope="col">${esc(x)}</th>`).join("")}</tr></thead><tbody>${r.slice(1).map((x,i)=>`<tr>${x.map((c,j)=>`<td class="${(m||[]).includes(`${i+1},${j+1}`)?"hit":""}">${esc(c)}</td>`).join("")}</tr>`).join("")}</tbody></table></div>`,
  code:(r,m)=>`<pre class="code">${r.map(x=>scMark(x.join(" "),m)).join("\n")}</pre>`,
  list:r=>`<ul class="ideas">${r.map((x,i)=>`<li class="draw" style="--i:${i}">${x[1]?`<b>${esc(x[0])}</b><br>${esc(x.slice(1).join(" "))}`:esc(x[0])}</li>`).join("")}</ul>`
};
const scDraw = b => !b||!SC_DRAW[b.kind]||!(b.rows||[]).length?"":SC_DRAW[b.kind](b.rows,b.mark||[]);

window.scDrawing = scDraw;   // the staff page shows the same drawing in a report

/* ---------- things to try on the board: steps.lab of a lesson ---------- */
const SC_LAB = {
  // switch the parts of a request on and off, and read what comes back
  builder:(x,s)=>{ const on=s.on||(s.on=x.start||[0]), a=(x.answers||{})[on.join("")]||{};
    return `<div class="parts">${x.parts.map((p,i)=>`<span class="pt k${i%4} ${on.includes(i)?"":"miss"}"><b>${on.includes(i)?esc(p.text):"?"}</b><small>${esc(p.label)}</small></span>`).join("")}</div>
    <div class="tog" role="group" aria-label="Parts of the request">${x.parts.map((p,i)=>`<button type="button" aria-pressed="${on.includes(i)}" onclick="scLab('toggle',${i})"><b>${esc(p.label)}</b><span>${on.includes(i)?"On":"Off"}</span></button>`).join("")}</div>
    <div class="back" aria-live="polite"><b>What the AI sends back</b>${a.list?`<ol>${a.list.map(t=>`<li>${esc(t)}</li>`).join("")}</ol>`:`<p>${esc(a.text||"")}</p>`}${a.note?`<p class="okay">${esc(a.note)}</p>`:""}</div>` },
  // pick a formula, see which cells it uses
  sheet:(x,s)=>{ const c=x.choices[s.n||0];
    return `<div class="pair">${SC_DRAW.table(x.rows,c.cells)}<div class="stack"><div class="picks col1" role="group" aria-label="Formulas">${x.choices.map((q,i)=>`<button type="button" aria-pressed="${i===(s.n||0)}" onclick="scLab('n',${i})"><code>${esc(q.formula)}</code></button>`).join("")}</div><div aria-live="polite"><p class="big">Result: <b>${esc(c.result)}</b></p><p>${esc(c.note||"")}</p></div></div></div>` },
  // change the words and the colour in one line of code, see the page change
  code:(x,s)=>{ const col=scLabCol(x), t=s.text??x.text;
    return `<div class="pair"><div class="stack"><pre class="code" id="lab-code">${scLabCode(col,t)}</pre><div class="picks" role="group" aria-label="Colour">${x.colours.map((c,i)=>`<button type="button" aria-pressed="${c===col}" onclick="scLab('col',${i})">${esc(c)}</button>`).join("")}</div><label class="f">Heading text<input maxlength="40" value="${esc(t)}" oninput="scLabText(this.value)"></label></div><div class="page"><span class="sub">Your page</span><b id="lab-page" style="color:${esc(col)}">${esc(t)}</b></div></div>` }
};
const scLabCol = x => x.colours[SC.lab.col||0];
const scLabCode = (col,t) => `&lt;h1 style="color: <mark>${esc(col)}</mark>"&gt;<mark>${esc(t)}</mark>&lt;/h1&gt;`;
function scLab(k,v){ if(k==="toggle"){ const o=SC.lab.on; SC.lab.on=o.includes(v)?o.filter(i=>i!==v):[...o,v].sort() } else SC.lab[k]=v; render() }
function scLabText(v){ SC.lab.text=v; $("#lab-page").textContent=v; $("#lab-code").innerHTML=scLabCode(scLabCol(SC.labData),v) }

/* ---------- moving about ---------- */
// quick look for the four parts of a request while the learner types; the AI teacher makes the real check
const SC_REQ = [["What",t=>t.split(/\s+/).filter(Boolean).length>=3],
  ["Who",t=>/\b(?:for|to|aimed at)\s+(?:an?\s|my\s|our\s|the\s|some\s|\d+\s|two\s|three\s|four\s|five\s|six\s|seven\s|eight\s|ten\s)?[\w-]*\s*(?:\w*(?:people|person|adult|kid|child|beginner|friend|famil|team|student|pupil|learner|worker|customer|client|manager|teacher|parent|owner|reader|year-old|guest|colleague|class|boss|neighbour|neighbor|tourist|traveller|me)\w*)\b/i.test(t)],
  ["Format",t=>/\b(?:list|table|bullets?|steps?|checklist|numbered|paragraphs?|email|letter|poem|chart|headings?|timetable|menu|schedule|summary|columns?|script|outline|recipe)\b/i.test(t)],
  ["Length",t=>/\b(?:\d+|one|two|three|four|five|six|seven|eight|nine|ten|a few)\s+(?:\w+\s+){0,2}(?:words?|sentences?|lines?|points?|items?|tips?|bullets?|steps?|ideas?|paragraphs?|minutes?|pages?|courses?)\b|\b(?:short|brief|one line|under \d+|at most|no more than|maximum)\b/i.test(t)]];
const scSplit = t => String(t||"").split(/(?<=[.!?])\s+(?=[A-Z"“'\d(])/).filter(Boolean);
function scType(el){
  scKeep(el.dataset.k,el.value);
  document.querySelectorAll("[data-req]").forEach((b,i)=>{ const on=SC_REQ[i][1](el.value); b.classList.toggle("on",on); b.querySelector("span").textContent=on?"Seen":"Not yet" });
}
// the learner opens a step: the lesson's own board for that step comes back
function scStep(i){ if(LV.on) lvStop(); else lvHush(); SC.step=i; SC.bm=null; SC.said=false; SC.ask=false; SC.view="board"; SC.moved=true; scPlace(SC.key,i); render(); window.scrollTo(0,0); const h=$(".sc .canvas h2"); if(h){ h.tabIndex=-1; h.focus({preventScroll:true}) } }
function scView(v){ SC.view=v; render(); window.scrollTo(0,0); if(v==="teacher") scLogEnd() }
function scTab(t){ SC.tab=t; render(); if(t==="ask") scLogEnd() }
function scAsk(on){ SC.ask=on; if(on){ scHush(); lvHush(); lv3("TALK",false); lv3("LISTEN") } render() }
function scOwn(){ SC.ask=false; SC.tab="ask"; if(scNarrow.matches) SC.view="teacher"; render(); scLogEnd(); const b=$("#echo-text"); if(b) b.focus() }
function scPick(slug,pos){ location.hash=`#/classroom/${slug}/${pos}` }
const scLogEnd = () => setTimeout(()=>{ const b=$("#sc-log"); if(b) b.scrollTop=b.scrollHeight },30);
async function scEnter(c,l){
  Object.assign(SC,{key:c.slug+"/"+l.pos,ex:null,bm:null,said:true,ask:false,view:"board",lab:{},drawn:"",level:null,scene:null,proof:false,moved:false,tab:SC.tab||"practice"});
  Object.assign(T,{msgs:[],conv:null,err:"",note:"",kind:"lesson",lesson:l.n,tutor:c.slug});
  SC.step=Math.min(4,Math.max(0,+scMem("step:"+SC.key)||0));
  scPull(l,SC.key); scLater(500);
  const k=SC.key, v=(SC.st.state.conversations||[]).filter(x=>x.lesson===l.n&&x.kind!=="question").sort((a,b)=>Date.parse(b.last_at)-Date.parse(a.last_at))[0];
  if(!v) return;
  const m=await sb.from("tutor_messages").select("id,role,body,hidden,fixed,redacted,check_result,created_at").eq("conversation_id",v.id).order("created_at");
  if(SC.key!==k || T.conv || T.sending) return;
  T.conv=v.id; T.msgs=m.data||[]; render(); scLogEnd();
}

/* ---------- talking to the teacher ---------- */
async function scSend(text,key,scene){
  text=(text||"").trim(); if(!text || T.sending || scBlocked()) return;
  const who=(scCourse(T.tutor)||{teacher:{name:"Your teacher"}}).teacher.name, at=SC.key;
  lvHush(); T.sending=true; T.err=""; T.note=""; SC.ask=false; T.msgs.push({id:"tmp",role:"user",body:text}); render(); scLogEnd();
  let d={};
  try{
    const r=await sb.functions.invoke(SC_FN,{body:{action:"chat",conversation:T.conv,lesson:T.lesson,kind:"lesson",step:SC.step,text,challenge:scene}});
    d=r.data||{};
    if(r.error&&!r.data){ try{ d=await r.error.context.json() }catch(e){ d={} }
      if(r.error.context&&r.error.context.status===401) d={error:"Your sign-in has expired. Please sign in again and try once more."} }
  }catch(e){ d={} }
  T.sending=false;
  if(SC.key!==at) return render();          // the learner opened another lesson meanwhile; the reply is saved in that chat
  T.msgs=T.msgs.filter(m=>m.id!=="tmp");
  if(!d.ok){ T.err=d.blocked||d.error||`${who} could not be reached just now. Check your internet connection and try again.`; if(key&&!scDraft(key)) scKeep(key,text); render(); return }
  T.conv=d.conversation; const mine={id:d.user_message,role:"user",body:text}; T.msgs.push(mine);
  if(d.redacted){ T.note=d.redacted; const m=await sb.from("tutor_messages").select("body").eq("id",d.user_message).maybeSingle(); if(m.data) mine.body=m.data.body }
  const k=d.reply.check||{}; T.msgs.push({id:d.reply.id,role:"assistant",body:d.reply.body,fixed:d.reply.fixed,check_result:d.reply.check});
  SC.said=true;
  if(k.exercise){ SC.ex=k.exercise; SC.step=3; SC.bm=null; SC.view="board"; if(key) scKeep(key,"") }
  else if(!lvOn()||k.board) {
    // the teacher moves the lesson on, but never takes the learner away from an answer they are writing
    const to=(k.step||0)-1; if(SC.step!==2&&SC.step!==4&&to>=0&&to<3&&!(k.board&&to===2)) SC.step=to;
    if(k.board){ SC.bm=d.reply.id; SC.view="board" }
  }
  SC.moved=true; scPlace(at,SC.step);
  const aloud=(LV.led||lvOn())&&!LV.mute, act=scMem("voice")||aloud||LV.d3;       // spoken and shown by the director in live.js
  await scLoad(true); render(); scLogEnd(); const now=scLessonAt(at); SC.rec=null; if(now) scPull(now,at);
  if(k.exercise||k.board) window.scrollTo(0,0);
  if(act&&!document.hidden) lvPerform(d.reply.id);
}
function scChat(e){ e.preventDefault(); const b=$("#echo-text"), k=b.dataset.k, v=b.value; if(!v.trim()) return; scKeep(k,""); scSend(v,k) }
function scAnswer(id){ const k=SC.key+":"+id, v=scDraft(k); if(!v.trim()) return toast("Write your answer first"); scSend(`Exercise ${id}. My answer:\n${v}`,k) }
// at a message limit, an enrolled student can still finish the lesson they started (the database decides which lessons)
const scFinish = () => !!SC.st.state.blocked&&((SC.lim||{}).finish||[]).includes(T.lesson);
const scBlocked = () => scFinish()?"":SC.st.state.blocked||"";
function scLimit(){
  if(scFinish()) return "You have reached your message limit for now. You can still finish this lesson.";
  const j=SC.lim; if(!j||scBlocked()) return ""; const n=Math.min(j.day_left,j.month_left);
  return n<=10?`You have ${n} message${n===1?"":"s"} left ${j.month_left<j.day_left?"this month":"today"}. Your work is saved.`:"";
}

/* ---------- what the learner's own work shows ---------- */
const scMarked = () => T.msgs.filter(m=>m.check_result&&m.check_result.exercise&&!m.hidden);
const scLast = id => scMarked().filter(m=>!id||m.check_result.exercise===id).pop();
const scPassed = k => k.passed&&!(k.criteria||[]).some(x=>!x.met);
const SC_NEW = /^New challenge: ([\s\S]*?)\n\nMy answer:\n/;
const scMine = m => { const a=T.msgs.slice(0,T.msgs.indexOf(m)).reverse().find(x=>x.role==="user"); return a?a.body.replace(/^Exercise \w+\. My answer:\n/,"").replace(SC_NEW,""):"" };
// the learner's own words, with the parts the teacher found marked in colour
function scQuote(text,crit){
  const own=Array(text.length).fill(-1);      // which criterion each letter belongs to; a short quote inside a long one keeps its own colour
  (crit||[]).map((x,i)=>({i,q:x.quote||"",at:x.quote?text.indexOf(x.quote):-1})).filter(x=>x.at>=0).sort((x,y)=>y.q.length-x.q.length).forEach(x=>own.fill(x.i,x.at,x.at+x.q.length));
  let h="",p=0; while(p<text.length){ let e=p; while(e<text.length&&own[e]===own[p]) e++; const t=esc(text.slice(p,e)); h+=own[p]<0||!t.trim()?t:`<mark class="kt${own[p]%4}">${t}</mark>`; p=e }
  return h;
}
const scTicks = a => `<ul class="chk">${a.map(([t,on,key],n)=>`<li class="${on?"on":""}"><span class="dot" aria-hidden="true"></span><span><b class="sr">${on?"Shown: ":"Not yet: "}</b>${key?`<i class="key kt${n%4}"></i>`:""}${esc(t)}</span></li>`).join("")}</ul>`;

/* ---------- the board ---------- */
function scShow(s){
  if(!s) return "";
  if(s.left) return `${s.intro?`<p class="big sub">${esc(s.intro)}</p>`:""}<div class="duo"><div class="${s.contrast?"no":""}"><b>${esc(s.left.label)}</b><p>${esc(s.left.text)}</p></div><div class="${s.contrast?"yes":""}"><b>${esc(s.right.label)}</b><p>${esc(s.right.text)}</p></div></div>`;
  const [a,...b]=scSplit(s.text);
  return `<div class="example stack"><p class="big"><b>${esc(a||"")}</b></p>${b.map(x=>`<p class="big">${esc(x)}</p>`).join("")}${s.table?SC_DRAW.table(s.table):""}${s.after?scSplit(s.after).map(x=>`<p>${esc(x)}</p>`).join(""):""}</div>`;
}
function scExercise(l,list,d,s,label){
  const e=list.find(x=>x.id===SC.ex)||list.find(x=>!d.has(l.n+":"+x.id))||list[0], k=SC.key+":"+e.id, v=scDraft(k), ok=d.has(l.n+":"+e.id), was=scLast(e.id), fix=was&&(was.check_result.criteria||[]).find(x=>!x.met);
  return `${list.length>1?`<div class="picks" role="group" aria-label="Exercises">${list.map((x,i)=>`<button type="button" aria-pressed="${x.id===e.id}" onclick="SC.ex='${esc(x.id)}';render()">Exercise ${i+1}${d.has(l.n+":"+x.id)?" ✓":""}</button>`).join("")}</div>`:""}
    <p class="big">${esc(e.task.replace(/\b(?:exercise )?\d+([ab])\b/gi,(m,x)=>"Exercise "+(x.toLowerCase()==="a"?1:2)))}</p>${ok?`<p class="done"><b>Passed.</b> You can still practise it again.</p>`:""}
    ${was&&!ok?`<p class="sub sm"><b>Your last answer:</b> ${esc(scMine(was))}</p>`:""}${fix?`<p class="tip"><b>Work on one thing:</b> ${esc(fix.name)}.</p>`:""}
    <p class="sub sm">Practice. Your teacher can give hints, but the answer is your own.</p>
    <label class="f">Your answer<textarea rows="4" maxlength="1800" data-k="${esc(k)}" oninput="scType(this)" placeholder="Write it here">${esc(v)}</textarea></label>
    ${s.helper==="request"?`<div><div class="tiles">${SC_REQ.map(([n,f])=>{const on=f(v);return `<div data-req class="${on?"on":""}"><b>${n}</b><span>${on?"Seen":"Not yet"}</span></div>`}).join("")}</div><p class="sub sm">A quick hint while you type. Your teacher makes the real check.</p></div>`
      :`${!was&&label!=="Check my answer"?"":`<details><summary><b>What a good answer needs</b></summary><ul class="need">${e.criteria.map(x=>`<li>${esc(x)}</li>`).join("")}</ul></details>`}`}
    <div class="row"><button type="button" class="b" onclick="scAnswer('${esc(e.id)}')" ${T.sending||scBlocked()?"disabled":""}>${T.sending?"Checking…":label}</button><span class="sub sm" data-saved>${scSaved()}</span></div>`;
}
// every learner ends with a new situation: it shows whether the skill really moved across. The examiner marks it, not the teacher who helped.
function scScene(c){
  const x=SC.scene; if(!x) return ""; const k=SC.key+":new", v=scDraft(k);
  return `<div class="example stack"><h3>New challenge</h3><p class="sub">Now on your own: use what you learned in a situation you have not seen. ${esc(c.teacher.name)} cannot help with this one. If it is not there yet, you get a different situation to try.</p><p class="big">${esc(x.task)}</p>
    <label class="f">Your answer<textarea rows="5" maxlength="1500" data-k="${esc(k)}" oninput="scType(this)" placeholder="Write it here">${esc(v)}</textarea></label>
    <div class="row"><button type="button" class="b" onclick="scSceneSend()" ${T.sending||scBlocked()?"disabled":""}>${T.sending?"Checking…":"Check my answer"}</button><button type="button" class="b g" onclick="scOwn()">Practise with ${esc(c.teacher.name)} first</button><span class="sub sm" data-saved>${scSaved()}</span></div></div>`;
}
function scSceneSend(){ const k=SC.key+":new", v=scDraft(k); if(!v.trim()) return toast("Write your answer first"); scSend(v,k,SC.scene.id) }
function scBoard(c,l,d){
  const s=(SC.st.steps||{})[l.n]||{}, nm=esc(c.teacher.name), base=l.exercises||[], i=SC.step, bm=SC.bm&&T.msgs.find(x=>x.id===SC.bm&&!x.hidden), b=bm&&bm.check_result&&bm.check_result.board;
  const drawn=b?`<h2>${esc(b.title||"On the board")}</h2>${scDraw(b)}<div><button type="button" class="b g s" onclick="SC.bm=null;render()">${i<2?"Back to the lesson board":"Clear this drawing"}</button></div>`:"";
  if(i<2&&drawn) return drawn;
  if(i===0){ const x=scSplit(s.explain||l.summary);
    if(s.board) return `<h2>${esc(s.board.title||l.title)}</h2>${scDraw(s.board)}<p class="big sub">${esc(x.join(" "))}</p>`;
    const lead=x.shift(); return `<div class="lead"><div class="stack"><h2>${esc(l.title)}</h2><p class="big sub">${esc(lead||"")}</p></div>${s.visual?"":scArt(s.art)}</div>${s.visual?`<div class="example">${scParts(s.visual)}</div>`:""}${x.length?`<ul class="ideas">${x.map(t=>`<li>${esc(t)}</li>`).join("")}</ul>`:""}`; }
  if(i===1){ const lab=s.lab&&SC_LAB[s.lab.type], show=scShow(s.show); SC.labData=s.lab;
    return lab?`<h2>${esc(s.lab.title)}</h2>${lab(s.lab,SC.lab)}${show?`<details class="more"><summary>See the lesson's example</summary>${show}</details>`:""}`:`<h2>See the difference</h2>${show||`<p class="big sub">${nm} shows you an example. Press "Start with ${nm}".</p>`}`; }
  if(i===2) return `${drawn}<h2>Your turn</h2>${scExercise(l,base,d,s,"Check my answer")}`;
  if(i===3){
    const last=scLast();
    if(!last) return `<h2>Nothing to check yet</h2><p class="big sub">Write your answer in Try first. ${nm} marks it here.</p>${s.hint?`<p class="tip"><b>A question to ask yourself:</b> ${esc(s.hint)}</p>`:""}<div><button type="button" class="b" onclick="scStep(2)">Go to Try</button></div>`;
    const k=last.check_result;
    if(k.exercise==="challenge"){ const ok=scPassed(k);
      return `${drawn}<h2>${ok?"You can use this skill somewhere new":"Not yet. Let's practise"}</h2><p class="big">${esc(k.task||"")}</p><blockquote class="mine">${esc(scMine(last))}</blockquote>${ok?scTicks((k.criteria||[]).map(x=>[x.name,x.met])):`<p class="sub">${(k.criteria||[]).filter(x=>x.met).length} of ${(k.criteria||[]).length} points shown. The next situation is different, so practise the idea itself, not this answer.</p>`}
      <div class="row">${ok?`<button type="button" class="b" onclick="scStep(4)">Continue</button>`:`<button type="button" class="b" onclick="scSend('Please help me practise this skill with a new example.')" ${scOff()?"disabled":""}>Practise with ${nm}</button><button type="button" class="b g" onclick="scStep(4)">Try a different situation</button>`}</div>`; }
    const cr=k.criteria||[], pass=scPassed(k), miss=cr.filter(x=>!x.met).length, mine=scMine(last), more=base.some(e=>!d.has(l.n+":"+e.id));
    return `${drawn}<h2>${pass?"You have it all":!cr.some(x=>x.met)?"Not yet. Look at these points":miss===1?"Good start. One thing is missing":`Good start. ${miss} things are missing`}</h2>${mine?`<blockquote class="mine">${scQuote(mine,cr)}</blockquote>`:""}${scTicks(cr.map(x=>[x.name,x.met,x.met&&x.quote]))}${k.tip?`<p class="tip"><b>Tip:</b> ${esc(k.tip)}</p>`:""}
      <div class="row">${!pass?`<button type="button" class="b" onclick="scFix('${esc(k.exercise)}',${!base.some(e=>e.id===k.exercise)})">Fix one thing and try again</button>`:more?`<button type="button" class="b" onclick="SC.ex=null;scStep(2)">Next exercise</button>`:`<button type="button" class="b" onclick="SC.ex=null;scStep(4)">Go to Improve</button>`}</div>`;
  }
  const chs=T.msgs.map(m=>m.check_result).filter(k=>k&&k.exercise==="challenge"), indep=chs.some(k=>scPassed(k)), usedUp=!indep&&chs.length>0&&!SC.scene;
  const shown=indep, done=scLessonDone(l,d), next=c.lessons.find(x=>x.pos===l.pos+1);   // "understand" only after an independent pass in a new situation
  return `${drawn}${!done&&SC.scene?"":`<h2>${done?(shown?"You understand this lesson":"Lesson complete"):"Make it better"}</h2>`}${!done&&SC.scene?"":done?`<p class="done"><b>You passed every exercise in this lesson.</b> ${shown?"You also used the skill on your own in a new situation.":SC.scene?"One thing is left: use the skill on your own in a new situation.":usedUp?`You have tried both new situations. That is fine: practise with ${nm} using new examples, then come back to this lesson later.`:""} ${s.improve&&!SC.scene&&!d.has(l.n+":"+s.improve.id)?"One extra challenge is below if you want it.":""}</p>`:`<p class="big sub">Take one thing from the feedback, change it and send it again.</p>`}
    ${done&&!SC.scene?lvReviewHtml(l):""}
    ${done&&next?`<div><button type="button" class="b" onclick="scPick('${c.slug}',${next.pos})">Open lesson ${next.pos}: ${esc(next.title)}</button></div>`:""}
    ${SC.scene?scScene(c):s.improve?scExercise(l,[s.improve],d,{},done?"Check the extra challenge":"Check my improvement"):!done?`<div><button type="button" class="b" onclick="SC.ex=null;scStep(2)">Go to the exercises</button></div>`:""}
    ${done&&!next&&c.enabled!==false&&c.lessons.every(x=>scLessonDone(x,d))?certBox(c):""}`;
}
// start the next try from the learner's own words, not from an empty box
function scFix(id,extra){ SC.ex=id; scStep(extra?4:2) }   // the box starts empty; the last answer stays visible above it and in the chat

/* ---------- the teacher, beside the board ---------- */
const SC_SAY = ["Read the board first. Then press Start, and I will lead the lesson.","Look closely at the example. Which part makes the difference?","Write your own answer. I will check it against clear criteria.","I mark your own words here, and show what is missing.","One more change often makes the biggest difference."];
const scSaid = () => SC.said?[...T.msgs].reverse().find(m=>m.role==="assistant"&&!m.hidden):null;
const scOff = () => T.sending||!!scBlocked();
function scTeach(c){
  if(lvOn()&&!LV.hold) return lvTeach(c);
  const t=c.teacher, nm=esc(t.name), m=scSaid(), last=scLast(), off=scOff()?"disabled":"", mood=T.sending?"think":SC.step===3&&last&&scPassed(last.check_result)?"happy":m&&!SC.ask?"talk":"";
  const q=(txt,say)=>`<button type="button" class="b g s" ${off} onclick="scSend('${say}')">${txt}</button>`;
  return `<div class="teach">${lvFace(t,118,mood)}<div class="bub"><span>${nm}, AI teacher, not a person</span><div class="words ${LV.perf&&m&&LV.perf===m.id?"lv-words":""}" aria-live="polite">${LV.perf&&m&&LV.perf===m.id&&!SC.ask&&!T.sending?lvSpans(m.body):SC.ask?"Of course. The board stays where it is. What would you like?":T.sending?"Thinking…":esc(m?m.body:SC.step===0&&T.msgs.length?"Read the board again, and ask me about anything that is not clear.":SC_SAY[SC.step])}</div>
    ${SC.ask?`<div class="row">${q("Make it simpler","Please make this simpler. I did not follow it.")}${q("Show another example","Please show me another example on the board.")}${q("I am lost","I am lost. Please start this idea again from the beginning, on the board.")}<button type="button" class="b g s" onclick="scOwn()">Ask my own question</button>${lvOn()?"":`<button type="button" class="b am s" onclick="scAsk(false)">Carry on</button>`}</div>`:""}${lvWaitBox()}</div></div>`;
}
function scCtl(c){
  if(lvOn()) return lvCtl();
  const a=SC.step, m=scSaid();
  return `<div class="ctl">${a<2?`<button type="button" class="b am s" onclick="lvStart()">Teach me live</button>${lvAt()?`<button type="button" class="b g s" onclick="lvStart(true)">Carry on live from part ${lvAt()+1}</button>`:""}`:""}${T.msgs.length?`<button type="button" class="b g s" aria-pressed="${SC.ask}" onclick="scAsk(${!SC.ask})">Stop, I have a question</button>`:`<button type="button" class="b s" ${scOff()?"disabled":""} onclick="scSend('Please start the lesson.')">Start with ${esc(c.teacher.name)}</button>`}
    ${window.speechSynthesis&&m&&m.id!=="tmp"?`<button type="button" class="b g s" aria-label="Read this answer out loud" onclick="tutorSpeak(this,'${m.id}')">${T.speaking===m.id?"■ Stop":"🔊 Read out"}</button>`:""}
    <span class="gap"></span>${a?`<button type="button" class="b g s" onclick="scStep(${a-1})">Back</button>`:""}${a<4?`<button type="button" class="b s ${T.msgs.length&&a<2?"":"g"}" onclick="scStep(${a+1})">Go to ${SC_STEPS[a+1]}</button>`:""}</div>`;
}

/* ---------- beside the board: practice, ask, notes ---------- */
// ticks come only from marked work: a passed exercise, or a criterion met in the latest try
const scGoals = (l,d) => (l.exercises||[]).map((e,i)=>{ const ok=d.has(l.n+":"+e.id), m=scLast(e.id), cr=m?m.check_result.criteria||[]:[];
  return `<h4>Exercise ${i+1}${ok?`<span class="tag">Passed</span>`:""}</h4>${scTicks(e.criteria.map(n=>[n,ok||cr.some(x=>x.met&&x.name===n)]))}` }).join("");
function scSide(c,l,d){
  const t=c.teacher, nm=esc(t.name), s=(SC.st.steps||{})[l.n]||{}, off=scOff()?"disabled":"", k=SC.key+":chat", phone=scNarrow.matches, tab=phone?(SC.view==="teacher"?"ask":"practice"):SC.tab;
  if(tab==="notes"){ const tips=[...new Set(scMarked().map(m=>m.check_result.tip).filter(Boolean))];
    return `<h3>Notes from this lesson</h3><ul class="need">${scSplit(s.explain||l.summary).concat(tips).map(x=>`<li>${esc(x)}</li>`).join("")}</ul><label class="f">My own note<textarea rows="5" maxlength="2000" oninput="scNote(this.value)">${esc(scMem("note:"+SC.key))}</textarea></label><p class="sub sm" data-saved>${scSaved()}</p><p class="sub sm">Your note is private to you.</p>`; }
  if(tab==="ask") return `${phone?`<div class="who">${scFace(t,64)}<div><b>${nm}</b>${SC_AI}</div></div>`:`<h3>Ask ${nm}</h3>`}
    <div id="sc-log" tabindex="0" aria-label="Messages">${T.msgs.length?"":`<p class="sub">Ask anything about this lesson. The board waits for you.</p>`}
      ${T.msgs.map(m=>m.role==="user"?`<div class="me">${esc(m.body)}</div>`:m.hidden?`<p class="sub">This answer was reported and is hidden while a person reviews it.</p>`:`<div><p class="says">${esc(m.body)}</p>${m.check_result&&m.check_result.board?`<button class="mini" type="button" onclick="scAgain('${m.id}')">Show this drawing</button>`:""}${m.fixed?"":`<button class="mini" type="button" onclick="tutorReportOpen('${m.id}')">Report this answer</button>`}</div>`).join("")}
      ${T.sending?`<p class="sub">${nm} is writing…</p>`:""}</div>
    <form class="stack" onsubmit="scChat(event)"><label class="f" for="echo-text">Your question</label><textarea id="echo-text" rows="3" maxlength="${scGate().max_input_chars||2000}" data-k="${esc(k)}" oninput="scKeep(this.dataset.k,this.value)" ${off}>${esc(scDraft(k))}</textarea>
      <div class="row nowrap"><button class="b" style="flex:1" ${off}>Send</button>${window.SpeechRecognition||window.webkitSpeechRecognition?`<button type="button" id="echo-mic" class="b g s" aria-label="Speak instead of typing" onclick="tutorListen()" ${off}>🎤</button>`:""}</div></form>
    <p class="sub sm">AI can make mistakes. Check anything important. Do not share personal details.</p>`;
  const how=SC.level&&{struggling:"Take your time. Ask for another example whenever you like.",partly:"You are getting there.",understands:"You have shown that you understand this."}[SC.level.level];
  const goals=`<h3>In this lesson you will show</h3>${how?`<p class="sub">${how}</p>`:""}${scGoals(l,d)}<p class="sub sm">A tick appears only when your own work shows it. Opening a step does not count.</p>`;
  return phone?`${SC.step===4&&SC.scene?scScene(c):SC.step===4&&s.improve?`<h3>Make it better</h3>${scExercise(l,[s.improve],d,{},"Check my improvement")}`:`<h3>Your exercise</h3>${scExercise(l,l.exercises||[],d,s,"Check my answer")}`}${goals}`
    :`${goals}${SC.step===2?"":`<button type="button" class="b g s" onclick="SC.ex=null;scStep(2)">Open the exercises</button>`}`;
}
function scAgain(id){ SC.bm=id; if(SC.step>1) SC.step=0; SC.view="board"; render(); window.scrollTo(0,0) }

/* ---------- the room ---------- */
function scClassroom(slug,pos){
  const c=scCourse(slug), g=scGate(), s=SC.st.state; if(!c||!c.lessons.length) return scWhyMsg("course");
  const l=c.lessons.find(x=>x.pos===+pos)||c.lessons[0], back=`<a class="b g" href="#/course/${c.slug}">Back to the course</a>`;
  if(!s.signed_in) return scMsg("Sign in to start",`Your lessons and progress are saved to your account.`,`<a class="b" href="#/account">Sign in or create an account</a>${back}`);
  if(!g.open) return scMsg("Not open yet","Our AI teachers are being tried by a small group first.",back);
  if(g.age!=null&&g.age<c.min_age&&!g.staff) return scMsg("This course is for older learners",`It is for people aged ${c.min_age} and over.`,back);
  if(!g.accepted) return `<div class="sc">${scHead()}<section class="band"><div class="in" style="max-width:760px"><div class="row">${scFace(c.teacher,72)}${SC_AI}</div><h2>Before your first lesson</h2><div class="card">${TUTOR_RULES}</div><div class="row">${g.under13?"":`<button class="b" type="button" onclick="tutorAccept().then(()=>scLoad(true))">I understand: start learning</button>`}${back}</div></div></section></div>`;
  if(g.minor&&!g.consented) return `<div class="sc">${scHead()}<section class="band"><div class="in" style="max-width:760px"><h2>Ask a parent or guardian</h2><p class="big sub">You are under 18, so a parent or guardian has to agree first. We email them what the AI teachers are and what is saved.</p>${g.consent_requested_at?`<p class="note">We emailed ${esc(g.parent_email)}. Waiting for them to agree.</p>`:""}<form class="stack" onsubmit="tutorParent(event).then(()=>scLoad(true))"><label class="f">Parent or guardian email<input id="echo-parent" type="email" required></label><div class="row"><button class="b">${g.consent_requested_at?"Send again":"Send email"}</button>${back}</div></form></div></section></div>`;
  if(SC.key!==c.slug+"/"+l.pos) scEnter(c,l);
  const d=scDone(), phone=scNarrow.matches, v=SC.view, calm=scMem("still")||scLite();
  const bar=`<header class="bar1"><a class="b s sw" href="#/course/${c.slug}">${phone?"Leave":"Save and leave"}</a><select aria-label="Choose a lesson" onchange="scPick('${c.slug}',this.value)">${c.lessons.map(x=>`<option value="${x.pos}" ${x.n===l.n?"selected":""}>${scLessonDone(x,d)?"✓ ":scLocked(c,x)?"🔒 ":""}Lesson ${x.pos} of ${c.lessons.length}: ${esc(x.title)}</option>`).join("")}</select><span class="gap"></span>
    ${window.speechSynthesis?`<button type="button" class="b s sw" aria-pressed="${!!scMem("voice")}" onclick="scSwitch('voice')">Voice</button>`:""}<button type="button" class="b s sw wide" aria-pressed="${!!scMem("still")}" onclick="scSwitch('still')">Less movement</button><button type="button" class="b s sw wide" aria-pressed="${scLite()}" onclick="scLightTurn()">Light mode</button></header>
    <h1 class="sr">${esc(c.subject)}, lesson ${l.pos}: ${esc(l.title)}</h1>${SC_LIVE?"":`<div class="hidden-note">Hidden preview. Visitors cannot see this page.</div>`}`;
  if(scLocked(c,l)) return `<div class="sc room">${bar}<main class="desk one"><section class="board"><div class="canvas" style="align-items:flex-start">${scFace(c.teacher,96)}<h2>Lesson ${l.pos} is part of the full course</h2><p class="big sub">Lesson 1 is free. Enrolment for the full course is not open yet, and nothing is charged.</p><div class="row"><a class="b" href="#/classroom/${c.slug}/1">Open lesson 1</a>${back}</div></div></section></main></div>`;
  // a drawing is drawn once; a redraw of the same board stays still
  const now=[SC.key,SC.step,SC.bm].join(), still=calm||SC.drawn===now; SC.drawn=now;
  const word=T.err||scBlocked()||T.note||scLimit(), alert=word?`<p class="note" role="alert">${esc(word)}</p>`:"";
  return `<div class="sc room ${still?"still":""} ${calm?"calm":""}">${bar}<main class="desk">
    ${phone&&v!=="board"?"":`<section class="board" aria-label="Teaching board"><nav class="five" aria-label="Lesson steps">${SC_STEPS.map((x,i)=>`<button type="button" ${i===SC.step?'aria-current="step"':""} onclick="scStep(${i})">${x}</button>`).join("")}</nav>
      ${phone||lvOn()?scTeach(c)+(lvOn()?lvCtl():""):""}<div class="canvas">${scBoard(c,l,d)}</div>${phone||lvOn()?"":scTeach(c)}${alert}${lvOn()?"":scCtl(c)}</section>`}
    ${phone&&v==="board"?"":`<aside class="side" aria-label="Practice, questions and notes">${phone?"":`<div class="stabs" role="group" aria-label="Show">${[["practice","Practice"],["ask","Ask"],["notes","Notes"]].map(([k,t])=>`<button type="button" aria-pressed="${SC.tab===k}" onclick="scTab('${k}')">${t}</button>`).join("")}</div>`}<div class="pan">${phone?alert:""}${scSide(c,l,d)}${phone?`<div class="row"><button type="button" class="b g s" aria-pressed="${!!scMem("still")}" onclick="scSwitch('still')">Less movement</button><button type="button" class="b g s" aria-pressed="${scLite()}" onclick="scLightTurn()">Light mode</button></div>`:""}</div></aside>`}</main>
    ${phone?`<nav class="mtabs" aria-label="Classroom views">${[["board","Board"],["teacher","Teacher"],["practice","Practice"]].map(([k,t])=>`<button type="button" aria-pressed="${v===k}" onclick="scView('${k}')">${t}</button>`).join("")}</nav>`:""}
    ${T.report?`<dialog open class="rep" aria-label="Report this answer"><h3>Report this answer</h3><form class="stack" onsubmit="tutorReportSend(event)"><label class="f">What is wrong?<select name="reason" required><option value="harmful">Harmful or unsafe</option><option value="wrong">Wrong or misleading</option><option value="age">Inappropriate for my age</option><option value="uncomfortable">Made me uncomfortable</option><option value="other">Other</option></select></label><label class="f">Anything to add? (optional)<textarea name="details" maxlength="1000" rows="3"></textarea></label><div class="row"><button class="b">Send report</button><button type="button" class="b g" onclick="T.report=null;render()">Cancel</button></div></form></dialog>`:""}</div>`;
}
