/* ---------- Echo, the AI tutor (closed launch: staff and listed testers only) ----------
   Loaded after accounts.js. Routes: #/tutor, #/tutor-consent/<token>. Admin tab "AI tutor" (adminTutor).
   Every rule is enforced in the database and the ai-tutor edge function; this file only draws. */
var T = { st:null, loading:false, conv:null, lesson:1, msgs:[], sending:false, err:"", note:"", report:null, consent:null, admin:null, read:null };

const ECHO_SVG = (size=48)=>`<svg viewBox="0 0 200 200" width="${size}" height="${size}" role="img" aria-label="Echo, the AI tutor" style="flex:none"><path d="M30 40a28 28 0 0 1 28-28h84a28 28 0 0 1 28 28v76a28 28 0 0 1-28 28H92l-38 34v-34H58a28 28 0 0 1-28-28z" fill="#5b49c6"/><circle cx="76" cy="76" r="12" fill="#fffdf8"/><circle cx="124" cy="76" r="12" fill="#fffdf8"/><path d="M76 108q24 18 48 0" stroke="#ffc46b" stroke-width="8" fill="none" stroke-linecap="round"/><circle cx="164" cy="26" r="12" fill="#ffc46b" stroke="#fffdf8" stroke-width="4"/></svg>`;
const AI_LABEL = `<span class="tag" style="background:#eee7fc;color:#5b49c6;font-weight:700">AI tutor, not a person</span>`;

async function tutorLoad(force){
  if(T.loading || (T.st && !force)) return;
  T.loading=true;
  const r = await sb.rpc("tutor_state");
  T.loading=false;
  T.st = r.data || {signed_in:false, lessons:[]};
  if(routeName()==="tutor") render();
}
async function tutorOpenConv(id){
  const c=(T.st.conversations||[]).find(x=>x.id===id); if(!c) return;
  const m = await sb.from("tutor_messages").select("id,role,body,hidden,fixed,redacted,check_result,created_at").eq("conversation_id",id).order("created_at");
  T.conv=id; T.lesson=c.lesson; T.msgs=m.data||[]; T.err=""; T.note=""; render(); tutorScroll();
}
function tutorNew(n){ T.conv=null; T.lesson=n; T.msgs=[]; T.err=""; T.note=""; render() }
function tutorScroll(){ setTimeout(()=>{ const b=$("#echo-log"); if(b) b.scrollTop=b.scrollHeight },30) }
async function tutorSend(e){
  e && e.preventDefault();
  const box=$("#echo-text"); const text=(box && box.value || "").trim();
  if(!text || T.sending) return;
  T.sending=true; T.err=""; T.note="";
  T.msgs.push({id:"tmp", role:"user", body:text}); box.value=""; render(); tutorScroll();
  const r = await sb.functions.invoke("ai-tutor",{body:{action:"chat", conversation:T.conv, lesson:T.lesson, text}});
  T.sending=false;
  const d=r.data||{};
  T.msgs=T.msgs.filter(m=>m.id!=="tmp");
  if(!d.ok){ T.err=d.blocked||d.error||"Echo couldn't answer just now. Please try again."; if(!d.blocked) $("#echo-text") && ($("#echo-text").value=text); render(); return }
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
  toast("Email sent. Echo unlocks when your parent or guardian agrees."); await tutorLoad(true);
}
async function tutorDelete(){
  if(!T.conv || !confirm("Delete this chat? This cannot be undone.")) return;
  const r=await sb.rpc("tutor_delete_conversation",{p_id:T.conv}); if(r.error) return toast(r.error.message);
  T.conv=null; T.msgs=[]; toast("Chat deleted"); await tutorLoad(true);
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
function bubble(m, first){
  if(m.role==="user") return `<div style="align-self:flex-end;max-width:85%;background:#eee7fc;color:#2d2a4c;padding:10px 14px;border-radius:16px 16px 4px 16px;white-space:pre-wrap">${esc(m.body)}</div>`;
  if(m.hidden) return `<div class="small muted" style="align-self:flex-start">This answer was reported and is hidden while a person reviews it.</div>`;
  return `<div style="align-self:flex-start;max-width:88%;display:flex;gap:8px;align-items:flex-start">${ECHO_SVG(30)}
    <div><div class="small" style="color:#5b49c6;font-weight:700;margin-bottom:2px">Echo · AI tutor</div>
    <div style="background:#fff;border:1px solid #e2d9e9;padding:10px 14px;border-radius:4px 16px 16px 16px;white-space:pre-wrap">${esc(m.body)}</div>
    ${checkBox(m.check_result)}
    ${first?`<div class="small muted" style="margin-top:4px">Echo is an AI, not a person. It can make mistakes: check anything important.</div>`:""}
    ${m.id && m.id!=="tmp" && !m.fixed?`<button class="small" style="background:none;border:0;color:#8a7f99;text-decoration:underline;cursor:pointer;padding:4px 0" onclick="tutorReportOpen('${m.id}')">Report this answer</button>`:""}</div></div>`;
}
function tutorIntro(){
  return `<div style="display:flex;gap:16px;align-items:center;margin-bottom:10px">${ECHO_SVG(64)}<div><h2 style="margin:0">Meet Echo, your AI tutor</h2>${AI_LABEL}</div></div>
  <p>Echo is an AI, not a person. Seastack made it to teach one thing: how to talk to AI well. You'll learn to ask clear questions, check the answers, and use AI safely and honestly.</p>`;
}
const TUTOR_RULES = `<ul class="small" style="margin:8px 0 0;padding-left:18px">
  <li><b>Who it's for:</b> people aged 13 and over. Under 18, a parent or guardian has to agree first. We'll email them.</li>
  <li>Echo can make mistakes. Check anything important.</li>
  <li>It won't help with homework you'll hand in as your own, or with medical, legal or money advice.</li>
  <li>Don't share personal details like your address, school or phone number. If you do, we'll remove them.</li>
  <li>Your chats are saved for 12 months so we can keep Echo safe. Under 18, your parent can see which lessons you covered. SeastackSchool staff read a chat only if something is reported or flagged, or to check quality. Chats are not used to train AI models.</li>
  <li>See something wrong or upsetting? Press <b>Report this answer</b>.</li>
  <li><b>If you're in danger or thinking about hurting yourself</b>, contact your local emergency number now, or find a free helpline at findahelpline.com.</li></ul>`;

function tutorPage(){
  if(T.st && !!A.user !== !!T.st.signed_in){ T.st=null; T.msgs=[]; T.conv=null }
  if(!T.st){ tutorLoad(); return `<div class="wrap page"><p class="muted">Loading…</p></div>` }
  const s=T.st, g=s.gate||{};
  const outline = `<ol class="small" style="padding-left:18px">${(s.lessons||[]).map(l=>`<li><b>${esc(l.title)}</b>: ${esc(l.summary)}</li>`).join("")}</ol>`;
  if(!s.signed_in) return `<div class="wrap page" style="max-width:760px">${tutorIntro()}<h3>The course</h3>${outline}<div class="notice">Echo is being tried by a small group first. <a href="#/account">Sign in</a> if you're one of them.</div></div>`;
  if(!g.open) return `<div class="wrap page" style="max-width:760px">${tutorIntro()}<h3>The course</h3>${outline}<div class="notice">Echo is being tried by a small group first. It will open to everyone soon.</div></div>`;
  const why=s.blocked;
  // gates the learner can act on
  if(!g.accepted) return `<div class="wrap page" style="max-width:760px">${tutorIntro()}<div class="box"><h3 style="margin-top:0">Good to know before you start</h3>${TUTOR_RULES}
    ${g.under13?`<div class="notice" style="margin-top:12px">Echo is for people aged 13 and over.</div>`:`<button class="btn" style="margin-top:14px" onclick="tutorAccept()">I understand: start with Echo</button>`}</div></div>`;
  if(g.minor && !g.consented && !g.under13) return `<div class="wrap page" style="max-width:760px">${tutorIntro()}<div class="box"><h3 style="margin-top:0">Ask a parent or guardian</h3>
    <p>Because you're under 18, a parent or guardian needs to agree before you use Echo. We'll email them what Echo is and what is saved. Echo unlocks when they press "I agree".</p>
    ${g.consent_requested_at?`<div class="notice" style="margin-bottom:10px">We emailed ${esc(g.parent_email)}. Waiting for them to agree.</div>`:""}
    <form onsubmit="tutorParent(event)" style="display:flex;gap:8px;flex-wrap:wrap"><label class="sr" for="echo-parent">Parent or guardian email</label><input id="echo-parent" type="email" required placeholder="Parent or guardian email" style="flex:1;min-width:220px;padding:10px;border-radius:10px;border:1px solid #d9cfe2"><button class="btn">${g.consent_requested_at?"Send again":"Send email"}</button></form></div></div>`;
  const done=new Set((s.progress||[]).map(p=>p.lesson+":"+p.exercise));
  const lessonDone=l=>(l.exercises||[]).every(e=>done.has(l.n+":"+e.id));
  const cur=(s.lessons||[]).find(l=>l.n===T.lesson)||s.lessons[0];
  const firstAi=T.msgs.findIndex(m=>m.role==="assistant");
  return `<div class="wrap page">
    <div style="display:flex;gap:12px;align-items:center;flex-wrap:wrap;margin-bottom:12px">${ECHO_SVG(44)}<h2 style="margin:0">Echo</h2>${AI_LABEL}
      <span class="small muted" style="margin-left:auto">${g.used_day}/${g.daily_cap} messages today · ${g.used_month}/${g.monthly_cap} this month${g.tester||g.staff?" · test access":""}</span></div>
    <div style="display:grid;grid-template-columns:minmax(200px,260px) 1fr;gap:16px" class="echo-grid">
      <aside><div class="box" style="padding:12px"><h3 style="margin:0 0 8px;font-size:1rem">Lessons</h3>
        ${(s.lessons||[]).map(l=>`<button onclick="tutorNew(${l.n})" style="display:block;width:100%;text-align:left;padding:8px;border-radius:8px;border:0;cursor:pointer;margin-bottom:2px;background:${l.n===T.lesson?"#eee7fc":"transparent"};color:inherit">${lessonDone(l)?"✓":l.n+"."} ${esc(l.title)}<div class="small muted">${(l.exercises||[]).filter(e=>done.has(l.n+":"+e.id)).length}/${(l.exercises||[]).length} exercises</div></button>`).join("")}
        ${(s.lessons||[]).every(lessonDone)?`<div class="ok small" style="margin-top:8px;padding:8px">Course completed. Well done!</div>`:""}
        ${(s.conversations||[]).length?`<h3 style="margin:14px 0 6px;font-size:1rem">Earlier chats</h3>${s.conversations.slice(0,10).map(c=>`<button onclick="tutorOpenConv('${c.id}')" class="small" style="display:block;width:100%;text-align:left;padding:6px 8px;border:0;border-radius:8px;cursor:pointer;background:${c.id===T.conv?"#eee7fc":"transparent"};color:inherit">Lesson ${c.lesson} · ${fmtDay(new Date(c.last_at))}</button>`).join("")}`:""}
      </div></aside>
      <section class="box" style="display:flex;flex-direction:column;min-height:480px;padding:0;overflow:hidden">
        <div style="padding:10px 14px;border-bottom:1px solid #e2d9e9;display:flex;gap:8px;align-items:center;flex-wrap:wrap"><b>Lesson ${cur.n}: ${esc(cur.title)}</b>
          <span class="small muted" style="margin-left:auto">Echo is an AI, not a person</span>
          ${T.conv?`<button class="btn ghost sm" onclick="tutorNew(${cur.n})">New chat</button><button class="btn ghost sm" onclick="tutorDelete()">Delete chat</button>`:""}</div>
        <div id="echo-log" style="flex:1;overflow-y:auto;padding:14px;display:flex;flex-direction:column;gap:12px;max-height:60vh">
          ${T.msgs.length?"":`<div class="muted small">${esc(cur.summary)}<br><br>Say hello to start, or try: <i>"What will I learn in this lesson?"</i></div>`}
          ${T.msgs.map((m,i)=>bubble(m,i===firstAi)).join("")}
          ${T.sending?`<div class="small muted" style="display:flex;gap:6px;align-items:center">${ECHO_SVG(22)} Echo is writing…</div>`:""}
        </div>
        ${T.note?`<div class="notice small" style="margin:0 14px 8px">${esc(T.note)}</div>`:""}
        ${T.err||why?`<div class="notice small" style="margin:0 14px 8px">${esc(T.err||why)}</div>`:""}
        <form onsubmit="tutorSend(event)" style="display:flex;gap:8px;padding:12px;border-top:1px solid #e2d9e9">
          <label class="sr" for="echo-text">Message to Echo</label>
          <textarea id="echo-text" rows="2" maxlength="${g.max_input_chars||2000}" placeholder="Write to Echo…" style="flex:1;resize:vertical;padding:10px;border-radius:10px;border:1px solid #d9cfe2;font:inherit" onkeydown="if(event.key==='Enter'&&!event.shiftKey){tutorSend(event)}" ${why||T.sending?"disabled":""}></textarea>
          <button class="btn" ${why||T.sending?"disabled":""}>Send</button></form>
      </section>
    </div>
    <details style="margin-top:14px"><summary class="small">About Echo and your chats</summary>${TUTOR_RULES}</details>
    ${T.report?`<dialog open style="position:fixed;inset:0;margin:auto;max-width:420px;z-index:50;padding:20px;border-radius:14px"><h3 style="margin-top:0">Report this answer</h3>
      <form onsubmit="tutorReportSend(event)"><div class="field"><label for="rr">What is wrong?</label><select id="rr" name="reason" required><option value="harmful">Harmful or unsafe</option><option value="wrong">Wrong or misleading</option><option value="age">Inappropriate for my age</option><option value="uncomfortable">Made me uncomfortable</option><option value="other">Other</option></select></div>
      <div class="field"><label for="rd">Anything to add? (optional)</label><textarea id="rd" name="details" maxlength="1000" rows="3"></textarea></div>
      <div style="display:flex;gap:8px"><button class="btn">Send report</button><button type="button" class="btn ghost" onclick="T.report=null;render()">Cancel</button></div></form></dialog>`:""}
  </div>
  <style>@media(max-width:760px){.echo-grid{grid-template-columns:1fr!important}.echo-grid aside{order:2}}</style>`;
}

/* ---------- parent consent page ---------- */
async function consentLoad(tok){
  const r=await sb.rpc("tutor_consent_info",{p_token:tok});
  T.consent={tok, info:r.data||{found:false}}; render();
}
async function consentSet(agree){
  const r=await sb.rpc("tutor_consent_set",{p_token:T.consent.tok, p_agree:agree});
  if(r.error) return toast(r.error.message);
  toast(agree?"Thank you. Echo is now unlocked.":"Done. Echo is locked again."); consentLoad(T.consent.tok);
}
function consentPage(tok){
  if(!/^[0-9a-f-]{36}$/i.test(tok||"")) return `<div class="wrap page"><div class="notice">This link is not complete. Please open it again from the email.</div></div>`;
  if(!T.consent || T.consent.tok!==tok){ consentLoad(tok); return `<div class="wrap page"><p class="muted">Loading…</p></div>` }
  const i=T.consent.info;
  if(!i || !i.found) return `<div class="wrap page"><div class="notice">This link is not valid any more. If you asked for a new email, use the newest one.</div></div>`;
  return `<div class="wrap page" style="max-width:720px">
    <div style="display:flex;gap:16px;align-items:center;margin-bottom:10px">${ECHO_SVG(64)}<div><h2 style="margin:0">${esc(i.name)} would like to use Echo</h2>${AI_LABEL}</div></div>
    <p><b>Echo is an AI, not a person.</b> Seastack made it to teach one thing: how to talk to AI well. It refuses other topics, never asks for personal details, and removes any that are typed.</p>
    <div class="box"><h3 style="margin-top:0">What is saved and who sees it</h3>${TUTOR_RULES}</div>
    <div class="box" style="margin-top:14px"><h3 style="margin-top:0">${esc(i.name)}'s progress</h3>
      <p class="small">Messages this month: <b>${i.messages_month}</b></p>
      <p class="small">Lessons with at least one exercise passed: ${i.lessons_done.length?i.lessons_done.map(esc).join(", "):"none yet"}</p>
      <p class="small muted">You see topics only, not the chats. To ask SeastackSchool to review a chat, use the Help page.</p></div>
    <div style="display:flex;gap:10px;margin-top:16px;flex-wrap:wrap">
      ${i.consented?`<span class="tag ok">You agreed</span><button class="btn ghost" onclick="consentSet(false)">Withdraw my agreement (locks Echo)</button>`
        :`<button class="btn" onclick="consentSet(true)">I agree</button><span class="small muted" style="align-self:center">Echo stays locked until you agree.</span>`}
    </div></div>`;
}

/* ---------- staff: AI tutor tab ---------- */
async function adminTutorLoad(){
  const r=await sb.rpc("staff_tutor_overview");
  T.admin = r.error ? {error:r.error.message} : r.data; render();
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
  const OUT={no_problem:"No problem",answer_fixed:"Answer fixed",rules_changed:"Tutor rules changed",user_warned:"User warned",access_paused:"Pause user's Echo access",authorities:"Passed to the authorities"};
  return `<div class="wrap page">${adminHead()}
    <div style="display:flex;gap:12px;align-items:center;margin:8px 0">${ECHO_SVG(40)}<h3 style="margin:0">Echo, the AI tutor</h3>${AI_LABEL}
      <span class="tag ${s.enabled?"ok":"group"}">${s.enabled?"Open to everyone":"Testers and staff only"}</span>${s.paused?`<span class="tag bad">Paused</span>`:""}<a class="small" href="#/tutor" style="margin-left:auto">Open Echo</a></div>
    <div class="grid2">
      <div class="box"><h3 style="margin-top:0">This month</h3>
        <p>AI cost: <b>${money(a.spent_month)}</b> of ${money(s.monthly_budget_usd)} budget (${pct}%) · today ${money(a.spent_today)}</p>
        <div style="height:10px;border-radius:5px;background:#eee7fc"><div style="height:10px;border-radius:5px;width:${pct}%;background:${pct>=80?"#d9822b":"#5b49c6"}"></div></div>
        <p class="small muted">${a.messages_month} learner messages from ${a.learners_month} people. Echo pauses itself at 100%; admins get an alert at 80%. The spend limit in the Anthropic Console is the second lock.</p>
        ${a.top.length?`<table class="small" style="width:100%"><thead><tr><th>Top users</th><th>Messages</th><th>Cost</th></tr></thead><tbody>${a.top.map(t=>`<tr><td>${esc(t.name)}</td><td>${t.messages}</td><td>${money(t.cost)}</td></tr>`).join("")}</tbody></table>`:""}</div>
      <div class="box"><h3 style="margin-top:0">Settings ${A.boss?"":"(admin boss only)"}</h3>
        <p class="small">Model: <b>${esc(s.model)}</b> · ${s.daily_cap} messages a day, ${s.monthly_cap} a month per person · answers up to ${s.max_output_tokens} tokens</p>
        ${A.boss?`<div style="display:flex;gap:8px;flex-wrap:wrap;align-items:end">
          <div class="field" style="margin:0"><label for="ts-model">Model</label><select id="ts-model">${["claude-sonnet-5-5","claude-haiku-5-5","claude-opus-5-5"].map(m=>`<option ${m===s.model?"selected":""}>${m}</option>`).join("")}</select></div>
          <div class="field" style="margin:0"><label for="ts-budget">Monthly budget ($)</label><input id="ts-budget" type="number" min="0" value="${s.monthly_budget_usd}" style="width:110px"></div>
          <div class="field" style="margin:0"><label for="ts-day">Per day</label><input id="ts-day" type="number" min="0" value="${s.daily_cap}" style="width:80px"></div>
          <div class="field" style="margin:0"><label for="ts-month">Per month</label><input id="ts-month" type="number" min="0" value="${s.monthly_cap}" style="width:90px"></div>
          <button class="btn sm" onclick="adminTutorSet({model:$('#ts-model').value, monthly_budget_usd:$('#ts-budget').value, daily_cap:$('#ts-day').value, monthly_cap:$('#ts-month').value})">Save</button></div>
          <div style="display:flex;gap:8px;flex-wrap:wrap;margin-top:10px">
            <button class="btn ghost sm" onclick="adminTutorSet({paused:${!s.paused}})">${s.paused?"Restart Echo":"Pause Echo for everyone"}</button>
            <button class="btn ghost sm" onclick="if(confirm('${s.enabled?"Close Echo to the public again?":"Open Echo to every eligible learner? Check the safety review and the lawyer items first."}'))adminTutorSet({enabled:${!s.enabled}})">${s.enabled?"Close to the public":"Open to everyone"}</button></div>`:""}
      </div></div>
    <div class="box" style="margin-top:16px"><h3 style="margin-top:0">Testers (${a.testers.length})</h3>
      <p class="small muted">While Echo is closed, only staff and these email addresses can use it. They still need a student or parent account (13+, under-18s with parent agreement).</p>
      ${a.testers.map(t=>`<span class="chip" style="margin:0 6px 6px 0">${esc(t)}${A.boss?` <button aria-label="Remove ${esc(t)}" style="border:0;background:none;cursor:pointer" onclick="adminTutorTester(null,false,'${esc(t)}')">×</button>`:""}</span>`).join("")||`<p class="small muted">No testers yet.</p>`}
      ${A.boss?`<form onsubmit="adminTutorTester(event,true)" style="display:flex;gap:8px;margin-top:8px"><label class="sr" for="tt-email">Tester email</label><input id="tt-email" type="email" required placeholder="tester@example.com" style="flex:1;max-width:320px"><button class="btn sm">Add tester</button></form>`:""}</div>
    <div class="box" style="margin-top:16px"><h3 style="margin-top:0">Reports and safety flags</h3>
      <p class="small muted">Urgent (self-harm, abuse, sexual content with a minor): within 24 hours. Others: within 5 working days. Opening a chat is recorded with your reason.</p>
      ${a.reports.length?a.reports.map(r=>`<div style="border-top:1px solid #e2d9e9;padding:10px 0">
        <div>${r.kind==="urgent"?`<span class="tag bad">URGENT</span>`:r.kind==="safety"?`<span class="tag bad">Safety flag</span>`:`<span class="tag group">Report: ${esc(r.reason)}</span>`} <span class="small muted">${fmtDay(new Date(r.created_at))} · ${esc(r.reporter)}</span> ${r.status==="resolved"?`<span class="tag ok">${esc(OUT[r.outcome]||r.outcome)}</span>`:""}</div>
        ${r.details?`<div class="small">Learner's note: ${esc(r.details)}</div>`:""}
        <div class="small" style="background:#f9f4fb;padding:8px;border-radius:8px;margin:6px 0;white-space:pre-wrap">${esc((r.answer_copy||"").slice(0,600))}</div>
        <div style="display:flex;gap:8px;flex-wrap:wrap;align-items:center">${r.conversation_id?`<button class="btn ghost sm" onclick="adminTutorRead('${r.conversation_id}')">Open the chat</button>`:""}
        ${r.status==="open"?`<select id="to-${r.id}">${Object.entries(OUT).map(([k,v])=>`<option value="${k}">${v}</option>`).join("")}</select><input id="tn-${r.id}" placeholder="Note (optional)" maxlength="1000"><button class="btn sm" onclick="adminTutorResolve('${r.id}')">Close report</button>`:""}</div></div>`).join("")
      :`<p class="small muted">No reports.</p>`}</div>
    ${T.read?`<div class="box" style="margin-top:16px"><h3 style="margin-top:0">Chat, lesson ${T.read.lesson} ${T.read.flagged?`<span class="tag bad">${esc(T.read.flagged)}</span>`:""} <button class="btn ghost sm" onclick="T.read=null;render()">Close</button></h3>
      <div style="display:flex;flex-direction:column;gap:8px">${T.read.messages.map(m=>`<div class="small" style="padding:8px;border-radius:8px;background:${m.role==="user"?"#eee7fc":"#fff"};border:1px solid #e2d9e9;white-space:pre-wrap"><b>${m.role==="user"?"Learner":"Echo"+(m.fixed?" (fixed text)":"")}</b>${m.hidden?" · hidden after report":""}${m.redacted?" · details removed":""} · ${fmtDay(new Date(m.at))} ${fmtTime(new Date(m.at))}<br>${esc(m.body)}</div>`).join("")}</div></div>`:""}
  </div>`;
}

// tutor.js loads after accounts.js has drawn the first page
if(["tutor","tutor-consent"].includes(routeName()) || A.adminTab==="tutor") render();
