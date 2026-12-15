/* ---------- Seastack AI School: school page and course page (the classroom is in classroom.js) ----------
   Loaded after tutor.js. Routes: #/school-preview, #/course/<course>, #/classroom/<course>/<lesson>.
   HIDDEN until SC_LIVE is true: only staff see these pages, nothing links to them, and they are marked noindex.
   A teacher or course is data (ai_teachers, tutors, tutor_lessons.steps). Nothing here is written for one teacher.
   Every rule is enforced in the database and the ai-tutor function; this file only draws. */
const SC_LIVE = false;
const SC_ROUTES = ["school-preview","course","classroom","exam","review"];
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
function scFace(t, size, color, mood){
  let [body,face]=SC_SHAPES[t.shape]||SC_SHAPES.bubble, c=color||t.color;
  if(mood==="think") face='<path d="M64 76h24M112 76h24" stroke="#fff" stroke-width="9" stroke-linecap="round"/><circle cx="100" cy="118" r="7" fill="#ffc76a"/>';
  if(mood==="happy") face='<path d="M64 84q12-18 24 0M112 84q12-18 24 0" fill="none" stroke="#fff" stroke-width="9" stroke-linecap="round"/><path d="M76 108q24 28 48 0" fill="none" stroke="#ffc76a" stroke-width="8" stroke-linecap="round"/>';
  if(mood==="talk") face='<circle cx="76" cy="78" r="12" fill="#fff"/><circle cx="124" cy="78" r="12" fill="#fff"/><ellipse class="mouth" cx="100" cy="115" rx="15" ry="11" fill="#2a1f5c" stroke="#ffc76a" stroke-width="6"/>';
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
  const [r,lim]=await Promise.all([sb.rpc("school_state"),sb.rpc("tutor_limits")]); SC.lim=lim.data||null;
  SC.loading=false; SC.failed=!!r.error;
  const em=((r.error&&r.error.message)||"").toLowerCase(); SC.why=!r.error?"":/session has ended|jwt|expired|not authenticated/.test(em)?"expired":/fetch|network|failed to fetch|load failed/.test(em)?"network":"server";
  SC.st = r.data || {state:{signed_in:false,lessons:[],tutors:[]},programs:[],teachers:[],courses:{},steps:{}};
  T.st = SC.st.state; T.reopened = true;
  if(SC_ROUTES.includes(routeName())) render();
}
const scGate = () => ((SC.st||{}).state||{}).gate||{};
const scAllowed = () => SC_LIVE || !!scGate().staff || !!scGate().tester || !!window.SC_PREVIEW;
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
    : r!=null ? `<b class="d" style="font-size:34px">${f(r)}</b><p class="sub">One payment, no subscription.</p>` : `<b class="d" style="font-size:26px">Price coming soon</b><p class="sub">One payment, no subscription.</p>`;
}
// the student's own record. Passing every exercise is "completed"; "understanding shown" needs steady or repeated correct work (tutor_lesson_status in the database)
async function scRecord(slug){ SC.rec={slug}; const r=await sb.rpc("tutor_my_record",{p_tutor:slug}); SC.rec={slug,data:r.data,failed:!!r.error}; if(routeName()==="course") render() }
function scRecordView(j,own){
  const day=x=>new Date(x).toLocaleDateString(undefined,{day:"numeric",month:"short",year:"numeric"});
  return `<div class="cols">${j.skills.map(k=>`<div class="card stack" style="gap:8px"><h3>${esc(k.title)}</h3><p class="sub">Completed: ${k.completed} of ${k.lessons} lessons</p><p><b>Understanding shown: ${k.shown} of ${k.lessons}</b></p></div>`).join("")}</div>
    ${j.strengths.length?`<p><b>Strengths:</b> ${j.strengths.map(esc).join(", ")}</p>`:""}
    ${j.improve.length?`<div><b>Work on next</b><ul class="need">${j.improve.map(x=>`<li>Lesson ${x.lesson}, ${esc(x.title)}: ${(x.points||[]).map(esc).join("; ")}</li>`).join("")}</ul></div>`:""}
    ${j.history.length?`<details class="more" ${own&&X.ask?"open":""}><summary>Assessment history (${j.history.length})</summary><div class="scroll"><table class="sheet"><thead><tr><th scope="col">Date</th><th scope="col">Lesson</th><th scope="col">Exercise</th><th scope="col">Marking points met</th><th scope="col">Result</th>${own?`<th scope="col">Check</th>`:""}</tr></thead><tbody>${j.history.map(x=>`<tr><td>${day(x.at)}</td><td>${x.lesson}</td><td>${x.exercise==="challenge"?"New challenge":esc(x.exercise)+(x.extra?" (extra)":"")}</td><td>${x.met} of ${x.points}</td><td>${x.passed?"Passed":"Not yet"}${x.corrected?" (corrected)":""}</td>${own?`<td>${x.appeal&&!(x.appeal.again&&X.ask===x.id)?{open:"Being checked",upheld:"Mark changed",partly:"Mark partly changed",declined:"Mark stays"}[x.appeal.status]+(x.appeal.reply?": "+esc(x.appeal.reply):"")+(x.appeal.again?` <button type="button" class="b s g" onclick="X.ask='${x.id}';render()">Ask a different person</button>`:""):x.passed||!x.id?"":X.ask===x.id?xAppealForm("exercise",x.id):`<button type="button" class="b s g" onclick="X.ask='${x.id}';render()">I think this is wrong</button>`}</td>`:""}</tr>`).join("")}</tbody></table></div></details>`:`<p class="sub">No marked answers yet.</p>`}`;
}
function scRecordBand(slug){
  if(!SC.st.state.signed_in) return ""; if(!SC.rec||SC.rec.slug!==slug) scRecord(slug);
  const r=SC.rec; return r.failed?"":`<section class="band"><div class="in"><h2>Your record</h2>${r.data?scRecordView(r.data,true):`<p class="sub">Loading…</p>`}<p class="sub sm">"Completed" means you passed every exercise. "Understanding shown" means you also did so without much trouble, or used the skill correctly in a new situation.</p>${r.data?xRecordExtras(slug):""}</div></section>`;
}
function scCoursePage(slug){
  const c=scCourse(slug); if(!c) return scWhyMsg("course");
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
  ${scRecordBand(slug)}
  <section class="band"><div class="in"><div class="two" style="--a:.8fr"><div class="stack" style="gap:34px"><div class="stack"><h2>How you are assessed</h2><p class="sub">Each lesson has exercises checked against clear criteria. You can try again within the course allowance.${pg.project?" The final project brings it all together.":""}</p></div><div class="stack"><h2>What you receive</h2><p class="sub">${c.enabled===false?"This is an internal test course. It gives no certificate.":"A certificate of completion. It shows you finished the course. It is not a degree or an accredited qualification."}</p></div></div>
    ${c.enabled===false?`<div class="portrait">${scFace(t,190,scLight(t.color))}</div>`:`<figure style="margin:0" class="stack"><div class="cert"><img src="app/seal-512.png" width="124" height="124" alt="SeastackSchool seal" style="border-radius:22%"><span>Completed at Seastack AI School</span><b class="d" style="font-size:clamp(2.1rem,3.4vw,2.75rem)">Your name</b><span class="sub">completed the ${n}-lesson course</span><b class="d" style="font-size:1.5rem">${esc(c.subject)}</b><span class="sub" style="border-top:1px solid var(--rule);padding-top:14px">Taught by ${nm}, an AI teacher, not a person</span></div><figcaption class="sub">Sample certificate</figcaption></figure>`}</div></div></section>
  <section class="band sand"><div class="in"><div class="two" style="--a:.6fr;align-items:start"><h2>Questions</h2><div>${[[`Is ${nm} a person?`,`No. ${nm} is an AI teacher. It can make mistakes, so check anything important.`],["What do I need?","A phone or computer, a free account and an internet connection."],["Can I stop and come back?","Yes. The exercises you pass and your chats are saved to your account."],["Is there a group version?","Not yet. It opens when the group classroom is ready."]].map(([q,a])=>`<details class="q"><summary>${q}</summary><p class="sub" style="margin-top:8px">${a}</p></details>`).join("")}${c.notice?`<p class="sub" style="margin-top:18px">${esc(c.notice)}</p>`:""}</div></div></div></section>${scFoot()}</div>`;
}

/* ---------- routes ---------- */
function scPage(){
  const [r,a,b]=location.hash.replace(/^#\/?/,"").split("/");
  if(A.loading||A.loadErr) return `<div class="sc"><section class="band"><div class="in">${accountWait("account")}</div></section></div>`;
  // someone signed in or out: load again, once per change
  const who=(A.user&&A.user.id)||"";
  if(SC.st && SC.who!==who){ SC.st=null; SC.key=""; SC.trans=null; X.slug=""; X.paper=null }
  SC.who=who;
  if(!SC.st){ scLoad(); return `<div class="sc"><section class="band"><div class="in"><p>Loading…</p></div></section></div>` }
  if(r==="review") return xReview(a);          // the reviewer is not staff, so this page has its own check in the database
  if(!scAllowed()) return scWhyMsg("school");
  return r==="course"?scCoursePage(a):r==="classroom"?scClassroom(a,b):r==="exam"?scExam(a):scSchoolPage();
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

/* why a school page cannot open: say the real, safe reason (owner 15 Dec) */
function scWhyMsg(what){
  const home=`<a class="b" href="#/">Go to the home page</a>`, again=`<button type="button" class="b" onclick="scLoad(true)">Try again</button>`;
  if(SC.why==="expired") return scMsg("Your sign-in has ended","Please sign in again. Your lesson continues from your last saved point.",`<a class="b" href="#/account">Sign in again</a> ${home}`);
  if(SC.why==="network") return scMsg("No connection","We could not reach SeastackSchool. Your saved work is safe. Check your internet connection.",again);
  if(SC.why==="server") return scMsg("Something went wrong on our side","Your saved work is safe. Please try again in a minute.",again);
  const g=scGate();
  if(what==="course"&&(g.tester||g.staff)) return scMsg("This course is not open to your account","It may be closed, or your enrolment may have ended. Your earlier work is kept.",`<a class="b" href="#/school-preview">See the school</a>`);
  if(what==="school"&&(((SC.st||{}).state||{}).signed_in)) return scMsg("Your access is not active","Your AI School access is not open at the moment. Your earlier work is kept.",home);
  return scMsg(what==="course"?"Course not found":"This page is not open yet",what==="course"?"This course is not open.":"Seastack AI School is being prepared.",home);
}
