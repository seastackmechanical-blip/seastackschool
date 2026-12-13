/* ---------- Seastack AI School: school page, course page and classroom (one engine for every AI teacher) ----------
   Loaded after tutor.js. Routes: #/school-preview, #/course/<course>, #/classroom/<course>/<lesson>.
   HIDDEN until SC_LIVE is true: only staff see these pages, nothing links to them, and they are marked noindex.
   A teacher or course is data (ai_teachers, tutors, tutor_lessons.steps). Nothing here is written for one teacher.
   Every rule is enforced in the database and the ai-tutor function; this file only draws. */
const SC_LIVE = false;
const SC_ROUTES = ["school-preview","course","classroom"];
const SC_STEPS = ["Explain","Show","Try","Check","Improve"];
var SC = { st:null, loading:false, failed:false, key:"", step:0, ex:null, draft:{} };

/* ---------- the faculty: one family, each with its own shape ---------- */
const SC_SHAPES = {
  bubble:["M30 40a28 28 0 0 1 28-28h84a28 28 0 0 1 28 28v76a28 28 0 0 1-28 28H92l-38 34v-34H58a28 28 0 0 1-28-28z", `<circle cx="76" cy="76" r="12" fill="#fff"/><circle cx="124" cy="76" r="12" fill="#fff"/><path d="M76 108q24 18 48 0" stroke="#ffc76a" stroke-width="8" fill="none" stroke-linecap="round"/>`],
  hexagon:["M100 10l78 45v90l-78 45-78-45V55z", `<path d="M60 78h26M114 78h26" stroke="#fff" stroke-width="12" stroke-linecap="round"/><path d="M66 126h54M104 108l20 18-20 18" fill="none" stroke="#ffc76a" stroke-width="9" stroke-linecap="round" stroke-linejoin="round"/>`],
  circle:["M100 14a86 86 0 1 1 0 172 86 86 0 0 1 0-172z", `<path d="M62 84q12-14 24 0M114 84q12-14 24 0" fill="none" stroke="#fff" stroke-width="10" stroke-linecap="round"/><path d="M70 122q30 22 60 0" stroke="#ffc76a" stroke-width="8" fill="none" stroke-linecap="round"/>`],
  shield:["M100 12l74 26v56q0 62-74 94-74-32-74-94V38z", `<rect x="66" y="70" width="18" height="18" fill="#fff"/><rect x="116" y="70" width="18" height="18" fill="#fff"/><path d="M76 122h48" stroke="#ffc76a" stroke-width="9" stroke-linecap="round"/>`],
  diamond:["M100 8l88 92-88 92-88-92z", `<circle cx="76" cy="90" r="10" fill="#fff"/><circle cx="124" cy="90" r="10" fill="#fff"/><path d="M80 122l20 12 20-12" fill="none" stroke="#ffc76a" stroke-width="8" stroke-linecap="round" stroke-linejoin="round"/>`]
};
function scFace(t, size, color){
  const [body,face]=SC_SHAPES[t.shape]||SC_SHAPES.bubble, c=color||t.color;
  return `<svg viewBox="0 0 200 200" width="${size}" height="${size}" role="img" aria-label="${esc(t.name)}, an AI teacher" style="flex:none"><path d="${body}" fill="${/^#[0-9a-f]{6}$/i.test(c)?c:"#5b49c6"}"/>${face}<circle cx="164" cy="30" r="12" fill="#ffc76a" stroke="#fff" stroke-width="4"/></svg>`;
}
const SC_AI = `<span class="ai">AI teacher, not a person</span>`;
// the same colour, lightened for the Night Sky background
const scLight = c => { const n=parseInt(String(c||"#5b49c6").slice(1),16)||0x5b49c6, f=v=>Math.min(255,Math.round(v+(255-v)*.22)); return "#"+[n>>16,(n>>8)&255,n&255].map(v=>f(v).toString(16).padStart(2,"0")).join("") };

/* one drawing per kind of lesson: chosen by steps.art */
const SC_ART = {
  net:`<circle cx="80" cy="64" r="20" fill="#30266b"/><g stroke="#30266b" stroke-width="5"><path d="M80 44V20M98 74l34 20M62 74L28 94"/></g><circle cx="80" cy="16" r="11" fill="#ffc76a"/><circle cx="136" cy="97" r="11" fill="#b3a2f0"/><circle cx="24" cy="97" r="11" fill="#7050cb"/>`,
  ask:`<path d="M14 18h92v58H52l-22 20V76H14z" fill="#7050cb"/><path d="M30 38h60M30 55h38" stroke="#fff" stroke-width="6" stroke-linecap="round"/><path d="M86 62h60v40h-12v14l-16-14H86z" fill="#ffc76a"/><path d="M100 82h32" stroke="#30266b" stroke-width="6" stroke-linecap="round"/>`,
  chain:`<rect x="8" y="70" width="40" height="34" rx="8" fill="#b3a2f0"/><rect x="60" y="46" width="40" height="34" rx="8" fill="#7050cb"/><rect x="112" y="22" width="40" height="34" rx="8" fill="#30266b"/><path d="M40 62l14-8M92 38l14-8" stroke="#ffc76a" stroke-width="6" stroke-linecap="round"/>`,
  check:`<rect x="16" y="10" width="84" height="104" rx="10" fill="#e9e3fb"/><path d="M32 34h50M32 52h50M32 70h28" stroke="#7050cb" stroke-width="6" stroke-linecap="round"/><circle cx="104" cy="72" r="28" fill="#fff" stroke="#30266b" stroke-width="7"/><path d="M92 72l9 9 16-18" fill="none" stroke="#2b6340" stroke-width="7" stroke-linecap="round" stroke-linejoin="round"/><path d="M125 93l18 18" stroke="#30266b" stroke-width="9" stroke-linecap="round"/>`,
  shield:`<path d="M80 8l52 18v36c0 34-24 46-52 58-28-12-52-24-52-58V26z" fill="#7050cb"/><rect x="60" y="58" width="40" height="30" rx="6" fill="#fff"/><path d="M67 58v-9a13 13 0 0 1 26 0v9" fill="none" stroke="#ffc76a" stroke-width="7"/><circle cx="80" cy="73" r="5" fill="#30266b"/>`,
  page:`<rect x="26" y="8" width="84" height="108" rx="10" fill="#fff" stroke="#30266b" stroke-width="6"/><path d="M44 36h48M44 56h48M44 76h26" stroke="#b3a2f0" stroke-width="6" stroke-linecap="round"/><path d="M92 100l42-46 14 13-42 46-18 4z" fill="#ffc76a"/>`,
  table:`<rect x="12" y="16" width="136" height="92" rx="10" fill="#fff" stroke="#30266b" stroke-width="6"/><path d="M12 44h136M58 16v92M104 16v92M12 76h136" stroke="#b3a2f0" stroke-width="4"/><rect x="61" y="47" width="40" height="27" fill="#ffc76a"/>`,
  build:`<rect x="12" y="12" width="136" height="92" rx="10" fill="#30266b"/><path d="M58 40L40 58l18 18M102 40l18 18-18 18M88 34L72 82" fill="none" stroke="#ffc76a" stroke-width="7" stroke-linecap="round" stroke-linejoin="round"/>`,
  star:`<circle cx="80" cy="62" r="50" fill="#e9e3fb"/><path d="M80 22l12 26 28 3-21 19 6 28-25-14-25 14 6-28-21-19 28-3z" fill="#ffc76a" stroke="#30266b" stroke-width="5" stroke-linejoin="round"/>`
};
const scArt = k => `<svg viewBox="0 0 160 124" aria-hidden="true">${SC_ART[k]||SC_ART.ask}</svg>`;
// a request with its parts named: [["Write"],["5 tips","What"],...]
const scParts = a => { let i=-1; return `<div class="parts">${(a||[]).map(([t,l])=>l?(i++,`<span class="pt k${i%4}"><b>${esc(t)}</b><small>${esc(l)}</small></span>`):`<span>${esc(t)}</span>`).join("")}</div>` };

/* ---------- data ---------- */
async function scLoad(force){
  if(SC.loading || (SC.st && !force)) return;
  SC.loading=true;
  const r=await sb.rpc("school_state");
  SC.loading=false; SC.failed=!!r.error;
  SC.st = r.data || {state:{signed_in:false,lessons:[],tutors:[]},programs:[],teachers:[],courses:{},steps:{}};
  T.st = SC.st.state; T.reopened = true;
  if(SC_ROUTES.includes(routeName())) render();
}
const scGate = () => (SC.st.state||{}).gate||{};
const scAllowed = () => SC_LIVE || !!scGate().staff || !!window.SC_PREVIEW;
function scCourse(slug){
  const t=(SC.st.state.tutors||[]).find(x=>x.slug===slug); if(!t) return null;
  const c=SC.st.courses[slug]||{}, who=(SC.st.teachers||[]).find(x=>x.slug===c.teacher)||{};
  const lessons=(SC.st.state.lessons||[]).filter(l=>l.tutor===slug).sort((a,b)=>a.pos-b.pos);
  return {...t, page:c.page||{}, lessons, teacher:{slug:who.slug||slug, name:who.name||t.name, shape:who.shape||"bubble", color:who.color||t.color, intro:who.intro||t.tagline}};
}
const scDone = () => new Set((SC.st.state.progress||[]).map(p=>p.lesson+":"+p.exercise));
const scLessonDone = (l,d) => (l.exercises||[]).every(e=>d.has(l.n+":"+e.id));
const scLocked = (c,l) => !scGate().staff && !(c.access||{}).version && l.pos>(c.free_lessons??1);

/* ---------- shared frame ---------- */
function scHead(night){
  const u=A.user, L=[["Learn","#/classes"],["AI School","#/school-preview",1],["Teach","#/studio"],["Help","#/help"]];
  return `${SC_LIVE||!scAllowed()?"":`<div class="hidden-note">Hidden preview. Visitors cannot see this page.</div>`}<header class="top2 ${night?"night":""}"><div><a class="brand" href="#/"><img src="app/icon-192.png" width="38" height="38" alt="">SeastackSchool</a>
    <nav aria-label="Main">${L.map(([t,h,on])=>`<a href="${h}" ${on?'aria-current="page"':""}>${t}</a>`).join("")}</nav>
    <div class="row"><a class="b s ${u?"g":""}" href="#/account">${u?"My account":"Sign in"}</a></div></div></header>`;
}
const scFoot = () => `<footer class="foot2"><div class="in"><div class="g4"><p class="d">Teachers everywhere. Learning for anyone.</p>
  ${[["Learn",[["Find a teacher","#/classes"],["AI School","#/school-preview"]]],["Teach",[["Start teaching","#/studio"],["Register a school","#/schools"]]],["Help",[["Support","#/help"],["Terms","#/terms"],["Privacy","#/privacy"]]]].map(([t,l])=>`<div><b>${t}</b>${l.map(([x,h])=>`<a href="${h}">${x}</a>`).join("")}</div>`).join("")}</div>
  <div class="end"><img src="app/seal-512.png" width="72" height="72" alt="SeastackSchool seal. Teachers everywhere." style="border-radius:22%"><b class="d" style="font-size:22px;max-width:none">SeastackSchool</b></div></div></footer>`;
const scMsg = (h,t,b="") => `<div class="sc">${scHead()}<section class="band"><div class="in"><h2>${h}</h2><p class="big sub">${t}</p><div class="row">${b}</div></div></section></div>`;
function scGo(id){ const e=document.getElementById(id); if(e) e.scrollIntoView({behavior:matchMedia("(prefers-reduced-motion:reduce)").matches?"auto":"smooth"}) }

/* ---------- school page ---------- */
function scOrbit(t){
  return `<div class="orbit"><svg viewBox="0 0 500 500" aria-hidden="true"><circle cx="250" cy="250" r="120" fill="#4a38ad" fill-opacity=".45"/><g fill="none" stroke="#a594ea"><circle cx="250" cy="250" r="150" stroke-opacity=".35"/><circle cx="250" cy="250" r="200" stroke-opacity=".8"/></g><g class="ring"><circle cx="250" cy="250" r="236" fill="none" stroke="#a594ea" stroke-opacity=".4" stroke-dasharray="2 10"/><circle cx="486" cy="250" r="6" fill="#ffc76a"/></g></svg>
    <div class="mid">${scFace(t,160,scLight(t.color))}</div>${SC_STEPS.map((s,i)=>{const a=-Math.PI/2+i*2*Math.PI/5; return `<span class="pill ${i?"":"on"}" style="left:${(50+40*Math.cos(a)).toFixed(1)}%;top:${(50+40*Math.sin(a)).toFixed(1)}%">${s}</span>`}).join("")}</div>`;
}
function scSchoolPage(){
  const st=SC.st, first=st.programs.find(p=>p.course), c=first&&scCourse(first.course), staff=scGate().staff;
  const open=(st.state.tutors||[]).filter(t=>t.enabled!==false||staff).map(t=>scCourse(t.slug));
  if(!c) return scMsg("Seastack AI School","The first course is being prepared.");
  const n=c.lessons.length, v=c.page.example;
  return `<div class="sc">${scHead(1)}
  <section class="band night" style="padding-block:clamp(44px,6vw,80px)"><div class="in"><div class="two" style="--a:1.3fr"><div class="stack" style="gap:20px"><h1>Seastack AI School</h1><p class="big">Learn AI. Build your skills. Create your future.</p><p class="sub">SeastackSchool's own school. ${esc(c.teacher.name)}, shown here, is an AI teacher, not a person.</p><div class="row"><a class="b g" href="#/course/${c.slug}">See the first course</a></div></div>${scOrbit(c.teacher)}</div></div></section>
  <nav class="tabs2" aria-label="School"><div>${[["Overview","sc-o"],["Programs","sc-p"],["Faculty","sc-f"],["Admissions","sc-a"],["Support","sc-s"]].map(([t,i])=>`<button type="button" onclick="scGo('${i}')">${t}</button>`).join("")}</div></nav>
  <section class="band" id="sc-o"><div class="in"><div class="two" style="--a:.8fr"><div class="stack"><h2>Real teaching, not just a chat</h2><p class="sub">Every lesson follows the same five steps, so you learn the idea, use it and find out how you did.</p></div>
    <div class="card stack" style="border-radius:28px;gap:22px"><div class="stepbar">${SC_STEPS.map((s,i)=>`<span class="${i<2?"on":""}">${s}</span>`).join("")}</div>${v?`<b class="d" style="font-size:1.8rem">${esc(v.title)}</b>${scParts(v.parts)}<div class="row" style="flex-wrap:nowrap;align-items:flex-end">${scFace(c.teacher,72)}<p class="says" style="border-radius:16px 16px 16px 4px;flex:1">${esc(v.say)}</p></div>`:""}</div></div></div></section>
  <section class="band sand" id="sc-p"><div class="in"><h2>Learning paths</h2><ol class="paths">${st.programs.map((p,i)=>`<li class="${p.course?"on":""}"><div class="line"><i>${i+1}</i></div><div class="stack" style="gap:6px"><h3>${esc(p.name)}</h3><p class="sub">${esc(p.summary)}</p>${p.course?`<a class="txt" href="#/course/${p.course}">See the course</a>`:`<b class="sub">In preparation</b>`}</div></li>`).join("")}</ol></div></section>
  <section class="band" id="sc-f"><div class="in"><h2>AI faculty</h2>${open.map(x=>`<div class="two" style="--a:1fr"><div class="portrait">${scFace(x.teacher,210,scLight(x.teacher.color))}</div><div class="stack" style="align-items:flex-start"><h3 style="font-size:clamp(2.4rem,4vw,3.2rem)">${esc(x.teacher.name)}</h3>${SC_AI}${x.enabled===false?`<span class="note"><b>Hidden: staff only.</b> Internal test.</span>`:""}<p class="big sub">${esc(x.teacher.intro)}</p><a class="txt" href="#/course/${x.slug}">See ${esc(x.teacher.name)}'s course</a></div></div>`).join("")}<p class="sub">More AI teachers join only after they pass our teaching, accuracy and safety tests.</p></div></section>
  <section class="band lav" id="sc-a"><div class="in"><h2>How to join</h2><div class="cols" style="--n:4">${[["Create an account","Free, and takes a few minutes."],["Try lesson 1","The first lesson of a course is free."],["Choose any-time study","Learn at your own pace."],["Finish the project","Get a certificate of completion."]].map(([a,b],i)=>`<div class="stack" style="gap:6px"><b class="d" style="font-size:34px;color:#5a3bb0">${i+1}</b><h3>${a}</h3><p class="sub">${b}</p></div>`).join("")}</div><p class="sub">Ages ${c.min_age} and over.${c.min_age<18?" Under 18, a parent or guardian has to agree first.":""} A certificate shows you finished the course. It is not a degree, diploma or accredited qualification.</p></div></section>
  <section class="band" id="sc-s" style="padding-block:40px"><div class="in"><div class="row" style="justify-content:space-between"><div class="stack" style="gap:6px"><h3>Need a person?</h3><p class="sub">Write to our support team, or report a problem with an AI answer.</p></div><a class="b g" href="#/help">Contact support</a></div></div></section>${scFoot()}</div>`;
}

/* ---------- course page ---------- */
function scPrice(c){
  const p=c.price_anytime_launch, r=c.price_anytime, f=x=>"$"+Number(x).toLocaleString("en-US",{maximumFractionDigits:2});
  return c.launch_pricing&&p!=null ? `<b class="d" style="font-size:34px">${f(p)}</b><p class="sub">Launch price${r!=null?`. Regular price ${f(r)}`:""}. One payment, no subscription.</p>`
    : r!=null ? `<b class="d" style="font-size:34px">${f(r)}</b><p class="sub">One payment, no subscription.</p>` : `<b class="d" style="font-size:26px">Price to be announced</b><p class="sub">One payment, no subscription.</p>`;
}
function scCoursePage(slug){
  const c=scCourse(slug); if(!c) return scMsg("Course not found","This course is not open.",`<a class="b" href="#/school-preview">See the school</a>`);
  const n=c.lessons.length, t=c.teacher, nm=esc(t.name), pg=c.page, ex=pg.example, free=c.free_lessons??1, acc=c.access||{};
  let from=0; const groups=(pg.groups&&pg.groups.length?pg.groups:[{title:"Lessons",to:n}]).map(g=>{ const l=c.lessons.slice(from,g.to), s=from+1; from=g.to; return {t:g.title,s,l} }).filter(g=>g.l.length);
  const d=scDone(), next=c.lessons.find(l=>!scLessonDone(l,d))||c.lessons[0], started=c.lessons.some(l=>(l.exercises||[]).some(e=>d.has(l.n+":"+e.id)));
  return `<div class="sc">${scHead()}
  <section class="band lav" style="padding-block:clamp(44px,6vw,88px)"><div class="in"><div class="two" style="--a:1.5fr"><div class="stack" style="gap:18px;align-items:flex-start"><a class="txt" href="#/school-preview">Seastack AI School</a>${c.enabled===false?`<span class="note"><b>Hidden: staff only.</b> Internal test.</span>`:""}<h1 style="font-size:clamp(2.6rem,5.4vw,4.6rem)">${esc(c.subject)}</h1><p class="big sub">${esc(c.tagline)}</p>
    <div class="row">${scFace(t,60)}<b>Taught by ${nm}</b>${SC_AI}</div><div class="facts">${[[n,"lessons"],[(pg.minutes||45)+" min","each, about"],[esc(c.level||"Beginner"),"level"],[c.min_age+"+","age"]].map(([a,b])=>`<div><b>${a}</b><span class="sub">${b}</span></div>`).join("")}</div></div>
    <aside class="buy"><h3 style="font-size:1.75rem">Any-time course</h3><p class="sub">Learn one to one with ${nm}, at your own pace. Ask questions as you go.</p>${scPrice(c)}<a class="b" href="#/classroom/${c.slug}/${started?next.pos:1}">${started?`Continue lesson ${next.pos}`:free>0?"Start lesson 1 free":"See lesson 1"}</a>${acc.version?`<p><b>You are enrolled.</b></p>`:`<button class="b g" type="button" disabled>Enrolment is not open yet</button>`}</aside></div></div></section>
  <section class="band"><div class="in"><h2>What you will be able to do</h2>${ex?`<div class="two" style="--a:1.1fr"><div class="stack" style="background:var(--lav);border-radius:24px;padding:clamp(20px,2.6vw,30px);gap:18px"><b>You will write requests like this</b>${scParts(ex.parts)}</div><div class="stack" style="gap:10px"><b>And get an answer you can use</b><ol class="ans">${(ex.result||[]).map(x=>`<li>${esc(x)}</li>`).join("")}</ol></div></div>`:""}
    <div class="cols">${(pg.outcomes||[]).map(o=>`<div class="stack" style="gap:6px"><h3>${esc(o.title)}</h3><p class="sub">${esc(o.text)}</p></div>`).join("")}</div></div></section>
  <section class="band sand"><div class="in"><h2>The ${n} lessons</h2><div class="cols mods" style="--n:${Math.min(4,groups.length)}">${groups.map(g=>`<div class="card stack" style="gap:10px"><h3>${esc(g.t)}</h3><ol start="${g.s}">${g.l.map(l=>`<li>${esc(l.title)}${l.pos<=free?` <b style="color:#2b6340">Free</b>`:""}${scLessonDone(l,d)?` <b style="color:#2b6340">Done</b>`:""}</li>`).join("")}</ol></div>`).join("")}</div></div></section>
  <section class="band"><div class="in"><div class="two" style="--a:.8fr"><div class="stack" style="gap:34px"><div class="stack"><h2>How you are assessed</h2><p class="sub">Each lesson has exercises checked against clear criteria. You can try again within the course allowance.${pg.project?" The final project brings it all together.":""}</p></div><div class="stack"><h2>What you receive</h2><p class="sub">${c.enabled===false?"This is an internal test course. It gives no certificate.":"A certificate of completion. It shows you finished the course. It is not a degree or an accredited qualification."}</p></div></div>
    ${c.enabled===false?`<div class="portrait">${scFace(t,190,scLight(t.color))}</div>`:`<figure style="margin:0" class="stack"><div class="cert"><img src="app/seal-512.png" width="124" height="124" alt="SeastackSchool seal" style="border-radius:22%"><span>Completed at Seastack AI School</span><b class="d" style="font-size:clamp(2.1rem,3.4vw,2.75rem)">Your name</b><span class="sub">completed the ${n}-lesson course</span><b class="d" style="font-size:1.5rem">${esc(c.subject)}</b><span class="sub" style="border-top:1px solid var(--rule);padding-top:14px">Taught by ${nm}, an AI teacher, not a person</span></div><figcaption class="sub">Sample certificate</figcaption></figure>`}</div></div></section>
  <section class="band sand"><div class="in"><div class="two" style="--a:.6fr;align-items:start"><h2>Questions</h2><div>${[[`Is ${nm} a person?`,`No. ${nm} is an AI teacher. It can make mistakes, so check anything important.`],["What do I need?","A phone or computer, a free account and an internet connection."],["Can I stop and come back?","Yes. The exercises you pass and your chats are saved to your account."],["Is there a group version?","Not yet. It opens when the group classroom is ready."]].map(([q,a])=>`<details class="q"><summary>${q}</summary><p class="sub" style="margin-top:8px">${a}</p></details>`).join("")}${c.notice?`<p class="sub" style="margin-top:18px">${esc(c.notice)}</p>`:""}</div></div></div></section>${scFoot()}</div>`;
}

/* ---------- classroom ---------- */
// quick look for the four parts of a request while the learner types; the AI teacher makes the real check
const SC_REQ = [["What",t=>t.split(/\s+/).filter(Boolean).length>=3],
  ["Who",t=>/\b(?:for|to|aimed at)\s+(?:an?\s|my\s|our\s|the\s|some\s|\d+\s|two\s|three\s|four\s|five\s|six\s|seven\s|eight\s|ten\s)?[\w-]*\s*(?:\w*(?:people|person|adult|kid|child|beginner|friend|famil|team|student|pupil|learner|worker|customer|client|manager|teacher|parent|owner|reader|year-old|guest|colleague|class|boss|neighbour|neighbor|tourist|traveller|me)\w*)\b/i.test(t)],
  ["Format",t=>/\b(?:list|table|bullets?|steps?|checklist|numbered|paragraphs?|email|letter|poem|chart|headings?|timetable|menu|schedule|summary|columns?|script|outline|recipe)\b/i.test(t)],
  ["Length",t=>/\b(?:\d+|one|two|three|four|five|six|seven|eight|nine|ten|a few)\s+(?:\w+\s+){0,2}(?:words?|sentences?|lines?|points?|items?|tips?|bullets?|steps?|ideas?|paragraphs?|minutes?|pages?|courses?)\b|\b(?:short|brief|one line|under \d+|at most|no more than|maximum)\b/i.test(t)]];
const scSplit = t => String(t||"").split(/(?<=[.!?])\s+(?=[A-Z"“'\d(])/).filter(Boolean);
function scType(el){
  SC.draft[el.dataset.k]=el.value;
  document.querySelectorAll("[data-req]").forEach((b,i)=>{ const on=SC_REQ[i][1](el.value); b.classList.toggle("on",on); b.querySelector("span").textContent=on?"Included":"Missing" });
}
function scStep(i){ SC.step=i; scRemember(); render(); window.scrollTo(0,0); const h=$(".sc .board h2"); if(h){ h.tabIndex=-1; h.focus({preventScroll:true}) } }
function scRemember(){ try{ localStorage.setItem("sc:"+SC.key,SC.step) }catch(e){} }
function scPick(slug,pos){ location.hash=`#/classroom/${slug}/${pos}` }
async function scEnter(c,l){
  SC.key=c.slug+"/"+l.pos; SC.ex=null; SC.step=0; T.msgs=[]; T.conv=null; T.err=""; T.note=""; T.kind="lesson"; T.lesson=l.n; T.tutor=c.slug;
  try{ SC.step=Math.min(4,Math.max(0,+localStorage.getItem("sc:"+SC.key)||0)) }catch(e){}
  const k=SC.key, v=(SC.st.state.conversations||[]).filter(x=>x.lesson===l.n&&x.kind!=="question").sort((a,b)=>Date.parse(b.last_at)-Date.parse(a.last_at))[0];
  if(!v) return;
  const m=await sb.from("tutor_messages").select("id,role,body,hidden,fixed,redacted,check_result,created_at").eq("conversation_id",v.id).order("created_at");
  if(SC.key!==k || T.conv || T.sending) return;
  T.conv=v.id; T.msgs=m.data||[]; render(); scLogEnd();
}
function scLogEnd(){ setTimeout(()=>{ const b=$("#sc-log"); if(b) b.scrollTop=b.scrollHeight },30) }
async function scSend(text,key){
  text=(text||"").trim(); if(!text || T.sending) return;
  const who=(scCourse(T.tutor)||{teacher:{name:"Your teacher"}}).teacher.name, at=SC.key;
  T.sending=true; T.err=""; T.note=""; T.msgs.push({id:"tmp",role:"user",body:text}); render(); scLogEnd();
  let d={};
  try{
    const r=await sb.functions.invoke("ai-tutor",{body:{action:"chat",conversation:T.conv,lesson:T.lesson,kind:"lesson",text}});
    d=r.data||{};
    if(r.error&&!r.data){ try{ d=await r.error.context.json() }catch(e){ d={} }
      if(r.error.context&&r.error.context.status===401) d={error:"Your sign-in has expired. Please sign in again and try once more."} }
  }catch(e){ d={} }
  T.sending=false;
  if(SC.key!==at) return;                    // the learner opened another lesson meanwhile; the reply is saved in that chat
  T.msgs=T.msgs.filter(m=>m.id!=="tmp");
  if(!d.ok){ T.err=d.blocked||d.error||`${who} could not be reached just now. Check your internet connection and try again.`; SC.draft[key||at+":chat"]=SC.draft[key||at+":chat"]||text; render(); return }
  T.conv=d.conversation; const mine={id:d.user_message,role:"user",body:text}; T.msgs.push(mine);
  if(d.redacted){ T.note=d.redacted; const m=await sb.from("tutor_messages").select("body").eq("id",d.user_message).maybeSingle(); if(m.data) mine.body=m.data.body }
  T.msgs.push({id:d.reply.id,role:"assistant",body:d.reply.body,fixed:d.reply.fixed,check_result:d.reply.check});
  if(d.reply.check&&d.reply.check.exercise){ SC.ex=d.reply.check.exercise; if(SC.step!==4||!d.reply.check.passed) SC.step=3; scRemember() }
  await scLoad(true); render(); scLogEnd();
  if(d.reply.check) window.scrollTo(0,0);
}
function scChat(e){ e.preventDefault(); const b=$("#echo-text"), k=b.dataset.k, v=b.value; SC.draft[k]=""; scSend(v,k) }
function scAnswer(id){ const k=SC.key+":"+id, v=SC.draft[k]||""; if(!v.trim()) return toast("Write your answer first"); scSend(`Exercise ${id}. My answer:\n${v}`,k) }

function scShow(s){
  if(!s) return "";
  if(s.left) return `${s.intro?`<p class="big sub">${esc(s.intro)}</p>`:""}<div class="duo"><div class="${s.contrast?"no":""}"><b>${esc(s.left.label)}</b><p>${esc(s.left.text)}</p></div><div class="${s.contrast?"yes":""}"><b>${esc(s.right.label)}</b><p>${esc(s.right.text)}</p></div></div>`;
  const [a,...b]=scSplit(s.text);
  return `<div class="example stack"><p class="big"><b>${esc(a||"")}</b></p>${b.map(x=>`<p class="big">${esc(x)}</p>`).join("")}${s.table?`<div class="scroll"><table><thead><tr>${s.table[0].map(x=>`<th>${esc(x)}</th>`).join("")}</tr></thead><tbody>${s.table.slice(1).map(r=>`<tr>${r.map(x=>`<td>${esc(x)}</td>`).join("")}</tr>`).join("")}</tbody></table></div>`:""}${s.after?scSplit(s.after).map(x=>`<p>${esc(x)}</p>`).join(""):""}</div>`;
}
function scExercise(l,list,d,s,label){
  const e=list.find(x=>x.id===SC.ex)||list.find(x=>!d.has(l.n+":"+x.id))||list[0], k=SC.key+":"+e.id, v=SC.draft[k]||"", ok=d.has(l.n+":"+e.id);
  return `${list.length>1?`<div class="exs" role="group" aria-label="Exercises">${list.map((x,i)=>`<button type="button" aria-pressed="${x.id===e.id}" onclick="SC.ex='${x.id}';render()">Exercise ${i+1}${d.has(l.n+":"+x.id)?" ✓":""}</button>`).join("")}</div>`:""}
    <p class="big">${esc(e.task.replace(/\b(?:exercise )?\d+([ab])\b/gi,(m,x)=>"Exercise "+(x.toLowerCase()==="a"?1:2)))}</p>${ok?`<p class="done"><b>Passed.</b> You can still practise it again.</p>`:""}
    <label class="f">Your answer<textarea rows="5" maxlength="1800" data-k="${esc(k)}" oninput="scType(this)" placeholder="Write it here">${esc(v)}</textarea></label>
    ${s.helper==="request"?`<div><div class="tiles">${SC_REQ.map(([n,f])=>{const on=f(v);return `<div data-req class="${on?"on":""}"><b>${n}</b><span>${on?"Included":"Missing"}</span></div>`}).join("")}</div><p class="sub" style="margin-top:8px;font-size:15px">A quick hint while you type. Your teacher makes the real check.</p></div>`
      :`<div><b>A good answer</b><ul class="need">${e.criteria.map(x=>`<li>${esc(x)}</li>`).join("")}</ul></div>`}
    <div><button type="button" class="b" onclick="scAnswer('${e.id}')" ${T.sending||scBlocked()?"disabled":""}>${T.sending?"Checking…":label}</button></div>`;
}
const scBlocked = () => SC.st.state.blocked||"";
function scBoard(c,l,d){
  const s=(SC.st.steps||{})[l.n]||{}, nm=esc(c.teacher.name), base=l.exercises||[], checks=T.msgs.filter(m=>m.check_result&&m.check_result.exercise), last=checks[checks.length-1];
  const all=s.improve?[...base,s.improve]:base, done=scLessonDone(l,d), next=c.lessons.find(x=>x.pos===l.pos+1);
  if(SC.step===0){ const x=scSplit(s.explain||l.summary), lead=x.shift();
    return `<div class="lead"><div class="stack"><h2>${esc(l.title)}</h2><p class="big sub">${esc(lead||"")}</p></div>${s.visual?"":scArt(s.art)}</div>${s.visual?`<div class="example">${scParts(s.visual)}</div>`:""}${x.length?`<ul class="ideas">${x.map(t=>`<li>${esc(t)}</li>`).join("")}</ul>`:""}`; }
  if(SC.step===1) return `<h2>See the difference</h2>${scShow(s.show)||`<p class="big sub">${nm} shows you an example in the conversation. Press "Start with ${nm}".</p>`}`;
  if(SC.step===2) return `<h2>Your turn</h2>${scExercise(l,base,d,s,"Check my answer")}`;
  if(SC.step===3){
    if(!last) return `<h2>How did you do?</h2><p class="big sub">Nothing to check yet. Write your answer in the Try step, and ${nm} marks it against clear criteria.</p>${s.hint?`<p class="tip"><b>A question to ask yourself:</b> ${esc(s.hint)}</p>`:""}<div><button type="button" class="b" onclick="scStep(2)">Go to Try</button></div>`;
    const k=last.check_result, i=T.msgs.indexOf(last), mine=T.msgs.slice(0,i).reverse().find(m=>m.role==="user"), pass=k.passed&&!(k.criteria||[]).some(x=>!x.met);
    return `<h2>${pass?"You passed this exercise":"Good start. Not there yet"}</h2>${mine?`<blockquote class="says" style="margin:0;border-radius:12px">${esc(mine.body.replace(/^Exercise \w+\. My answer:\n/,""))}</blockquote>`:""}<ul class="marks">${(k.criteria||[]).map(x=>`<li class="${x.met?"met":""}"><b>${x.met?"Met":"To improve"}</b><span>${esc(x.name)}</span></li>`).join("")}</ul>${k.tip?`<p class="tip"><b>Tip:</b> ${esc(k.tip)}</p>`:""}
      <div class="row">${pass&&base.some(e=>!d.has(l.n+":"+e.id))?`<button type="button" class="b" onclick="SC.ex=null;scStep(2)">Next exercise</button>`:pass?`<button type="button" class="b" onclick="SC.ex=null;scStep(4)">Go to Improve</button>`:`<button type="button" class="b" onclick="SC.ex='${esc(k.exercise)}';scStep(${base.some(e=>e.id===k.exercise)?2:4})">Change one thing and try again</button>`}</div>`;
  }
  return `<h2>${done?"Lesson complete":"Make it better"}</h2>${done?`<p class="done"><b>You passed every exercise in this lesson.</b> ${s.improve&&!d.has(l.n+":"+s.improve.id)?"One extra challenge is below if you want it.":""}</p>`:`<p class="big sub">Take one thing from the feedback, change it and send it again.</p>`}
    ${done&&next?`<div><button type="button" class="b" onclick="scPick('${c.slug}',${next.pos})">Open lesson ${next.pos}: ${esc(next.title)}</button></div>`:""}
    ${s.improve?scExercise(l,[s.improve],d,{},done?"Check the extra challenge":"Check my improvement"):!done?`<div><button type="button" class="b" onclick="SC.ex=null;scStep(2)">Go to the exercises</button></div>`:""}
    ${done&&!next&&c.enabled!==false&&c.lessons.every(x=>scLessonDone(x,d))?certBox(c):""}`;
}
const SC_SAY = [["Read the board first. Then press Start and I will lead the lesson, or go on to the next step."],["Compare what you see. Which part makes the difference?"],["Write your own answer. I will check it against clear criteria."],["Read the feedback. What would you change first?"],["One more change often makes the biggest difference."]];
function scTalk(c,l){
  const t=c.teacher, nm=esc(t.name), g=scGate(), off=T.sending||!!scBlocked(), k=SC.key+":chat", started=T.msgs.length>0;
  return `<section class="talk" aria-label="Conversation with ${nm}"><div class="who">${scFace(t,52)}<div><b style="font-size:19px">${nm}</b>${SC_AI}</div></div>
    <div id="sc-log" aria-live="polite" tabindex="0" aria-label="Messages">${started?"":`<p class="says">${SC_SAY[SC.step][0]}</p>`}
      ${T.msgs.map(m=>m.role==="user"?`<div class="me">${esc(m.body)}</div>`:m.hidden?`<p class="sub">This answer was reported and is hidden while a person reviews it.</p>`:`<div><p class="says">${esc(m.body)}</p>${m.id&&m.id!=="tmp"?`<div>${window.speechSynthesis?`<button class="mini" type="button" aria-label="Read this answer out loud" onclick="tutorSpeak(this,'${m.id}')">${T.speaking===m.id?"■ Stop":"🔊 Read out"}</button>`:""}${m.fixed?"":`<button class="mini" type="button" onclick="tutorReportOpen('${m.id}')">Report this answer</button>`}</div>`:""}</div>`).join("")}
      ${T.sending?`<p class="sub">${nm} is writing…</p>`:""}</div>
    ${T.note?`<p class="note">${esc(T.note)}</p>`:""}${T.err||scBlocked()?`<p class="note" role="alert">${esc(T.err||scBlocked())}</p>`:""}
    <div class="row" style="gap:8px">${started?`<button type="button" class="b g s" onclick="scSend('Please explain this lesson\\'s main idea another way.')" ${off?"disabled":""}>Explain it another way</button>`:`<button type="button" class="b g s" onclick="scSend('Please start the lesson.')" ${off?"disabled":""}>Start with ${nm}</button>`}</div>
    <form class="stack" style="gap:10px" onsubmit="scChat(event)"><label class="f" for="echo-text">Answer or ask a question</label><textarea id="echo-text" rows="3" maxlength="${g.max_input_chars||2000}" data-k="${esc(k)}" oninput="SC.draft[this.dataset.k]=this.value" ${off?"disabled":""}>${esc(SC.draft[k]||"")}</textarea>
      <div class="row" style="gap:8px;flex-wrap:nowrap"><button class="b" style="flex:1" ${off?"disabled":""}>Send</button>${window.SpeechRecognition||window.webkitSpeechRecognition?`<button type="button" id="echo-mic" class="b g s" aria-label="Speak instead of typing" onclick="tutorListen()" ${off?"disabled":""}>🎤</button>`:""}</div></form>
    <p class="sub" style="font-size:15px">AI can make mistakes. Check anything important. Do not share personal details.</p></section>`;
}
function scClassroom(slug,pos){
  const c=scCourse(slug), g=scGate(), s=SC.st.state; if(!c||!c.lessons.length) return scMsg("Course not found","This course is not open.",`<a class="b" href="#/school-preview">See the school</a>`);
  const l=c.lessons.find(x=>x.pos===+pos)||c.lessons[0], nm=esc(c.teacher.name), back=`<a class="b g" href="#/course/${c.slug}">Back to the course</a>`;
  if(!s.signed_in) return scMsg("Sign in to start",`Your lessons and progress are saved to your account.`,`<a class="b" href="#/account">Sign in or create an account</a>${back}`);
  if(!g.open) return scMsg("Not open yet","Our AI teachers are being tried by a small group first.",back);
  if(g.age!=null&&g.age<c.min_age&&!g.staff) return scMsg("This course is for older learners",`It is for people aged ${c.min_age} and over.`,back);
  if(!g.accepted) return `<div class="sc">${scHead()}<section class="band"><div class="in" style="max-width:760px"><div class="row">${scFace(c.teacher,72)}${SC_AI}</div><h2>Before your first lesson</h2><div class="card">${TUTOR_RULES}</div><div class="row">${g.under13?"":`<button class="b" type="button" onclick="tutorAccept().then(()=>scLoad(true))">I understand: start learning</button>`}${back}</div></div></section></div>`;
  if(g.minor&&!g.consented) return `<div class="sc">${scHead()}<section class="band"><div class="in" style="max-width:760px"><h2>Ask a parent or guardian</h2><p class="big sub">You are under 18, so a parent or guardian has to agree first. We email them what the AI teachers are and what is saved.</p>${g.consent_requested_at?`<p class="note">We emailed ${esc(g.parent_email)}. Waiting for them to agree.</p>`:""}<form class="stack" onsubmit="tutorParent(event).then(()=>scLoad(true))"><label class="f">Parent or guardian email<input id="echo-parent" type="email" required style="font:inherit;font-weight:400;min-height:50px;border:1px solid #b9abd8;border-radius:10px;padding:0 14px"></label><div class="row"><button class="b">${g.consent_requested_at?"Send again":"Send email"}</button>${back}</div></form></div></section></div>`;
  if(SC.key!==c.slug+"/"+l.pos) scEnter(c,l);
  const d=scDone(), n=c.lessons.filter(x=>scLessonDone(x,d)).length, locked=scLocked(c,l);
  return `<div class="sc room"><header class="bar1"><a class="b g s" href="#/course/${c.slug}">Course</a><select aria-label="Choose a lesson" onchange="scPick('${c.slug}',this.value)">${c.lessons.map(x=>`<option value="${x.pos}" ${x.n===l.n?"selected":""}>${scLessonDone(x,d)?"✓ ":scLocked(c,x)?"🔒 ":""}Lesson ${x.pos} of ${c.lessons.length}: ${esc(x.title)}</option>`).join("")}</select>
    <div class="prog"><span>${n} of ${c.lessons.length} lessons done</span><div class="pb" role="progressbar" aria-label="Course progress" aria-valuenow="${n}" aria-valuemin="0" aria-valuemax="${c.lessons.length}"><i style="width:${n/c.lessons.length*100}%"></i></div></div></header>
    <h1 class="sr">${esc(c.subject)}, lesson ${l.pos}: ${esc(l.title)}</h1>${SC_LIVE?"":`<div class="hidden-note">Hidden preview. Visitors cannot see this page.</div>`}<main class="desk" ${locked?'style="grid-template-columns:minmax(0,1fr);max-width:860px"':""}><section class="board" aria-label="Teaching board">${locked?`<div class="stack" style="margin:auto 0;align-items:flex-start;gap:20px">${scFace(c.teacher,96)}<h2>Lesson ${l.pos} is part of the full course</h2><p class="big sub">Lesson 1 is free. Enrolment for the full course is not open yet, and nothing is charged.</p><div class="row"><a class="b" href="#/classroom/${c.slug}/1">Open lesson 1</a>${back}</div></div>`:`
      <nav class="five" aria-label="Lesson steps">${SC_STEPS.map((x,i)=>`<button type="button" ${i===SC.step?'aria-current="step"':""} onclick="scStep(${i})">${x}</button>`).join("")}</nav>
      <div class="stack" style="gap:20px">${scBoard(c,l,d)}</div><div class="end"><button type="button" class="b g" onclick="scStep(${Math.max(0,SC.step-1)})" ${SC.step?"":"disabled"}>Back</button>${SC.step<4?`<button type="button" class="b ${SC.step===2?"g":""}" onclick="scStep(${SC.step+1})">Next step</button>`:""}</div>`}</section>${locked?"":scTalk(c,l)}</main>
    ${T.report?`<dialog open class="rep" aria-label="Report this answer"><h3>Report this answer</h3><form class="stack" onsubmit="tutorReportSend(event)"><label class="f">What is wrong?<select name="reason" required style="font:inherit;min-height:48px"><option value="harmful">Harmful or unsafe</option><option value="wrong">Wrong or misleading</option><option value="age">Inappropriate for my age</option><option value="uncomfortable">Made me uncomfortable</option><option value="other">Other</option></select></label><label class="f">Anything to add? (optional)<textarea name="details" maxlength="1000" rows="3"></textarea></label><div class="row"><button class="b">Send report</button><button type="button" class="b g" onclick="T.report=null;render()">Cancel</button></div></form></dialog>`:""}</div>`;
}

/* ---------- routes ---------- */
function scPage(){
  const [r,a,b]=location.hash.replace(/^#\/?/,"").split("/");
  // someone signed in or out: load again, once per change
  const who=(A.user&&A.user.id)||"";
  if(SC.st && SC.who!==who){ SC.st=null; SC.key="" }
  SC.who=who;
  if(!SC.st){ scLoad(); return `<div class="sc"><section class="band"><div class="in"><p>Loading…</p></div></section></div>` }
  if(!scAllowed()) return scMsg("This page is not open yet","Seastack AI School is being prepared.",`<a class="b" href="#/">Go to the home page</a>`);
  return r==="course"?scCoursePage(a):r==="classroom"?scClassroom(a,b):scSchoolPage();
}
const scPrevRender = render;
render = function(){
  const on=SC_ROUTES.includes(routeName());
  document.body.classList.toggle("sc-on",on);
  if(!on){ if(SC.was){ SC.was=false; SC.key=""; aiSchoolNoindex(false); T.conv=null; T.msgs=[] } return scPrevRender() }
  SC.was=true; if(!SC_LIVE) aiSchoolNoindex(true);
  const f=document.activeElement, k=f&&f.dataset&&f.dataset.k, at=k&&f.selectionStart;     // keep the typing place when the page redraws
  $("#app").innerHTML=scPage();
  if(k){ const n=document.querySelector(`.sc textarea[data-k="${CSS.escape(k)}"]`); if(n&&!n.disabled){ n.focus({preventScroll:true}); try{ n.setSelectionRange(at,at) }catch(e){} } }
};
// tutor.js removes the noindex mark on every page change; ours runs after it
window.addEventListener("hashchange",()=>{ if(SC_ROUTES.includes(routeName())&&!SC_LIVE) aiSchoolNoindex(true) });
if(SC_ROUTES.includes(routeName())) render();
