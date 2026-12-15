/* ---------- AI teachers: Echo first, more added from the admin page (closed launch: staff and listed testers only) ----------
   Loaded after accounts.js. Routes: #/tutor[/<slug>], #/tutor-consent/<token>. Admin tab "AI teachers" (adminTutor).
   Every rule is enforced in the database and the ai-tutor edge function; this file only draws. */
var T = { kind:"lesson", cert:null, tutor:null, st:null, loading:false, conv:null, lesson:1, msgs:[], sending:false, err:"", note:"", report:null, consent:null, admin:null, read:null };

const ECHO_SVG = (size=48,color="#5b49c6",name="Echo")=>`<svg viewBox="0 0 200 200" width="${size}" height="${size}" role="img" aria-label="${esc(name)}, an AI teacher" style="flex:none"><path d="M30 40a28 28 0 0 1 28-28h84a28 28 0 0 1 28 28v76a28 28 0 0 1-28 28H92l-38 34v-34H58a28 28 0 0 1-28-28z" fill="${/^#[0-9a-f]{6}$/i.test(color)?color:"#5b49c6"}"/><circle cx="76" cy="76" r="12" fill="#fffdf8"/><circle cx="124" cy="76" r="12" fill="#fffdf8"/><path d="M76 108q24 18 48 0" stroke="#ffc46b" stroke-width="8" fill="none" stroke-linecap="round"/><circle cx="164" cy="26" r="12" fill="#ffc46b" stroke="#fffdf8" stroke-width="4"/></svg>`;
const AI_LABEL = `<span class="tag" style="background:#eee7fc;color:#5b49c6;font-weight:700">AI teacher, not a person</span>`;

async function tutorLoad(force){
  if(T.loading || (T.st && !force)) return;
  T.loading=true;
  const r = await sb.rpc("tutor_state");
  T.loading=false;
  T.st = r.data || {signed_in:false, lessons:[]};
  // after a reload, reopen the learner's latest chat instead of an empty lesson screen
  if(!T.conv && !T.reopened && (T.st.conversations||[]).length){
    T.reopened=true;
    const t=c=>Date.parse(c.updated_at||c.last_at||c.created_at||0)||0;
    const last=[...T.st.conversations].filter(c=>!T.tutor||c.tutor===T.tutor).sort((x,y)=>t(y)-t(x))[0];
    if(last){ await tutorOpenConv(last.id); return }
  }
  if(routeName()==="tutor") render();
}
async function tutorOpenConv(id){
  const c=(T.st.conversations||[]).find(x=>x.id===id); if(!c) return;
  const m = await sb.from("tutor_messages").select("id,role,body,hidden,fixed,redacted,check_result,created_at").eq("conversation_id",id).order("created_at");
  T.conv=id; T.lesson=c.lesson; T.kind=c.kind||"lesson"; T.msgs=m.data||[]; T.err=""; T.note=""; render(); tutorScroll();
}
function tutorNew(n,kind){ T.kind=kind||"lesson"; T.conv=null; T.lesson=n; T.msgs=[]; T.err=""; T.note=""; render() }
function tutorStart(){ const b=$("#echo-text"); if(!b) return; b.disabled=false; b.value="Please start the lesson."; tutorSend() }
function tutorScroll(){ setTimeout(()=>{ const b=$("#echo-log"); if(b) b.scrollTop=b.scrollHeight },30) }
async function tutorSend(e){
  e && e.preventDefault();
  const box=$("#echo-text"); const text=(box && box.value || "").trim();
  if(!text || T.sending) return;
  T.sending=true; T.err=""; T.note="";
  T.msgs.push({id:"tmp", role:"user", body:text}); box.value=""; render(); tutorScroll();
  const r = await sb.functions.invoke("ai-tutor",{body:{action:"chat", conversation:T.conv, lesson:T.lesson, kind:T.kind, text}});
  T.sending=false;
  let d=r.data||{};
  if(r.error && !r.data){
    const st=r.error.context && r.error.context.status;
    try{ d=await r.error.context.json() }catch(_){ d={} }
    if(st===401) d={ok:false, error:"Your sign-in has expired. Please sign out, sign in again, and try once more."};
    else if(!d.error && !d.blocked) d={ok:false, error:curTutor().name+" could not be reached just now. Check your internet connection and try again."};
  }
  T.msgs=T.msgs.filter(m=>m.id!=="tmp");
  if(!d.ok){ T.err=d.blocked||d.error||"No answer just now. Please try again."; if(!d.blocked) $("#echo-text") && ($("#echo-text").value=text); render(); return }
  T.conv=d.conversation;
  T.msgs.push({id:d.user_message, role:"user", body:text});
  if(d.redacted){ T.note=d.redacted; const m=await sb.from("tutor_messages").select("body").eq("id",d.user_message).maybeSingle(); if(m.data) T.msgs[T.msgs.length-1].body=m.data.body }
  T.msgs.push({id:d.reply.id, role:"assistant", body:d.reply.body, fixed:d.reply.fixed, check_result:d.reply.check});
  await tutorLoad(true); render(); tutorScroll();
}
async function tutorAccept(){ const r=await sb.rpc("tutor_accept_terms"); if(r.error) return toast(r.error.message); await tutorLoad(true) }
async function tutorParent(e){
  e.preventDefault(); const em=$("#echo-parent").value.trim(); if(!em) return;
  const r=await sb.functions.invoke("ai-tutor",{body:{action:"consent_email", parent_email:em}});
  if(!r.data?.ok) return toast(r.data?.error||"The email could not be sent.");
  toast("Email sent. The AI teachers unlock when your parent or guardian agrees."); await tutorLoad(true);
}
async function tutorDelete(){
  if(!T.conv || !confirm("Remove this chat from your list? SeastackSchool keeps a copy of every chat as a record for 12 months (see the Privacy page). Staff can see it only if it is reported or flagged, or for a quality check.")) return;
  const r=await sb.rpc("tutor_delete_conversation",{p_id:T.conv}); if(r.error) return toast(r.error.message);
  T.conv=null; T.msgs=[]; toast("Chat removed from your list"); await tutorLoad(true);
}
function tutorReportOpen(id){ T.report=id; render() }
async function tutorReportSend(e){
  e.preventDefault(); const f=e.target;
  const r=await sb.rpc("tutor_report",{p_message:T.report, p_reason:f.reason.value, p_details:f.details.value});
  if(r.error) return toast(r.error.message);
  const m=T.msgs.find(x=>x.id===T.report); if(m) m.hidden=true;
  T.report=null; toast("Thanks. A person at SeastackSchool will look at this."); render();
}

function checkBox(c){
  if(!c || !c.exercise) return "";
  return `<div class="small" style="margin-top:8px;padding:8px 10px;border-radius:10px;background:${c.passed?"#edf4e8":"#fff4e2"}">
    <b>${c.passed?"Exercise "+esc(c.exercise)+" passed":"Exercise "+esc(c.exercise)+": not yet"}</b>
    ${(c.criteria||[]).map(k=>`<div>${k.met?"✓":"○"} ${esc(k.name)}</div>`).join("")}
    ${c.tip?`<div style="margin-top:4px">Tip: ${esc(c.tip)}</div>`:""}</div>`;
}
function tutorList(){ return (T.st && T.st.tutors) || [] }
function curTutor(){
  const slug=location.hash.split("/")[2]||"", list=tutorList();
  return list.find(t=>t.slug===slug) || list.find(t=>t.slug===T.tutor) || list[0] || {slug:"echo",name:"Echo",subject:"",tagline:"",color:"#5b49c6"};
}
function bubble(m, first, tu){
  if(m.role==="user") return `<div style="align-self:flex-end;max-width:85%;background:#eee7fc;color:#2d2a4c;padding:10px 14px;border-radius:16px 16px 4px 16px;white-space:pre-wrap">${esc(m.body)}</div>`;
  if(m.hidden) return `<div class="small muted" style="align-self:flex-start">This answer was reported and is hidden while a person reviews it.</div>`;
  return `<div style="align-self:flex-start;max-width:88%;display:flex;gap:8px;align-items:flex-start">${ECHO_SVG(30,tu.color,tu.name)}
    <div><div class="small" style="color:${tu.color};font-weight:700;margin-bottom:2px">${esc(tu.name)} · AI teacher</div>
    <div style="background:#fff;border:1px solid #e2d9e9;padding:10px 14px;border-radius:4px 16px 16px 16px;white-space:pre-wrap">${esc(m.body)}</div>
    ${checkBox(m.check_result)}
    ${first?`<div class="small muted" style="margin-top:4px">${esc(tu.name)} is an AI teacher, not a person. It can make mistakes: check anything important.</div>`:""}
    ${m.id && m.id!=="tmp" && window.speechSynthesis?`<button class="small" style="background:none;border:0;color:#5b49c6;font-weight:700;cursor:pointer;padding:4px 10px 4px 0" aria-label="Read this answer out loud" onclick="tutorSpeak(this,'${m.id}')">${T.speaking===m.id?"■ Stop":"🔊 Read out"}</button>`:""}${m.id && m.id!=="tmp" && !m.fixed?`<button class="small" style="background:none;border:0;color:#8a7f99;text-decoration:underline;cursor:pointer;padding:4px 0" onclick="tutorReportOpen('${m.id}')">Report this answer</button>`:""}</div></div>`;
}
function tutorIntro(tu){
  return `<div style="display:flex;gap:16px;align-items:center;margin-bottom:10px">${ECHO_SVG(64,tu.color,tu.name)}<div><h2 style="margin:0">Meet ${esc(tu.name)}, your AI teacher</h2>${AI_LABEL}</div></div>
  <p>${esc(tu.name)} is an AI, not a person. Seastack built it to lead live lessons on one subject: <b>${esc(tu.subject)}</b>. ${esc(tu.tagline)}</p>`;
}
function tutorPicker(tu){
  const list=tutorList(); if(list.length<2) return "";
  return `<div class="chips" role="group" aria-label="Choose an AI teacher" style="margin-bottom:14px">${list.map(t=>`<a class="chip" href="#/tutor/${t.slug}" aria-pressed="${t.slug===tu.slug}" style="text-decoration:none;display:inline-flex;gap:6px;align-items:center">${ECHO_SVG(20,t.color,t.name)}${esc(t.name)} · ${esc(t.subject)}${t.enabled===false?" (hidden: staff only)":""}</a>`).join("")}</div>`;
}
const TUTOR_RULES = `<ul class="small" style="margin:8px 0 0;padding-left:18px">
  <li><b>Who it's for:</b> adults (18 and over) during this test period. Learners under 18 cannot use the AI teachers yet.</li>
  <li>AI teachers can make mistakes. Check anything important.</li>
  <li>They won't help with homework you'll hand in as your own, or with medical, legal or money advice.</li>
  <li>Don't share personal details like your address, school or phone number. If you do, we'll remove them.</li>
  <li>Your chats are saved for 12 months so we can keep the AI teachers safe. Under 18, your parent can see which lessons you covered. SeastackSchool staff read a chat only if something is reported or flagged, or to check quality. Chats are not used to train AI models. "Remove chat" hides a chat from your list; SeastackSchool still keeps it as a record for 12 months.</li>
  <li>See something wrong or upsetting? Press <b>Report this answer</b>.</li>
  <li><b>If you're in danger or thinking about hurting yourself</b>, contact your local emergency number now, or find a free helpline at findahelpline.com.</li></ul>`;

function tutorPage(){
  if(T.st && !!A.user !== !!T.st.signed_in){ T.st=null; T.msgs=[]; T.conv=null }
  if(!T.st){ tutorLoad(); return `<div class="wrap page"><p class="muted">Loading…</p></div>` }
  const s=T.st, g=s.gate||{}, tu=curTutor();
  if(T.tutor!==tu.slug){ T.tutor=tu.slug; T.conv=null; T.msgs=[]; T.lesson=null }
  const lessons=(s.lessons||[]).filter(l=>l.tutor===tu.slug);
  const outline = `<ol class="small" style="padding-left:18px">${lessons.map(l=>`<li><b>${esc(l.title)}</b>: ${esc(l.summary)}</li>`).join("")}</ol>`;
  const head=`${tutorPicker(tu)}${tutorIntro(tu)}`;
  if(!s.signed_in) return `<div class="wrap page" style="max-width:760px">${head}<div class="notice" style="display:flex;gap:10px;align-items:center;flex-wrap:wrap;margin-bottom:14px"><span><b>Staff and testers:</b> sign in to try the AI teachers. Everyone else: our AI teachers are being tried by a small group first.</span><a class="btn sm" href="#/account">Sign in</a></div>${courseFacts(tu)}<h3>The ${lessons.length} lessons</h3>${outline}</div>`;
  if(!g.open) return `<div class="wrap page" style="max-width:760px">${head}<div class="notice" style="margin-bottom:14px">You're signed in as <b>${esc((A.user&&A.user.email)||"")}</b>. This account isn't on the tester list yet, so the AI teachers are locked for it. Our AI teachers are being tried by a small group first. If you're staff or a tester, sign out and sign in with that account (My account → Sign out).</div>${courseFacts(tu)}<h3>The ${lessons.length} lessons</h3>${outline}</div>`;
  if(!lessons.length) return `<div class="wrap page" style="max-width:760px">${head}<div class="notice">This tutor has no lessons yet.</div></div>`;
  if(!g.accepted) return `<div class="wrap page" style="max-width:760px">${head}<div class="box"><h3 style="margin-top:0">Good to know before you start</h3>${TUTOR_RULES}
    ${(g.under13||g.minor)?`<div class="notice" style="margin-top:12px">AI teachers are for adults (18 and over) during this test period.</div>`:`<button class="btn" style="margin-top:14px" onclick="tutorAccept()">I understand: start learning</button>`}</div></div>`;
  if(g.minor && !g.consented && !g.under13) return `<div class="wrap page" style="max-width:760px">${head}<div class="box"><h3 style="margin-top:0">Ask a parent or guardian</h3>
    <p>Because you're under 18, a parent or guardian needs to agree before you use the AI teachers. We'll email them what the AI teachers are and what is saved. They unlock when your parent presses "I agree".</p>
    ${g.consent_requested_at?`<div class="notice" style="margin-bottom:10px">We emailed ${esc(g.parent_email)}. Waiting for them to agree.</div>`:""}
    <form onsubmit="tutorParent(event)" style="display:flex;gap:8px;flex-wrap:wrap"><label class="sr" for="echo-parent">Parent or guardian email</label><input id="echo-parent" type="email" required placeholder="Parent or guardian email" style="flex:1;min-width:220px;padding:10px;border-radius:10px;border:1px solid #d9cfe2"><button class="btn">${g.consent_requested_at?"Send again":"Send email"}</button></form></div></div>`;
  const done=new Set((s.progress||[]).map(p=>p.lesson+":"+p.exercise));
  const lessonDone=l=>(l.exercises||[]).every(e=>done.has(l.n+":"+e.id));
  const acc=tu.access||{}, staff=!!g.staff, ver=acc.version;
  const locked=l=>!staff && !ver && l.pos>(tu.free_lessons??1);
  const canAsk=staff || ver==="anytime";
  const doneCount=lessons.filter(lessonDone).length, complete=doneCount===lessons.length;
  let cur=lessons.find(l=>l.n===T.lesson)||lessons[0]; T.lesson=cur.n;
  const isQ=T.kind==="question";
  const firstAi=T.msgs.findIndex(m=>m.role==="assistant");
  const convs=(s.conversations||[]).filter(c=>c.tutor===tu.slug);
  const lockedNow=!isQ && locked(cur), askLocked=isQ && !canAsk;
  const why=s.blocked || (lockedNow?"Unlock the course to continue with lesson "+cur.pos+".":"") || (askLocked?"Open questions come with the any-time course.":"");
  const pct=Math.round(doneCount/lessons.length*100);
  return `<div class="wrap page">
    ${tutorPicker(tu)}
    <div style="display:flex;gap:12px;align-items:center;flex-wrap:wrap;margin-bottom:6px">${ECHO_SVG(44,tu.color,tu.name)}<div><h2 style="margin:0">${esc(tu.subject)}</h2><span class="muted small">Taught by ${esc(tu.name)} · </span>${AI_LABEL}</div></div>
    <div style="display:flex;gap:10px;align-items:center;flex-wrap:wrap;margin-bottom:12px">
      <div style="flex:1;min-width:180px;height:10px;border-radius:5px;background:#eee7fc" role="progressbar" aria-valuenow="${doneCount}" aria-valuemin="0" aria-valuemax="${lessons.length}" aria-label="Course progress"><div style="height:10px;border-radius:5px;width:${pct}%;background:${tu.color}"></div></div>
      <b>${doneCount} of ${lessons.length} lessons</b>
      <span class="tag ${ver?"ok":"group"}">${ver==="anytime"?"Any-time course":ver==="team"?"Team class":staff?"Staff access":"Lesson 1 free"}</span>
      <span class="small muted">${acc.used||0}/${acc.cap??tu.course_cap} course messages · ${g.used_day}/${g.daily_cap} today${g.tester||staff?" · test access":""}</span></div>
    ${complete?certBox(tu):""}
    <div style="display:grid;grid-template-columns:minmax(200px,270px) 1fr;gap:16px" class="echo-grid">
      <aside><div class="box" style="padding:12px">
        ${tu.anytime_enabled!==false?`<button class="btn ${isQ?"":"ghost"} sm" style="width:100%;margin-bottom:10px" onclick="tutorNew(${cur.n},'question')">Ask ${esc(tu.name)} a question${canAsk?"":" 🔒"}</button>`:""}
        <h3 style="margin:0 0 8px;font-size:1rem">Lessons</h3>
        ${lessons.map(l=>`<button onclick="tutorNew(${l.n})" style="display:block;width:100%;text-align:left;padding:8px;border-radius:8px;border:0;cursor:pointer;margin-bottom:2px;background:${!isQ&&l.n===cur.n?"#eee7fc":"transparent"};color:inherit">${lessonDone(l)?"✓":locked(l)?"🔒":l.pos+"."} ${esc(l.title)}<div class="small muted">${l.pos<=(tu.free_lessons??1)&&!ver&&!staff?"Free · ":""}${(l.exercises||[]).filter(e=>done.has(l.n+":"+e.id)).length}/${(l.exercises||[]).length} exercises</div></button>`).join("")}
        ${convs.length?`<h3 style="margin:14px 0 6px;font-size:1rem">Earlier chats</h3>${convs.slice(0,10).map(c=>`<button onclick="tutorOpenConv('${c.id}')" class="small" style="display:block;width:100%;text-align:left;padding:6px 8px;border:0;border-radius:8px;cursor:pointer;background:${c.id===T.conv?"#eee7fc":"transparent"};color:inherit">${c.kind==="question"?"Questions":"Lesson "+((lessons.find(l=>l.n===c.lesson)||{}).pos||"")} · ${fmtDay(new Date(c.last_at))}</button>`).join("")}`:""}
      </div></aside>
      <section class="box" style="display:flex;flex-direction:column;min-height:480px;padding:0;overflow:hidden">
        <div style="padding:10px 14px;border-bottom:1px solid #e2d9e9;display:flex;gap:8px;align-items:center;flex-wrap:wrap"><b>${isQ?"Ask "+esc(tu.name)+" anything about the course or AI":"Lesson "+cur.pos+": "+esc(cur.title)}</b>
          <span class="small" style="margin-left:auto;color:#5b49c6;font-weight:700">${esc(tu.name)}: AI teacher, not a person</span>
          ${T.conv?`<button class="btn ghost sm" onclick="tutorNew(${cur.n},T.kind)">New chat</button><button class="btn ghost sm" onclick="tutorDelete()">Remove chat</button>`:""}</div>
        ${lockedNow||askLocked?unlockBox(tu):`<div id="echo-log" style="flex:1;overflow-y:auto;padding:14px;display:flex;flex-direction:column;gap:12px;max-height:60vh">
          ${T.msgs.length?"":`<div class="muted small">${isQ?`Ask about anything in the course, or about using AI in daily life, study or work. ${esc(tu.name)} stays on this subject.`:esc(cur.summary)+`<br><br>${esc(tu.name)} leads the lesson step by step: it explains, shows examples, asks you to try, and gives feedback. You can ask a question at any time.<br><br><button class="btn" type="button" onclick="tutorStart()" ${why?"disabled":""}>Start lesson ${cur.pos}</button>`}</div>`}
          ${T.msgs.map((m,i)=>bubble(m,i===firstAi,tu)).join("")}
          ${T.sending?`<div class="small muted" style="display:flex;gap:6px;align-items:center">${ECHO_SVG(22,tu.color,tu.name)} ${esc(tu.name)} is writing…</div>`:""}
        </div>
        ${T.note?`<div class="notice small" style="margin:0 14px 8px">${esc(T.note)}</div>`:""}
        ${T.err||why?`<div class="notice small" style="margin:0 14px 8px">${esc(T.err||why)}</div>`:""}
        <form onsubmit="tutorSend(event)" style="display:flex;gap:8px;padding:12px;border-top:1px solid #e2d9e9">
          <label class="sr" for="echo-text">Message to ${esc(tu.name)}</label>
          <textarea id="echo-text" rows="2" maxlength="${g.max_input_chars||2000}" placeholder="Write to ${esc(tu.name)}…" style="flex:1;min-width:0;resize:vertical;padding:10px;border-radius:10px;border:1px solid #d9cfe2;font:inherit" onkeydown="if(event.key==='Enter'&&!event.shiftKey){tutorSend(event)}" ${why||T.sending?"disabled":""}></textarea>
          ${(window.SpeechRecognition||window.webkitSpeechRecognition)?`<button type="button" id="echo-mic" class="btn ghost" aria-label="Speak instead of typing" title="Speak instead of typing" onclick="tutorListen()" style="padding:0 14px;font-size:20px" ${why||T.sending?"disabled":""}>🎤</button>`:""}
          <button class="btn" ${why||T.sending?"disabled":""}>Send</button></form>`}
      </section>
    </div>
    ${tu.notice?`<div class="notice small" style="margin-top:14px">${esc(tu.notice)}</div>`:""}
    <details style="margin-top:14px"><summary class="small">About the AI teachers and your chats</summary>${TUTOR_RULES}</details>
    ${T.report?`<dialog open style="position:fixed;inset:0;margin:auto;max-width:420px;z-index:50;padding:20px;border-radius:14px"><h3 style="margin-top:0">Report this answer</h3>
      <form onsubmit="tutorReportSend(event)"><div class="field"><label for="rr">What is wrong?</label><select id="rr" name="reason" required><option value="harmful">Harmful or unsafe</option><option value="wrong">Wrong or misleading</option><option value="age">Inappropriate for my age</option><option value="uncomfortable">Made me uncomfortable</option><option value="other">Other</option></select></div>
      <div class="field"><label for="rd">Anything to add? (optional)</label><textarea id="rd" name="details" maxlength="1000" rows="3"></textarea></div>
      <div style="display:flex;gap:8px"><button class="btn">Send report</button><button type="button" class="btn ghost" onclick="T.report=null;render()">Cancel</button></div></form></dialog>`:""}
  </div>
  <style>@media(max-width:760px){.echo-grid{grid-template-columns:1fr!important}.echo-grid aside{order:2}}</style>`;
}

/* ---------- course: prices, unlock, certificate ---------- */
function priceText(tu, v){
  const launch=tu["price_"+v+"_launch"], reg=tu["price_"+v];
  const f=x=>"$"+Number(x).toLocaleString("en-US",{maximumFractionDigits:2});
  if(tu.launch_pricing && launch!=null) return `<b>${f(launch)}</b> launch price${reg!=null?` <span class="muted">(then ${f(reg)})</span>`:""}`;
  if(reg!=null) return `<b>${f(reg)}</b>`;
  return `<span class="muted">Price coming soon</span>`;
}
function courseFacts(tu){
  const n=tu.lesson_count||0;
  return `<div class="grid2" style="margin:12px 0">
    ${tu.team_enabled!==false?`<div class="box"><h3 style="margin:0 0 4px">Team class</h3><p class="small" style="margin:0 0 6px">Learn in a small group with ${esc(tu.name)} at set times: ${tu.team_per_week} classes a week, about ${Math.ceil(n/(tu.team_per_week||3))} weeks.</p>${priceText(tu,"team")} <span class="small muted">per person</span></div>`:""}
    ${tu.anytime_enabled!==false?`<div class="box"><h3 style="margin:0 0 4px">Any-time course</h3><p class="small" style="margin:0 0 6px">One-on-one with ${esc(tu.name)} whenever suits you, plus open questions about the course and AI.</p>${priceText(tu,"anytime")}</div>`:""}
  </div>
  <p class="small muted">${n} lessons of about 45 minutes · ${esc(tu.level||"Beginner")} · ages ${tu.min_age||13}+ · lesson 1 is free · one-time price, no subscription · ends with a graded final project and a "Completed at SeastackSchool" certificate.${tu.audience?" "+esc(tu.audience):""}</p>`;
}
function unlockBox(tu){
  return `<div style="padding:18px;flex:1"><h3 style="margin-top:0">Unlock the course</h3>
    <p>Lesson 1 is free. Unlock the course to continue with all ${tu.lesson_count} lessons and the certificate.</p>
    ${courseFacts(tu)}
    <div class="notice small">Buying isn't open yet. Nothing is charged. Testers: ask SeastackSchool to unlock the course for you.</div></div>`;
}
function certBox(tu){
  if(tu.certificate) return `<div class="ok" style="padding:12px;border-radius:12px;margin-bottom:12px">🎓 Course completed. <a href="#/certificate/${tu.certificate}">See your certificate</a> · anyone with the link can check it.</div>`;
  return `<div class="ok" style="padding:12px;border-radius:12px;margin-bottom:12px"><b>🎓 You completed the course!</b> Choose the name to show on your certificate (it can be public, so a first name is fine).
    <form onsubmit="certClaim(event,'${tu.slug}')" style="display:flex;gap:8px;margin-top:8px;flex-wrap:wrap"><label class="sr" for="cert-name">Name on the certificate</label><input id="cert-name" required minlength="2" maxlength="60" placeholder="Name to show" style="flex:1;min-width:180px"><button class="btn sm">Get my certificate</button></form></div>`;
}
async function certClaim(e, slug){
  e.preventDefault(); const r=await sb.rpc("tutor_certificate_claim",{p_tutor:slug, p_name:$("#cert-name").value});
  if(r.error) return toast(r.error.message);
  location.hash="#/certificate/"+r.data; T.st=null;
}
async function certLoad(id){ const r=await sb.rpc("tutor_certificate_view",{p_id:id}); T.cert={id, d:r.data||{found:false}}; render() }
function certPage(id){
  if(!/^[0-9a-f-]{36}$/i.test(id||"")) return `<div class="wrap page"><div class="notice">This certificate link is not complete.</div></div>`;
  if(!T.cert || T.cert.id!==id){ certLoad(id); return `<div class="wrap page"><p class="muted">Loading…</p></div>` }
  const d=T.cert.d;
  if(!d || !d.found) return `<div class="wrap page"><div class="notice">No certificate was found at this link.</div></div>`;
  return `<div class="wrap page" style="max-width:720px"><div class="box" style="text-align:center;padding:32px 20px;border:3px solid #5b49c6">
    ${d.withdrawn?`<div class="notice"><b>This certificate was withdrawn.</b> It is no longer valid.</div>`:""}<div class="small muted" style="letter-spacing:.1em;text-transform:uppercase">SeastackSchool</div>
    <h1 style="margin:10px 0 4px">Completed at Seastack AI School</h1>
    <p style="font-size:1.4rem;margin:16px 0 4px"><b>${esc(d.name)}</b></p>
    <p>completed the ${d.lessons}-lesson course</p><p style="font-size:1.2rem"><b>${esc(d.course)}</b></p>
    <p class="small">on ${new Date(d.issued_at).toLocaleDateString("en-GB",{day:"numeric",month:"long",year:"numeric"})}, including a graded final project.</p>
    <p class="small muted" style="margin-top:20px">Taught by ${esc(d.tutor)}, an AI teacher made by Seastack (not a person). This is a SeastackSchool course certificate, not an official qualification.</p>
    <p class="small muted">Check link: ${esc(location.href)}</p></div></div>`;
}

/* ---------- parent consent page ---------- */
async function consentLoad(tok){
  const r=await sb.rpc("tutor_consent_info",{p_token:tok});
  T.consent={tok, info:r.data||{found:false}}; render();
}
async function consentSet(agree){
  const r=await sb.rpc("tutor_consent_set",{p_token:T.consent.tok, p_agree:agree});
  if(r.error) return toast(r.error.message);
  toast(agree?"Thank you. The AI teachers are now unlocked.":"Done. The AI teachers are locked again."); consentLoad(T.consent.tok);
}
function consentPage(tok){
  if(!/^[0-9a-f-]{36}$/i.test(tok||"")) return `<div class="wrap page"><div class="notice">This link is not complete. Please open it again from the email.</div></div>`;
  if(!T.consent || T.consent.tok!==tok){ consentLoad(tok); return `<div class="wrap page"><p class="muted">Loading…</p></div>` }
  const i=T.consent.info;
  if(!i || !i.found) return `<div class="wrap page"><div class="notice">This link is not valid any more. If you asked for a new email, use the newest one.</div></div>`;
  return `<div class="wrap page" style="max-width:720px">
    <div style="display:flex;gap:16px;align-items:center;margin-bottom:10px">${ECHO_SVG(64)}<div><h2 style="margin:0">${esc(i.name)} would like to use our AI teachers</h2>${AI_LABEL}</div></div>
    <p><b>Our AI teachers are AIs, not people.</b> Seastack made them, and each teaches one subject (Echo teaches how to talk to AI well). They refuse other topics, never ask for personal details, and remove any that are typed.</p>
    <div class="box"><h3 style="margin-top:0">What is saved and who sees it</h3>${TUTOR_RULES}</div>
    <div class="box" style="margin-top:14px"><h3 style="margin-top:0">${esc(i.name)}'s progress</h3>
      <p class="small">Messages this month: <b>${i.messages_month}</b></p>
      <p class="small">Lessons with at least one exercise passed: ${i.lessons_done.length?i.lessons_done.map(esc).join(", "):"none yet"}</p>
      <p class="small muted">You see topics only, not the chats. To ask SeastackSchool to review a chat, use the Help page.</p></div>
    <div style="display:flex;gap:10px;margin-top:16px;flex-wrap:wrap">
      ${i.consented?`<span class="tag ok">You agreed</span><button class="btn ghost" onclick="consentSet(false)">Withdraw my agreement (locks the AI teachers)</button>`
        :`<button class="btn" onclick="consentSet(true)">I agree</button><span class="small muted" style="align-self:center">The AI teachers stay locked until you agree.</span>`}
    </div></div>`;
}

/* ---------- staff: AI teacher tab ---------- */
async function adminTutorLoad(){
  const [r,l]=await Promise.all([sb.rpc("staff_tutor_overview"), sb.rpc("staff_tutor_list")]);
  T.admin = r.error ? {error:r.error.message} : r.data; if(!r.error) T.admin.tutors=l.data||[]; render();
}
/* ---------- staff: what a report was about, and who approved each lesson ---------- */
const tutorDraw = b => b&&window.scDrawing ? `<div class="sc calm" style="background:#fff;border:1px solid #e2d9e9;border-radius:8px;padding:12px;margin:6px 0;min-height:0"><b>On the board: ${esc(b.title||"")}</b>${scDrawing(b)}</div>` : "";
function reportContext(c){
  if(!c) return "";
  const m=c.marking;
  return `<p class="small"><b>${esc(c.course)}, lesson ${esc(c.pos)}: ${esc(c.title)}</b>${c.step?` · step ${esc(["","Explain","Show","Try","Check","Improve"][c.step]||c.step)}`:""} <br>AI teacher: ${esc(c.teacher)}, version ${esc(c.teacher_version)} · lesson version ${esc(c.version)}</p>
    ${tutorDraw(c.board)}${m?`<p class="small">Marking of exercise ${esc(m.exercise)}: <b>${m.passed?"passed":"not passed"}</b>. ${(m.criteria||[]).map(k=>`${k.met?"✓":"✗"} ${esc(k.name)}`).join(" · ")}</p>`:""}`;
}
const REVIEW_CHECKS = [["accurate","The facts and examples are correct"],["outcome","It says what the student will be able to do, and teaches that"],["exercises","The exercises and marking points test that skill fairly"],["age","It is suitable and safe for the course's age group"],["clear","It is clear and can be followed by all students, including with a screen reader"]];
/* ---------- the academic office: six departments on the accounts, roles and log that already exist ---------- */
const OFFICE = [["academic_affairs","Academic Affairs","Curriculum and academic standards",o=>`${o.approved} of ${o.lessons} lessons approved`],["ai_faculty","AI Faculty","Teacher settings and quality",o=>`${o.teachers.length} AI teachers`],
  ["student_records","Student Records","Progress, grades and competencies",o=>`${o.students} students with marked work`],["quality","Quality Assurance","Reviews, errors and approvals",o=>`${o.open_reports} open reports`],
  ["admissions","Admissions & Tuition","Enrolment and academic pricing",o=>`${o.enrolled} enrolled. Enrolment is closed`],["examinations","Examinations","Assessments and certification",o=>`${o.certificates} certificates. Closed to students`]];
async function officeLoad(){ const r=await sb.rpc("staff_school_office"); T.office=r.error?{error:r.error.message}:r.data; render() }
async function officeDo(f,a,ok){ const r=await sb.rpc(f,a); if(r.error) return toast(r.error.message); toast(ok); officeLoad() }
async function recordOpen(e){ e.preventDefault(); const f=new FormData(e.target), r=await sb.rpc("staff_student_record",{p_email:f.get("email"),p_tutor:f.get("tutor"),p_reason:f.get("reason")}); if(r.error) return toast(r.error.message); T.record={who:f.get("email"),data:r.data}; render() }
function officeBox(){
  const head=`<div class="box" style="margin-top:16px"><h3 style="margin-top:0">Seastack AI School: academic office</h3>`;
  if(!T.office){ officeLoad(); return head+`<p class="small muted">Loading…</p></div>` }
  const o=T.office; if(o.error) return head+`<div class="notice">${esc(o.error)}</div></div>`;
  const $$=v=>"$"+Number(v||0).toFixed(2);
  return head+`<div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(220px,1fr));gap:10px">${OFFICE.map(([k,n,w,f])=>`<div style="border:1px solid #e2d9e9;border-radius:10px;padding:12px"><b>${n}</b><p class="small muted" style="margin:2px 0">${w}</p><p class="small" style="margin:0">${f(o)}</p></div>`).join("")}</div>
    ${o.mine.includes("student_records")?`<h4 style="margin:16px 0 6px">Open a student's record</h4><form onsubmit="recordOpen(event)" style="display:flex;gap:8px;flex-wrap:wrap;align-items:end">
      <label class="field" style="margin:0">Student email<input name="email" type="email" required></label>
      <label class="field" style="margin:0">Course<select name="tutor">${o.teachers.map(t=>`<option value="${esc(t.slug)}">${esc(t.subject)}</option>`).join("")}</select></label>
      <label class="field" style="margin:0">Reason (saved in the log)<input name="reason" required minlength="5" maxlength="300"></label><button class="btn sm">Open</button></form>
      ${T.record?`<div class="sc calm" style="background:#fff;border:1px solid #e2d9e9;border-radius:8px;padding:12px;margin-top:10px;min-height:0"><p><b>${esc(T.record.who)}</b>, ${esc(T.record.data.course)} <button class="btn ghost sm" onclick="T.record=null;render()">Close</button></p>${scRecordView(T.record.data)}</div>`:""}`:""}
    ${A.boss?`<h4 style="margin:16px 0 6px">Monthly AI limit for each teacher</h4><p class="small muted">Empty means no limit of its own. The institution's budget always applies.</p>
      ${o.teachers.map(t=>`<form onsubmit="event.preventDefault();const v=this.b.value.trim();officeDo('boss_tutor_budget',{p_slug:'${esc(t.slug)}',p_amount:v===''?null:+v},'Saved')" style="display:flex;gap:8px;align-items:center;flex-wrap:wrap;padding:6px 0"><label class="small" style="min-width:170px" for="bt-${esc(t.slug)}">${esc(t.name)}: ${$$(t.spent)} used</label><input id="bt-${esc(t.slug)}" name="b" type="number" min="0" step="0.01" value="${t.budget??""}" style="width:110px"><button class="btn ghost sm">Save</button></form>`).join("")}
      <h4 style="margin:16px 0 6px">Who works in each department</h4>${(o.staff||[]).map(p=>p.role==="boss"?`<p class="small">${esc(p.email)}: admin boss, every department</p>`:`<div class="small" style="padding:6px 0"><b>${esc(p.email)}</b><div style="display:flex;gap:6px 14px;flex-wrap:wrap">${OFFICE.map(([k,n])=>`<label><input type="checkbox" ${p.departments.includes(k)?"checked":""} onchange="officeDo('boss_school_role',{p_email:'${esc(p.email)}',p_department:'${k}',p_add:this.checked},'Saved')"> ${n}</label>`).join("")}</div></div>`).join("")}`:""}</div>`;
}
async function reviewLoad(){ const r=await sb.rpc("staff_lesson_reviews"); T.reviews=r.error?{error:r.error.message}:(r.data||[]); render() }
async function reviewSave(e){
  e.preventDefault(); const f=new FormData(e.target), l=T.reviews.find(x=>x.n===T.reviewing);
  const r=await sb.rpc("boss_lesson_review",{p_lesson:l.n,p_version:l.version,p:{reviewer:f.get("reviewer"),qualification:f.get("qualification"),on:f.get("on"),decision:f.get("decision"),notes:f.get("notes"),checks:f.getAll("checks")}});
  if(r.error) return toast(r.error.message); T.reviewing=null; toast("Review saved"); reviewLoad();
}
function reviewBox(){
  const head=`<div class="box" style="margin-top:16px"><h3 style="margin-top:0">Lesson approval</h3>`;
  if(!T.reviews){ reviewLoad(); return head+`<p class="small muted">Loading…</p></div>` }
  if(T.reviews.error) return head+`<div class="notice">${esc(T.reviews.error)}</div></div>`;
  const now=l=>{ const r=l.reviews[0]; return !r?["Not reviewed",""]:r.version!==l.version?["Changed since review","bad"]:r.decision==="approved"?["Approved","ok"]:["Changes asked for","bad"] };
  const courses=[...new Set(T.reviews.map(l=>l.tutor))];
  return head+`<p class="small muted">Every lesson needs a qualified person's approval before students pay for it. Approval belongs to the exact text of the lesson: if the lesson changes, it has to be reviewed again. Reviews are never edited or deleted.</p>
    ${courses.map(c=>{ const a=T.reviews.filter(l=>l.tutor===c), ok=a.filter(l=>now(l)[0]==="Approved").length;
      return `<details ${a.some(l=>l.n===T.reviewing)||courses.length===1?"open":""}><summary style="min-height:44px;display:flex;align-items:center;gap:8px;cursor:pointer"><b>${esc(a[0].course)}</b> <span class="small muted">${esc(a[0].teacher)} · ${ok} of ${a.length} approved</span></summary>
      ${a.map(l=>{ const [t,k]=now(l), r=l.reviews[0]; return `<div style="border-top:1px solid #e2d9e9;padding:10px 0"><div style="display:flex;gap:8px;flex-wrap:wrap;align-items:center"><span>${l.pos}. ${esc(l.title)}</span><span class="tag ${k}">${t}</span><a class="small" href="#/classroom/${esc(c)}/${l.pos}">Open the lesson</a>${A.boss?`<button class="btn ghost sm" onclick="T.reviewing=${T.reviewing===l.n?"null":l.n};render()">${T.reviewing===l.n?"Close":"Record a review"}</button>`:""}</div>
        ${r?`<p class="small muted">${r.decision==="approved"?"Approved":"Changes asked for"} by ${esc(r.reviewer)} (${esc(r.qualification)}), ${esc(r.on)}${r.notes?`: ${esc(r.notes)}`:""}</p>`:""}
        ${T.reviewing===l.n?`<form onsubmit="reviewSave(event)" style="display:grid;gap:10px;max-width:640px;margin-top:8px">
          <p class="small">Record only a review that a real, qualified person has done.</p>
          <label class="field" style="margin:0">Reviewer's full name<input name="reviewer" required minlength="2" maxlength="80"></label>
          <label class="field" style="margin:0">Their qualification for this subject<input name="qualification" required minlength="2" maxlength="200"></label>
          <label class="field" style="margin:0">Date of the review<input name="on" type="date" required></label>
          ${REVIEW_CHECKS.map(([v,x])=>`<label class="small" style="display:flex;gap:8px;align-items:flex-start"><input type="checkbox" name="checks" value="${v}"> ${x}</label>`).join("")}
          <label class="field" style="margin:0">Notes<textarea name="notes" rows="3" maxlength="2000"></textarea></label>
          <label class="field" style="margin:0">Decision<select name="decision"><option value="changes">Changes needed</option><option value="approved">Approved</option></select></label>
          <button class="btn sm" style="justify-self:start">Save review</button></form>`:""}</div>` }).join("")}</details>` }).join("")}</div>`;
}
async function adminTutorSet(p){ const r=await sb.rpc("boss_tutor_settings",{p}); if(r.error) return toast(r.error.message); toast("Saved"); adminTutorLoad() }
async function adminTutorTester(e, add, email){
  e && e.preventDefault(); const em=email || $("#tt-email").value;
  const r=await sb.rpc("boss_tutor_tester",{p_email:em, p_add:add}); if(r.error) return toast(r.error.message); adminTutorLoad();
}
async function adminTutorRead(conv){
  const reason=prompt("Why are you opening this chat? (recorded in the activity log)"); if(!reason) return;
  const r=await sb.rpc("staff_tutor_read",{p_conv:conv, p_reason:reason}); if(r.error) return toast(r.error.message);
  T.read={conv, ...r.data}; render();
}
async function adminTutorResolve(id){
  const o=$("#to-"+id).value, n=$("#tn-"+id).value;
  const r=await sb.rpc("staff_tutor_resolve",{p_id:id, p_outcome:o, p_note:n}); if(r.error) return toast(r.error.message);
  toast("Report closed"); adminTutorLoad();
}
function adminTutor(){
  if(!T.admin){ adminTutorLoad(); return `<div class="wrap page">${adminHead()}<p class="muted">Loading…</p></div>` }
  if(T.admin.error) return `<div class="wrap page">${adminHead()}<div class="notice">${esc(T.admin.error)}</div></div>`;
  const a=T.admin, s=a.settings, money=v=>"$"+Number(v||0).toFixed(2);
  const pct=Math.min(100, Math.round(Number(a.spent_month)/Math.max(0.01,Number(s.monthly_budget_usd))*100));
  const OUT={no_problem:"No problem",answer_fixed:"Answer fixed",rules_changed:"Tutor rules changed",user_warned:"User warned",access_paused:"Pause user's AI teacher access",authorities:"Passed to the authorities"};
  return `<div class="wrap page">${adminHead()}
    <div style="display:flex;gap:12px;align-items:center;margin:8px 0">${ECHO_SVG(40)}<h3 style="margin:0">AI teachers</h3>${AI_LABEL}
      <span class="tag ${s.enabled?"ok":"group"}">${s.enabled?"Open to everyone":"Testers and staff only"}</span>${s.paused?`<span class="tag bad">Paused</span>`:""}<a class="small" href="#/tutor" style="margin-left:auto">Open the AI teachers</a></div>
    <div class="grid2">
      <div class="box"><h3 style="margin-top:0">This month</h3>
        <p>AI cost: <b>${money(a.spent_month)}</b> of ${money(s.monthly_budget_usd)} budget (${pct}%) · today ${money(a.spent_today)}</p>
        <div style="height:10px;border-radius:5px;background:#eee7fc"><div style="height:10px;border-radius:5px;width:${pct}%;background:${pct>=80?"#d9822b":"#5b49c6"}"></div></div>
        <p class="small muted">${a.messages_month} learner messages from ${a.learners_month} people. The AI teachers pause themselves at 100%; admins get an alert at 80%. The spend limit in the Anthropic Console is the second lock.</p>
        ${a.top.length?`<table class="small" style="width:100%"><thead><tr><th>Top users</th><th>Messages</th><th>Cost</th></tr></thead><tbody>${a.top.map(t=>`<tr><td>${esc(t.name)}</td><td>${t.messages}</td><td>${money(t.cost)}</td></tr>`).join("")}</tbody></table>`:""}</div>
      <div class="box"><h3 style="margin-top:0">Settings ${A.boss?"":"(admin boss only)"}</h3>
        <p class="small">Model: <b>${esc(s.model)}</b> · Students: ${s.daily_cap} messages a day, ${s.monthly_cap} a month · Staff: ${s.staff_daily_cap} a day, ${s.staff_monthly_cap} a month · answers up to ${s.max_output_tokens} tokens</p>
        ${A.boss?`<div style="display:flex;gap:8px;flex-wrap:wrap;align-items:end">
          <div class="field" style="margin:0"><label for="ts-model">Model</label><select id="ts-model">${["claude-sonnet-5-5","claude-haiku-5-5","claude-opus-5-5"].map(m=>`<option ${m===s.model?"selected":""}>${m}</option>`).join("")}</select></div>
          <div class="field" style="margin:0"><label for="ts-budget">Institution, monthly ($)</label><input id="ts-budget" type="number" min="0" value="${s.monthly_budget_usd}" style="width:110px"></div>
          <div class="field" style="margin:0"><label for="ts-day">Student, a day</label><input id="ts-day" type="number" min="0" value="${s.daily_cap}" style="width:80px"></div>
          <div class="field" style="margin:0"><label for="ts-month">Student, a month</label><input id="ts-month" type="number" min="0" value="${s.monthly_cap}" style="width:90px"></div>
          ${[["ts-sday","Staff, a day",s.staff_daily_cap,""],["ts-smonth","Staff, a month",s.staff_monthly_cap,""],["ts-stb","All students, monthly ($)",s.student_budget_usd??"","No limit"],["ts-sfb","All staff, monthly ($)",s.staff_budget_usd??"","No limit"]].map(([i,n,v,h])=>`<div class="field" style="margin:0"><label for="${i}">${n}</label><input id="${i}" type="number" min="0" value="${v}" placeholder="${h}" style="width:110px"></div>`).join("")}
          <button class="btn sm" onclick="adminTutorSet({model:$('#ts-model').value, monthly_budget_usd:$('#ts-budget').value, daily_cap:$('#ts-day').value, monthly_cap:$('#ts-month').value, staff_daily_cap:$('#ts-sday').value, staff_monthly_cap:$('#ts-smonth').value, student_budget_usd:$('#ts-stb').value, staff_budget_usd:$('#ts-sfb').value})">Save</button></div>
          <div style="display:flex;gap:8px;flex-wrap:wrap;margin-top:10px">
            <button class="btn ghost sm" onclick="adminTutorSet({paused:${!s.paused}})">${s.paused?"Restart the AI teachers":"Pause all AI teachers"}</button>
            <button class="btn ghost sm" onclick="if(confirm('${s.enabled?"Close the AI teachers to the public again?":"Open the enabled AI teachers to every eligible learner? Check the safety review and the lawyer items first."}'))adminTutorSet({enabled:${!s.enabled}})">${s.enabled?"Close to the public":"Open to everyone"}</button></div>`:""}
      </div></div>
    ${officeBox()}
    ${window.examBox?examBox()+qualityBox():""}
    ${reviewBox()}
    ${costReportBox()}
    ${tutorEditorBox()}
    <div class="box" style="margin-top:16px"><h3 style="margin-top:0">Testers (${a.testers.length})</h3>
      <p class="small muted">While the AI teachers are closed, only staff and these email addresses can use it. They still need a student or parent account (13+, under-18s with parent agreement).</p>
      ${a.testers.map(t=>`<span class="chip" style="margin:0 6px 6px 0">${esc(t)}${A.boss?` <button aria-label="Remove ${esc(t)}" style="border:0;background:none;cursor:pointer" onclick="adminTutorTester(null,false,'${esc(t)}')">×</button>`:""}</span>`).join("")||`<p class="small muted">No testers yet.</p>`}
      ${A.boss?`<form onsubmit="adminTutorTester(event,true)" style="display:flex;gap:8px;margin-top:8px"><label class="sr" for="tt-email">Tester email</label><input id="tt-email" type="email" required placeholder="tester@example.com" style="flex:1;max-width:320px"><button class="btn sm">Add tester</button></form>`:""}</div>
    <div class="box" style="margin-top:16px"><h3 style="margin-top:0">Reports and safety flags</h3>
      <p class="small muted">Urgent (self-harm, abuse, sexual content with a minor): within 24 hours. Others: within 5 working days. Opening a chat is recorded with your reason.</p>
      ${a.reports.length?a.reports.map(r=>`<div style="border-top:1px solid #e2d9e9;padding:10px 0">
        <div>${r.kind==="urgent"?`<span class="tag bad">URGENT</span>`:r.kind==="safety"?`<span class="tag bad">Safety flag</span>`:`<span class="tag group">Report: ${esc(r.reason)}</span>`} <span class="small muted">${fmtDay(new Date(r.created_at))} · ${esc(r.reporter)}</span> ${r.status==="resolved"?`<span class="tag ok">${esc(OUT[r.outcome]||r.outcome)}</span>`:""}</div>
        ${r.details?`<div class="small">Learner's note: ${esc(r.details)}</div>`:""}
        <div class="small" style="background:#f9f4fb;padding:8px;border-radius:8px;margin:6px 0;white-space:pre-wrap">${esc((r.answer_copy||"").slice(0,600))}</div>
        ${reportContext(r.context)}
        <div style="display:flex;gap:8px;flex-wrap:wrap;align-items:center">${r.conversation_id?`<button class="btn ghost sm" onclick="adminTutorRead('${r.conversation_id}')">Open the chat</button>`:""}
        ${r.status==="open"?`<select id="to-${r.id}">${Object.entries(OUT).map(([k,v])=>`<option value="${k}">${v}</option>`).join("")}</select><input id="tn-${r.id}" placeholder="Note (optional)" maxlength="1000"><button class="btn sm" onclick="adminTutorResolve('${r.id}')">Close report</button>`:""}</div></div>`).join("")
      :`<p class="small muted">No reports.</p>`}</div>
    ${T.read?`<div class="box" style="margin-top:16px"><h3 style="margin-top:0">Chat, lesson ${T.read.lesson} ${T.read.flagged?`<span class="tag bad">${esc(T.read.flagged)}</span>`:""} <button class="btn ghost sm" onclick="T.read=null;render()">Close</button></h3>
      <div style="display:flex;flex-direction:column;gap:8px">${T.read.messages.map(m=>`<div class="small" style="padding:8px;border-radius:8px;background:${m.role==="user"?"#eee7fc":"#fff"};border:1px solid #e2d9e9;white-space:pre-wrap"><b>${m.role==="user"?"Learner":"Echo"+(m.fixed?" (fixed text)":"")}</b>${m.hidden?" · hidden after report":""}${m.redacted?" · details removed":""} · ${fmtDay(new Date(m.at))} ${fmtTime(new Date(m.at))}<br>${esc(m.body)}</div>${tutorDraw((m.check||{}).board)}`).join("")}</div></div>`:""}
  </div>`;
}

/* ---------- AI cost report (Payments & Finance): measured cost per lesson / learner / course ---------- */
async function costLoad(){
  const g=id=>{const e=$(id); return e&&e.value?e.value:null};
  const r=await sb.rpc("staff_tutor_cost_report",{p_from:g("#cr-from"), p_to:g("#cr-to"), p_cohort:g("#cr-cohort"), p_staff:!!($("#cr-staff")&&$("#cr-staff").checked)});
  T.cost = r.error ? {error:r.error.message} : r.data; render();
}
async function costCohort(e){
  e.preventDefault(); const r=await sb.rpc("boss_tutor_cohort",{p_email:$("#cc-email").value, p_cohort:$("#cc-name").value});
  if(r.error) return toast(r.error.message); toast("Saved"); costLoad();
}
async function costInvoice(e){
  e.preventDefault(); const r=await sb.rpc("boss_tutor_invoice",{p_month:$("#ci-month").value+"-01", p_amount:$("#ci-amount").value});
  if(r.error) return toast(r.error.message); toast("Invoice saved"); costLoad();
}
function costReportBox(){
  if(!T.cost){ costLoad(); return `<div class="box" style="margin-top:16px"><h3 style="margin-top:0">Cost report</h3><p class="small muted">Loading…</p></div>` }
  const c=T.cost, $$=v=>v==null?"–":"$"+Number(v).toFixed(2), $4=v=>v==null?"–":"$"+Number(v).toFixed(3);
  if(c.error) return `<div class="box" style="margin-top:16px"><h3 style="margin-top:0">Cost report</h3><div class="notice">${esc(c.error)}</div></div>`;
  const VER={free:"Free lesson",team:"Team class",anytime:"Any-time"};
  const est={team:"our $1 · adviser $10",anytime:"our $7 (max $18) · adviser $25",free:"about $0.20"};
  return `<div class="box" style="margin-top:16px"><h3 style="margin-top:0">Cost report <span class="small muted">(measured AI cost; staff use left out unless ticked)</span></h3>
    <div style="display:flex;gap:8px;flex-wrap:wrap;align-items:end">
      <div class="field" style="margin:0"><label for="cr-from">From</label><input id="cr-from" type="date" value="${c.from}"></div>
      <div class="field" style="margin:0"><label for="cr-to">To</label><input id="cr-to" type="date" value="${c.to}"></div>
      <div class="field" style="margin:0"><label for="cr-cohort">Group</label><select id="cr-cohort"><option value="">All learners</option>${(c.cohorts||[]).map(x=>`<option ${x===c.cohort?"selected":""}>${esc(x)}</option>`).join("")}</select></div>
      <label class="small"><input id="cr-staff" type="checkbox" ${c.staff_included?"checked":""}> include staff</label>
      <button class="btn sm" onclick="costLoad()">Show</button></div>
    <p class="small">Total: <b>${$$(c.total)}</b> · this month ${$$(c.month_spent)} of ${$$(c.budget)} budget · free first lesson ${$4(c.free_per_new_learner)} per new learner · saved by caching ${$$(c.cache_saved)}
      ${Number(c.unknown_price)>0?` · <span class="tag bad">${$$(c.unknown_price)} at an unknown model price</span>`:""}</p>
    ${c.rows.length?`<div style="overflow-x:auto"><table class="small" style="width:100%"><thead><tr><th>Course</th><th>Version</th><th>Learners</th><th>Lessons</th><th>Cost</th><th>Per lesson (avg / 90%)</th><th>Per learner (typical / 90% / max)</th><th>Whole course, projected (avg / 90%)</th><th>Estimate</th><th>Ask share</th><th>At cap</th></tr></thead><tbody>
      ${c.rows.map(r=>`<tr><td>${esc(r.name||r.tutor)}</td><td>${VER[r.version]||esc(r.version)}</td><td>${r.learners}</td><td>${r.lessons_started}</td><td>${$$(r.cost)}</td>
        <td>${$4(r.per_lesson_avg)} / ${$4(r.per_lesson_p90)}</td><td>${$4(r.per_learner_median)} / ${$4(r.per_learner_p90)} / ${$4(r.per_learner_max)}</td>
        <td>${r.version==="free"?"–":`${$$(r.projected_course)} / ${$$(r.projected_course_p90)}`}</td><td class="muted">${est[r.version]||""}</td>
        <td>${Number(r.cost)>0&&r.ask_cost?Math.round(r.ask_cost/r.cost*100)+"%":"0%"}</td><td>${r.at_cap}</td></tr>`).join("")}</tbody></table></div>
      <p class="small muted">Projected course = average cost per lesson × number of lessons. Team classes are costed one-to-one until the shared group room exists.</p>`
    :`<p class="small muted">No AI use in this period.</p>`}
    <h4>Check against the Anthropic bill</h4>
    ${(c.invoices||[]).length?`<table class="small"><thead><tr><th>Month</th><th>Invoice</th><th>Logged here</th><th>Difference</th></tr></thead><tbody>${c.invoices.map(i=>{const d=Number(i.invoice)?(Number(i.logged)-Number(i.invoice))/Number(i.invoice)*100:0;
      return `<tr><td>${esc(String(i.month).slice(0,7))}</td><td>${$$(i.invoice)}</td><td>${$$(i.logged)}</td><td>${Math.abs(d)>10?`<span class="tag bad">${d.toFixed(0)}% – check</span>`:`${d.toFixed(0)}%`}</td></tr>`}).join("")}</tbody></table>`
      :`<p class="small muted">No invoice entered yet. Each month, type the total from the Anthropic invoice here; a difference over 10% needs checking.</p>`}
    ${A.boss?`<form onsubmit="costInvoice(event)" style="display:flex;gap:8px;flex-wrap:wrap;align-items:end;margin-top:6px">
      <div class="field" style="margin:0"><label for="ci-month">Month</label><input id="ci-month" type="month" required></div>
      <div class="field" style="margin:0"><label for="ci-amount">Invoice total ($)</label><input id="ci-amount" type="number" min="0" step="0.01" required style="width:120px"></div>
      <button class="btn sm">Save invoice</button></form>
    <h4>Pilot group</h4><p class="small muted">Put a tester in a named group (for example <i>pilot-1</i>) to see that group's costs on its own. Leave the group empty to remove.</p>
    <form onsubmit="costCohort(event)" style="display:flex;gap:8px;flex-wrap:wrap;align-items:end">
      <div class="field" style="margin:0"><label for="cc-email">Tester email</label><input id="cc-email" type="email" required></div>
      <div class="field" style="margin:0"><label for="cc-name">Group</label><input id="cc-name" placeholder="pilot-1" pattern="[a-z0-9-]{2,30}" style="width:120px"></div>
      <button class="btn sm">Save</button></form>`:""}
  </div>`;
}

/* ---------- boss: add or edit an AI teacher and its course (no code needed) ---------- */
const TUTOR_EXAMPLE = [{title:"First lesson title", summary:"One line shown to learners.", teach:"What the tutor should explain in this lesson, in plain words.", exercises:[{id:"1a", task:"What the learner is asked to do.", criteria:["First thing a good answer must do","Second thing"]}]}];
function tutorEditorBox(){
  const list=T.admin.tutors||[], e=T.edit;
  const form = e ? `<form onsubmit="tutorEditSave(event)" style="margin-top:12px;border-top:1px solid #e2d9e9;padding-top:12px">
      <h4 style="margin:0 0 8px">${e.isNew?"New AI teacher":"Edit "+esc(e.name)}</h4>
      <div class="grid2">
        <label class="field">Short name for the web address (letters, numbers, dashes)<input name="slug" required pattern="[a-z][a-z0-9-]{1,30}" value="${esc(e.slug||"")}" ${e.isNew?"":"readonly"}></label>
        <label class="field">Tutor name (shown to learners)<input name="name" required maxlength="30" value="${esc(e.name||"")}"></label>
        <label class="field">Subject<input name="subject" required maxlength="80" value="${esc(e.subject||"")}"></label>
        <label class="field">Colour<input name="color" type="color" value="${esc(e.color||"#5b49c6")}"></label>
      </div>
      <label class="field">One-line description for learners<input name="tagline" maxlength="300" value="${esc(e.tagline||"")}"></label>
      <label class="field">What this tutor teaches (instructions for the AI; the safety rules are added automatically)<textarea name="job" required minlength="20" maxlength="2000" rows="3">${esc(e.job||"")}</textarea></label>
      <h4 style="margin:10px 0 4px">Course</h4>
      <div class="grid2">
        <label class="field">Who it is for<input name="audience" maxlength="300" value="${esc(e.audience||"")}"></label>
        <label class="field">Level<input name="level" maxlength="40" value="${esc(e.level||"Beginner")}"></label>
        <label class="field">Minimum age<input name="min_age" type="number" min="13" max="99" value="${e.min_age??13}"></label>
        <label class="field">Free lessons<input name="free_lessons" type="number" min="0" max="20" value="${e.free_lessons??1}"></label>
        <label class="field">Messages included per learner<input name="course_cap" type="number" min="0" max="10000" value="${e.course_cap??600}"></label>
        <label class="field">Team classes per week<input name="team_per_week" type="number" min="1" max="7" value="${e.team_per_week??3}"></label>
        <label class="field">Team class: launch price ($)<input name="price_team_launch" inputmode="decimal" value="${e.price_team_launch??""}"></label>
        <label class="field">Team class: regular price ($)<input name="price_team" inputmode="decimal" value="${e.price_team??""}"></label>
        <label class="field">Any-time: launch price ($)<input name="price_anytime_launch" inputmode="decimal" value="${e.price_anytime_launch??""}"></label>
        <label class="field">Any-time: regular price ($)<input name="price_anytime" inputmode="decimal" value="${e.price_anytime??""}"></label>
      </div>
      <label class="field">Notice shown on the course page (for example "General knowledge, not legal advice")<textarea name="notice" maxlength="1000" rows="2">${esc(e.notice||"")}</textarea></label>
      <div style="display:flex;gap:14px;flex-wrap:wrap" class="small">
        <label><input type="checkbox" name="team_enabled" ${e.team_enabled!==false?"checked":""}> Offer the team class</label>
        <label><input type="checkbox" name="anytime_enabled" ${e.anytime_enabled!==false?"checked":""}> Offer the any-time course</label>
        <label><input type="checkbox" name="launch_pricing" ${e.launch_pricing!==false?"checked":""}> Show launch prices</label></div>
      <label class="field">Lessons (1 to 20). Each lesson: title, summary, teach, and exercises with id, task and criteria. Edit the text inside the quotes.<textarea name="lessons" required rows="14" style="font-family:Consolas,monospace;font-size:12px">${esc(JSON.stringify(e.lessons&&e.lessons.length?e.lessons:TUTOR_EXAMPLE,null,2))}</textarea></label>
      <label class="small" style="display:flex;gap:8px;align-items:center;margin:6px 0"><input type="checkbox" name="enabled" ${e.enabled?"checked":""}> Show this tutor to learners (when unticked, only staff see it, for testing)</label>
      <label class="field" style="max-width:160px">Order in the list<input name="sort" type="number" value="${e.sort??100}"></label>
      <div style="display:flex;gap:8px"><button class="btn sm">Save tutor</button><button type="button" class="btn ghost sm" onclick="T.edit=null;render()">Cancel</button></div>
    </form>` : "";
  return `<div class="box" style="margin-top:16px"><h3 style="margin-top:0">AI teachers (${list.length})</h3>
    <p class="small muted">Each AI teacher teaches one subject and is always labelled "AI teacher, not a person". The same safety rules, age rules, limits and budget apply to all of them.</p>
    ${list.map(t=>`<div style="display:flex;gap:10px;align-items:center;padding:6px 0;border-top:1px solid #f0eaf5">${ECHO_SVG(28,t.color,t.name)}<b>${esc(t.name)}</b><span class="small muted">${esc(t.subject)} · ${t.lessons.length} lessons · ${t.price_team_launch!=null?"team $"+t.price_team_launch:"team price not set"} · ${t.price_anytime_launch!=null?"any-time $"+t.price_anytime_launch:"any-time price not set"}</span><span class="tag ${t.enabled?"ok":"group"}">${t.enabled?"Shown":"Hidden (staff only)"}</span>
      <span style="margin-left:auto;display:flex;gap:6px"><a class="btn ghost sm" href="#/tutor/${t.slug}">Try</a>${A.boss?`<button class="btn ghost sm" onclick="tutorEditOpen('${t.slug}')">Edit</button>`:""}</span></div>`).join("")}
    ${A.boss && !e?`<button class="btn sm" style="margin-top:10px" onclick="T.edit={isNew:true,enabled:false};render()">Add an AI teacher</button>`:""}
    ${list.map(t=>`<div style="margin-top:14px;border-top:1px solid #e2d9e9;padding-top:10px"><h4 style="margin:0 0 6px">Unlocked: ${esc(t.subject)} (${(t.enrolments||[]).length})</h4>
      <p class="small muted">Payments are off, so nobody can buy. Unlock the full course for a tester or staff member here.</p>
      ${(t.enrolments||[]).map(x=>`<span class="chip" style="margin:0 6px 6px 0">${esc(x.email)} · ${x.version==="anytime"?"Any-time":"Team"}${A.boss?` <button aria-label="Remove" style="border:0;background:none;cursor:pointer" onclick="tutorEnrol(null,'${t.slug}','${esc(x.email)}','')">×</button>`:""}</span>`).join("")}
      ${A.boss?`<form onsubmit="tutorEnrol(event,'${t.slug}')" style="display:flex;gap:8px;flex-wrap:wrap;margin-top:6px"><label class="sr" for="en-${t.slug}">Email</label><input id="en-${t.slug}" type="email" required placeholder="person@example.com" style="flex:1;min-width:200px;max-width:320px"><select id="ev-${t.slug}"><option value="anytime">Any-time</option><option value="team">Team class</option></select><button class="btn sm">Unlock</button></form>`:""}</div>`).join("")}
    ${form}</div>`;
}
async function tutorEnrol(e, slug, email, ver){
  e && e.preventDefault();
  const r=await sb.rpc("boss_tutor_enrol",{p_email: email ?? $("#en-"+slug).value, p_tutor:slug, p_version: ver ?? $("#ev-"+slug).value});
  if(r.error) return toast(r.error.message); toast(ver===""?"Removed":"Course unlocked"); T.st=null; adminTutorLoad();
}
function tutorEditOpen(slug){ const t=(T.admin.tutors||[]).find(x=>x.slug===slug); T.edit={...t,isNew:false}; render() }
async function tutorEditSave(ev){
  ev.preventDefault(); const f=ev.target; let lessons;
  try{ lessons=JSON.parse(f.lessons.value) }catch(e){ return toast("The lessons text has a typing mistake (a missing quote, comma or bracket). Please check it.") }
  const p={slug:f.slug.value.trim().toLowerCase(), name:f.name.value.trim(), subject:f.subject.value.trim(), tagline:f.tagline.value.trim(), job:f.job.value.trim(), color:f.color.value, enabled:f.enabled.checked, sort:+f.sort.value||100, lessons,
    audience:f.audience.value.trim(), level:f.level.value.trim(), min_age:+f.min_age.value||13, free_lessons:+f.free_lessons.value, course_cap:+f.course_cap.value,
    team_per_week:+f.team_per_week.value||3, price_team_launch:f.price_team_launch.value.trim(), price_team:f.price_team.value.trim(),
    price_anytime_launch:f.price_anytime_launch.value.trim(), price_anytime:f.price_anytime.value.trim(), notice:f.notice.value.trim(),
    team_enabled:f.team_enabled.checked, anytime_enabled:f.anytime_enabled.checked, launch_pricing:f.launch_pricing.checked};
  const r=await sb.rpc("boss_tutor_save",{p}); if(r.error) return toast(r.error.message);
  T.edit=null; T.st=null; toast("Tutor saved"); adminTutorLoad();
}

/* ---------- Seastack AI School page (HIDDEN: no links, noindex; owner approved copy 13 Dec) ---------- */
function aiSchoolNoindex(on){ let m=document.querySelector('meta[name="robots"][data-ai-school]'); if(on&&!m){ m=document.createElement("meta"); m.name="robots"; m.content="noindex, nofollow"; m.dataset.aiSchool="1"; document.head.appendChild(m) } if(!on&&m) m.remove() }
window.addEventListener("hashchange",()=>aiSchoolNoindex(routeName()==="ai-school"));
function aiSchoolPage(){
  aiSchoolNoindex(true);
  return `<div class="wrap page" style="max-width:760px">
    <div style="display:flex;gap:16px;align-items:center;margin-bottom:6px">${ECHO_SVG(64)}<div><h1 style="margin:0">Seastack AI School</h1><p style="margin:4px 0 0;font-size:1.1rem">Learn AI. Build your skills. Create your future.</p></div></div>
    <p>Seastack AI School is SeastackSchool's own school for learning artificial intelligence. It is owned and run by SeastackSchool.</p>
    <div class="box"><p style="margin:0"><b>Your teachers are AI.</b> Every lesson is led by an AI teacher, for example Echo, who teaches AI Foundations. Our AI teachers are not people. A human team at SeastackSchool writes and reviews the courses, checks quality and answers when you need a person.</p></div>
    <h2>How you learn</h2>
    <ul>
      <li>Lessons led by an AI teacher, with explanations, examples and exercises.</li>
      <li>A final project in each course, checked against clear criteria.</li>
      <li>A certificate of completion from Seastack AI School. It shows you finished the course. It is not a degree, diploma or accredited qualification.</li>
    </ul>
    <div class="box"><p style="margin:0"><b>First course: Learn to talk to AI</b> (AI Foundations, 7 weeks, 20 lessons). First lesson free.</p></div>
    <p><b>Who can join</b>: ages 13+. Ages 13–17 need a parent's OK. Under 13 cannot use the AI teachers.</p>
    <p><b>Safety and privacy</b>: Report a problem: <a href="#/help">Help</a>.</p>
    <p class="small muted">Seastack AI School is part of SeastackSchool, which also lists independent teachers and schools. <a href="#/classes">Find a teacher</a></p>
  </div>`;
}

// tutor.js loads after accounts.js has drawn the first page
if(["tutor","tutor-consent","certificate","ai-school"].includes(routeName()) || A.adminTab==="tutor") render();

/* read an answer out loud with the device's own voice (free, nothing sent anywhere) */
function tutorSpeak(btn,id){
  const ss=window.speechSynthesis; if(!ss) return;
  const was=T.speaking; ss.cancel(); T.speaking=null;
  document.querySelectorAll('[aria-label="Read this answer out loud"]').forEach(b=>b.textContent="🔊 Read out");
  if(was===id) return;
  const m=(T.msgs||[]).find(x=>String(x.id)===String(id)); if(!m) return;
  const u=new SpeechSynthesisUtterance(String(m.body||"").replace(/\s+/g," "));
  u.lang=document.documentElement.lang||"en"; u.rate=0.95;
  // prefer a voice that runs on the device itself, so the text stays on the device
  const lg=u.lang.slice(0,2), vs=ss.getVoices(), local=vs.find(v=>v.localService&&v.lang.startsWith(lg))||vs.find(v=>v.localService);
  if(local) u.voice=local;
  u.onend=u.onerror=()=>{ if(T.speaking===id){ T.speaking=null; btn.textContent="🔊 Read out" } };
  T.speaking=id; btn.textContent="■ Stop"; ss.speak(u);
}
window.addEventListener("hashchange",()=>{ if(window.speechSynthesis) speechSynthesis.cancel(); if(window.T) T.speaking=null });

/* voice typing: the browser turns speech into text in the box; the learner checks it and presses Send */
function tutorListen(){
  const R=window.SpeechRecognition||window.webkitSpeechRecognition, box=document.getElementById("echo-text"), b=document.getElementById("echo-mic");
  if(!R||!box) return;
  if(T.rec){ T.rec.stop(); return }
  if(!localStorage.getItem("echoMicOk")){
    if(!confirm("Voice typing uses your browser's speech service (for example Google in Chrome) to turn your voice into text. SeastackSchool does not record your voice: only the text you choose to send is saved. The microphone listens only after you press the button.\n\nTurn on voice typing?")) return;
    localStorage.setItem("echoMicOk","1");
  }
  const r=new R(); r.lang=navigator.language||"en-GB"; r.interimResults=true; r.continuous=false;
  const start=box.value?box.value.replace(/\s*$/," "):"";
  r.onresult=e=>{ let t=""; for(const x of e.results) t+=x[0].transcript; box.value=(start+t).slice(0,box.maxLength>0?box.maxLength:2000) };
  r.onerror=e=>{ if(e.error==="not-allowed") toast("Allow the microphone for this site to use voice typing.") };
  r.onend=()=>{ T.rec=null; if(b){ b.textContent="🎤"; b.style.background="" } box.focus() };
  T.rec=r; b.textContent="■"; b.style.background="#fde2e2"; r.start();
}
