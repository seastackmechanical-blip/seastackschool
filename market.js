/* ---------- Tools for independent human teachers and their students ----------
   Loaded after school.js, uses the same styles (.sc in school.css). Routes: #/learn, #/find-teacher, #/find-school, #/meet-school/<school>,
   #/how-order, #/meet/<teacher>, #/my-hours, #/my-school, #/rooms,
   #/room/<teacher>/<family>[/<child>], #/board/<class>/<time>.
   HIDDEN: only staff and the accounts the boss adds see these pages (market_state in the database). Every rule is enforced in the database.
   Nothing from Seastack AI School applies here: the teacher decides the goals, the work, the marks, the pass mark and the tries. */
const MK_ROUTES = ["learn","find-teacher","find-school","meet-school","my-school","my-hours","how-order","meet","rooms","room","board","files","tuition"];
var MK = { st:null, who:"", f:null, sched:{}, spage:{}, office:null, hours:null, d:{}, tab:"work", room:null, rooms:null, b:null, pick:null };

const MK_F = {q:"",subject:"",max:"",lang:"",age:"",kind:"",place:"",day:"",sort:"best",trial:false,soon:false,qual:false}; MK.f={...MK_F}; MK.sf={q:"",subject:""};

/* ---------- the order of teachers: the same written rule for everyone (shown on #/how-order) ---------- */
// t = {id, fit, free7, complete, keeps, reviews, avg, checked, given, fresh}. Payment, price, ownership, country, age and gender are not inputs, so they cannot change the order.
function mkOrder(list, day){
  const h = s => { let n=7; for(const c of s) n=(n*31+c.charCodeAt(0))>>>0; n^=n>>>15; return Math.imul(n,2654435761)>>>0 };
  const ready = t => t.free7+t.complete+(t.keeps??1);
  const care = t => ((t.avg||0)*t.reviews+4*5)/(t.reviews+5) + (t.checked?.2:0) + Math.min(t.given||0,100)/500;      // five neutral reviews of 4 stars are added, so one review cannot decide
  // new teachers take turns: each day up to three of them get a small lift, among teachers who fit and are ready equally well. No place is kept for anyone.
  const lift = new Set(list.filter(t=>t.fresh).sort((a,b)=>h(day+"n"+a.id)-h(day+"n"+b.id)).slice(0,3).map(t=>t.id));
  const pts = new Map(list.map(t=>[t.id,Math.round((care(t)+(lift.has(t.id)?.6:0))*10)]));
  return list.slice().sort((x,y)=> y.fit-x.fit || ready(y)-ready(x) || pts.get(y.id)-pts.get(x.id) || h(day+x.id)-h(day+y.id));
}
// the student can choose another order; teachers without the fact (no price, no free time, no review) come last
function mkSort(list, by){
  const k={price:t=>t.price??1e9, soon:t=>t.nextAt??1e15, rating:t=>t.reviews?-t.avg:1, lessons:t=>-(t.given||0)}[by]; return k?list.slice().sort((a,b)=>k(a)-k(b)||(by==="rating"?b.reviews-a.reviews:0)):list;
}
// how well a teacher fits the words: 3 = subject or class name is exactly this, 2 = every word is in a class or subject, 1 = every word is somewhere in the profile, 0 = no
function mkFit(words, names, about){
  const n=s=>String(s||"").toLowerCase(), q=n(words).trim(); if(!q) return 1;
  if(names.some(x=>n(x)===q)) return 3; const w=q.split(/\s+/), all=n(names.join(" "));
  return w.every(x=>all.includes(x)) ? 2 : w.every(x=>(all+" "+n(about)).includes(x)) ? 1 : 0;
}
/* ---------- end of the order ---------- */

const mkMoney = p => "$"+Number(p).toLocaleString("en-US",{maximumFractionDigits:2});
const mkWhen = d => fmtDay(d)+", "+fmtTime(d);
const mkIn = (k,ph="",tag="input",more="") => tag==="textarea" ? `<textarea data-k="${k}" ${more} placeholder="${esc(ph)}" oninput="MK.d['${k}']=this.value">${esc(MK.d[k]||"")}</textarea>` : `<input data-k="${k}" ${more} placeholder="${esc(ph)}" value="${esc(MK.d[k]||"")}" oninput="MK.d['${k}']=this.value">`;
async function mkDo(f, args, good){ const r=await sb.rpc(f,args); if(r.error){ toast(r.error.message); return false } if(good) toast(good); return r.data===null||r.data===undefined?true:r.data }

async function mkLoad(){
  MK.loading=true; const r=await sb.rpc("market_state"), [m,p]=r.data&&r.data.on?await Promise.all([sb.rpc("market_teachers"),sb.rpc("market_schools")]):[{},{}]; MK.loading=false; MK.st=r.data||{on:false}; MK.sched={}; (m.data||[]).forEach(x=>MK.sched[x.id]=x); MK.spage={}; (p.data||[]).forEach(x=>MK.spage[x.id]=x); if(MK_ROUTES.includes(routeName())) render();
}
const mkHead = (on="") => `<div class="hidden-note">Hidden: only staff and invited test accounts can see this.</div><header class="top2"><div><a class="brand" href="#/learn"><img src="app/icon-192.png" width="38" height="38" alt="" onerror="this.remove()">SeastackSchool</a>
  <nav aria-label="Marketplace">${[["learn","Learn"],["find-teacher","Teachers"],["find-school","Schools"],...(mkSchool()?[["my-school","My school"]]:[]),["rooms",A.teacher||A.school?"My students":"My teachers"],["files","Files"],...(A.teacher?[["my-hours","My hours"]]:[]),["messages","Messages"],...(MK.st&&MK.st.boss?[["tuition","Tuition"]]:[])].map(([r,t])=>`<a href="#/${r}" ${r===on?'aria-current="page"':""}>${t}</a>`).join("")}</nav></div></header>`;
const mkPage = (on,body) => `<div class="sc mk">${mkHead(on)}${body}</div>`;
const mkSay = (h,t,b="") => mkPage("",`<section class="band"><div class="in"><div class="stack"><h2>${h}</h2><p class="big sub">${t}</p><div class="row">${b}</div></div></div></section>`);

/* ---------- times: the fixed weekly time of a class, plus the teacher's open hours ---------- */
// minutes are on the teacher's own clock. All of this is checked again in the database when somebody books.
function mkSlots(c, t, sc, now){
  const out=[]; if(!c.openHours||c.type!=="private"||!t.tz) return out;
  const base=new Date(now); base.setUTCHours(0,0,0,0);
  for(let i=-1;i<16;i++){ const d=base.getTime()+i*864e5, dow=new Date(d).getUTCDay();
    for(const [w,a,b] of sc.hours||[]) if(w===dow) for(let m=a;m+c.mins<=b;m+=30) out.push(Math.round(d+m*6e4-tzOffsetAt(t.tz,d+m*6e4)*36e5)); }
  return out;
}
function mkAllowed(c, t, sc, ms, now){      // notice, days off, other lessons and the break between lessons
  const end=ms+c.mins*6e4, gap=(sc.break||0)*6e4, day=(x,n)=>{ const d=Date.parse(x+"T00:00:00Z")+n*864e5; return d-tzOffsetAt(t.tz,d)*36e5 };
  return ms>=now+Math.max(30*6e4,(sc.notice||0)*36e5) && ms<=now+14*864e5 && !(sc.off||[]).some(([a,b])=>ms<day(b,1)&&end>day(a,0))
    && !(sc.busy||[]).some(([id,at,mins])=>!(id===c.id&&at===ms) && at<end+gap && at+mins*6e4>ms-gap);
}
const mkPrevSessions = sessions;
sessions = function(c){
  const sc=c.real&&MK.sched[c.t], t=sc&&teacher(c.t); if(!sc||!t) return mkPrevSessions(c);
  const now=Date.now(), l=mkPrevSessions(c), have=new Set(l.map(s=>s.start.getTime()));
  for(const ms of mkSlots(c,t,sc,now)){ const key=c.id+"@"+ms; if(!have.has(ms)&&!CANCELLED[key]){ have.add(ms); l.push({key,start:new Date(ms),left:Math.max(0,c.cap-(BOOKED[key]||0))}) } }
  return l.filter(s=>mkAllowed(c,t,sc,s.start.getTime(),now)).sort((a,b)=>a.start-b.start);
};

/* ---------- the first page: four ways in ---------- */
function mkLearn(){
  const card=(h,t,to,b,tag="")=>`<article class="card stack tc"><h2 style="font-size:1.7rem">${h}</h2>${tag?`<p><span class="tag">${tag}</span></p>`:""}<p class="sub">${t}</p><div class="gap"></div><div><a class="b" href="${to}">${b}</a></div></article>`;
  return mkPage("learn",`<section class="band night"><div class="in"><div class="stack"><h1>Find the right teacher, anywhere</h1><p class="big sub">Independent teachers, schools and AI teachers in one place. You choose who teaches you.</p></div>
    <form class="row" role="search" onsubmit="event.preventDefault();MK.f={...MK_F,q:this.q.value.trim()};location.hash='#/find-teacher'"><label class="f" style="flex:1 1 260px;max-width:560px">What do you want to learn?<input name="q" type="search"></label><button class="b am" style="align-self:flex-end">Search</button></form></div></section>
  <section class="band sand tight"><div class="in"><div class="cards four">${card("Find a teacher","Independent people who set their own lessons, times and prices.","#/find-teacher","See teachers")}${card("Explore schools","Independent schools with their own teachers and courses.","#/find-school","See schools")}${card("Seastack AI School","Courses with AI teachers. They are computer programs, not people.","#/ai-school","See the AI School","Owned by Seastack")}${card("Teach with us","Keep your own way of teaching. You set the price and the timetable.","#/account","Start teaching")}</div></div></section>`);
}

/* ---------- find a teacher ---------- */
function mkTeachers(){
  const now=Date.now();
  return TEACHERS.filter(t=>t.real).map(t=>{
    const cl=CLASSES.filter(c=>c.real&&c.t===t.id), rv=reviewsFor(t.id).filter(r=>!r.demo), open=cl.flatMap(c=>sessions(c).filter(s=>s.left>0).map(s=>({c,s}))).sort((a,b)=>a.s.start-b.s.start), sc=MK.sched[t.id]||{}, all=(sc.given||0)+(sc.dropped||0);
    return {id:t.id, t, cl, open, next:open[0], nextAt:open[0]&&open[0].s.start.getTime(), price:cl.length?Math.min(...cl.map(c=>c.price)):null, free7:+(!!open[0]&&open[0].s.start-now<7*864e5), complete:+!!(t.intro&&t.headline&&(t.langs||[]).length&&cl.length),
      reviews:rv.length, avg:rv.length?rv.reduce((a,b)=>a+b.stars,0)/rv.length:0, checked:(t.quals||[]).some(q=>q.by==="site"), given:sc.given||0, keeps:+!(all>=10&&sc.dropped/all>.1), fresh:rv.length<5&&!!t.joined&&now-Date.parse(t.joined)<90*864e5};
  });
}
const MK_DAYS=["Sunday","Monday","Tuesday","Wednesday","Thursday","Friday","Saturday"], MK_SORT=[["best","Best match"],["price","Lowest price"],["soon","Free soonest"],["rating","Highest rating"],["lessons","Most lessons given here"]];
const mkUniq = l => [...new Set(l.filter(Boolean))].sort();
// one class has to fit the choices about the lesson (age, price, language, place, size and day), not two different classes
function mkClassFits(x,F){
  return c => (!F.subject||c.subject===F.subject)&&(!F.max||c.price<=+F.max)&&(!F.lang||c.lang===F.lang)&&(!F.age||(+F.age>=c.ages[0]&&+F.age<=c.ages[1]))&&(!F.kind||c.type===F.kind)&&(!F.place||c.mode===F.place)&&(!F.trial||c.trial)&&(F.day===""||x.open.some(o=>o.c.id===c.id&&zoned(o.s.start).d===+F.day));
}
function mkFind(){
  const F=MK.f, all=mkTeachers(), subs=mkUniq(all.flatMap(x=>x.cl.map(c=>c.subject))), langs=mkUniq(all.flatMap(x=>x.cl.map(c=>c.lang))), any=["subject","max","lang","age","kind","place","day"].some(k=>F[k]!=="")||F.trial;
  const list=mkSort(mkOrder(all.map(x=>({...x,fit:mkFit(F.q,[...x.cl.map(c=>c.title),...x.cl.map(c=>c.subject),...(x.t.subj||[])],[x.t.name,x.t.headline,x.t.intro,x.t.city,x.t.country,...(x.t.langs||[])].join(" "))}))
    .filter(x=>x.fit>0&&(!any||x.cl.some(mkClassFits(x,F)))&&(!F.soon||x.free7)&&(!F.qual||x.checked)), new Date().toISOString().slice(0,10)),F.sort);
  const sel=(k,t,o,first)=>`<label class="f">${t}<select onchange="MK.f.${k}=this.value;render()">${first?`<option value="">${first}</option>`:""}${o.map(x=>{ const [v,n]=Array.isArray(x)?x:[x,x]; return `<option value="${esc(v)}" ${String(v)===String(F[k])?"selected":""}>${esc(n)}</option>` }).join("")}</select></label>`, press=(k,t)=>`<button type="button" aria-pressed="${F[k]}" onclick="MK.f.${k}=!MK.f.${k};render()">${t}</button>`;
  const more=["lang","age","kind","place","day"].filter(k=>F[k]!=="").length+F.trial+F.soon+F.qual;
  return mkPage("find-teacher",`<section class="band night tight"><div class="in"><div class="stack"><h1>Find a teacher</h1><p class="big sub">Real people who teach their own way. Ask a question, or try a short lesson first.</p></div>
    <form class="finder" role="search" onsubmit="event.preventDefault()"><label class="f">What do you want to learn?<input data-k="q" type="search" value="${esc(F.q)}" oninput="MK.f.q=this.value;mkSoon()"></label>
    ${sel("subject","Subject",subs,"Any subject")}${sel("max","Highest price",[15,25,40,60,100].map(p=>[p,mkMoney(p)+" a lesson"]),"Any price")}</form>
    <div><button class="b sw s" aria-expanded="${!!MK.more}" onclick="MK.more=!MK.more;render()">${MK.more?"Fewer choices":"More choices"}${more?` (${more} on)`:""}</button></div>
    ${MK.more?`<div class="finder">${sel("lang","Taught in",langs,"Any language")}${sel("day","Day, on your clock",MK_DAYS.map((d,i)=>[i,d]),"Any day")}${sel("kind","Size",[["private","One to one"],["group","Small group"]],"Any size")}${sel("place","Place",[["online","Online"],["in_person","In person"]],"Online or in person")}<label class="f">Age of the student<input data-k="age" type="number" min="3" max="99" value="${esc(F.age)}" oninput="MK.f.age=this.value;mkSoon()"></label></div>
    <div class="picks">${press("trial","Offers a trial")}${press("soon","Free this week")}${press("qual","Checked qualification")}</div>`:""}</div></section>
  <section class="band sand tight"><div class="in"><div class="row" style="justify-content:space-between;align-items:flex-end"><p role="status"><b>${list.length} ${list.length===1?"teacher":"teachers"}</b></p><div class="row" style="align-items:flex-end"><a class="txt" href="#/how-order">How this order works</a>${sel("sort","Order by",MK_SORT)}</div></div>
    ${list.length?`<div class="cards">${list.map(mkCard).join("")}</div>`:`<div class="card stack"><h3>No teacher matches all of this</h3><p class="sub">Take away one choice, or use other words.</p><div><button class="b g" onclick="MK.f={...MK_F};render()">Clear all</button></div></div>`}</div></section>`);
}
const mkSoon = () => { clearTimeout(MK.t); MK.t=setTimeout(()=>{ if(["find-teacher","find-school"].includes(routeName())) render() },350) };
const mkPic = (t,s) => t.photo ? `<img class="pic" src="${esc(t.photo)}" width="${s}" height="${s}" alt="">` : `<span class="pic" style="width:${s}px;height:${s}px" aria-hidden="true">${esc((t.name||"?").trim()[0]||"?")}</span>`;
function mkCard(x){
  const t=x.t, p=x.price, tr=x.cl.find(c=>c.trial);
  return `<article class="card stack tc"><div class="row nowrap">${mkPic(t,64)}<div style="min-width:0"><h3>${esc(t.name)}</h3><p class="sub sm">${x.reviews?`★ ${x.avg.toFixed(1)} from ${x.reviews} ${x.reviews===1?"review":"reviews"}`:x.given?"No reviews yet":"New here, no reviews yet"}${x.given?` · ${x.given} ${x.given===1?"lesson":"lessons"} given`:""}${x.checked?" · Qualification checked":""}</p></div></div>
    <p>${esc(t.headline||t.intro||"").slice(0,140)}</p><p class="sub sm">${[[...new Set(x.cl.map(c=>c.subject))].join(", "),(t.langs||[]).length?"Speaks "+t.langs.join(", "):""].filter(Boolean).map(esc).join("<br>")}</p>
    <div class="gap"></div>${tr?`<p><span class="tag">${tr.trialPrice?`Trial ${tr.trial} minutes, ${mkMoney(tr.trialPrice)}`:`Free trial, ${tr.trial} minutes`}</span></p>`:""}
    <p class="sm">${x.next?`Next free: <b>${mkWhen(x.next.s.start)}</b>`:"No free time in the next two weeks"}</p>
    <div class="row" style="justify-content:space-between"><span>${p===null?"":`From <b>${mkMoney(p)}</b>`}</span><a class="b s" href="#/meet/${t.id}" aria-label="See ${esc(t.name)}">See teacher</a></div></article>`;
}
function mkOrderPage(){
  return mkPage("find-teacher",`<section class="band night tight"><div class="in"><div class="stack"><h1>How the order works</h1><p class="big sub">One written rule for every teacher. Nobody can buy a place.</p></div></div></section>
  <section class="band tight"><div class="in"><ol class="rule">${[["What you asked for","Teachers whose subject or class matches your words come first. Your choices of language, age, price, day and place leave out everyone who does not fit."],["Ready and reliable","Then teachers with a free time in the next 7 days and a complete profile. A teacher who cancels more than 1 in 10 lessons goes lower. We count this only after 10 lessons."],["Reviews, with care","Then the review average. Five neutral reviews are added to everyone, so one review cannot decide. A qualification we have checked, and lessons given here, add a little."],["A start for new teachers","New teachers take turns. Each day up to three of them get a small lift among teachers who fit your search equally well. No place is kept for anyone, and a better match always stays above."],["A fair turn","Teachers who are still equal change places every day."]].map(([a,b])=>`<li><div><h3>${a}</h3><p class="sub">${b}</p></div></li>`).join("")}</ol>
    <div class="card stack"><h3>What never changes the order</h3><p>Payment to us, the price of a lesson, a link to Seastack, country, age or gender. Seastack AI School is a school with AI teachers. It is never placed among human teachers.</p><p>You can also order the list by price, free time, rating or lessons given.</p></div><div><a class="b" href="#/find-teacher">Back to teachers</a></div></div></section>`);
}

/* ---------- schools ---------- */
function mkSchools(){
  const T=mkTeachers(); return A.schools.map(s=>{ const ts=T.filter(x=>x.t.school===s.id); return {id:s.id,s,ts,subs:mkUniq(ts.flatMap(x=>x.cl.map(c=>c.subject))),free7:+ts.some(x=>x.free7),complete:+!!(s.about&&s.country&&ts.length),reviews:0,avg:0} });
}
const mkPlace = s => [s.city,s.country].filter(Boolean).map(esc).join(", ");
function mkFindSchool(){
  const F=MK.sf, all=mkSchools(), subs=mkUniq(all.flatMap(x=>x.subs)), list=mkOrder(all.map(x=>({...x,fit:mkFit(F.q,[x.s.name,...x.subs],[x.s.about,x.s.city,x.s.country,x.s.school_type].join(" "))})).filter(x=>x.fit>0&&(!F.subject||x.subs.includes(F.subject))), new Date().toISOString().slice(0,10));
  return mkPage("find-school",`<section class="band night tight"><div class="in"><div class="stack"><h1>Explore schools</h1><p class="big sub">Independent schools. Each one chooses its own teachers, courses, prices and rules.</p></div>
    <form class="finder" role="search" onsubmit="event.preventDefault()"><label class="f">Name, subject or city<input data-k="sq" type="search" value="${esc(F.q)}" oninput="MK.sf.q=this.value;mkSoon()"></label><label class="f">Subject<select onchange="MK.sf.subject=this.value;render()"><option value="">Any subject</option>${subs.map(s=>`<option ${s===F.subject?"selected":""}>${esc(s)}</option>`).join("")}</select></label></form></div></section>
  <section class="band sand tight"><div class="in"><p role="status"><b>${list.length} ${list.length===1?"independent school":"independent schools"}</b></p>
    ${list.length?`<div class="cards">${list.map(x=>`<article class="card stack tc"><h3>${esc(x.s.name)}</h3><p class="sub sm">${[mkPlace(x.s),esc(x.s.school_type||"")].filter(Boolean).join(" · ")}</p><p>${esc((x.s.about||"").slice(0,160))}</p><p class="sub sm">${x.subs.map(esc).join(", ")}</p><div class="gap"></div><div class="row" style="justify-content:space-between"><span>${x.ts.length} ${x.ts.length===1?"teacher":"teachers"}</span><a class="b s" href="#/meet-school/${x.id}" aria-label="See ${esc(x.s.name)}">See school</a></div></article>`).join("")}</div>`:`<div class="card stack"><h3>${all.length?"No school matches this":"No independent school is listed yet"}</h3><p class="sub">${all.length?"Use other words, or clear the search.":"Schools appear here after we have looked at their documents."}</p>${all.length?`<div><button class="b g" onclick="MK.sf={q:'',subject:''};render()">Clear</button></div>`:""}</div>`}
    <div class="card stack"><div class="line2"><h3>Seastack AI School</h3><span class="tag">Owned by Seastack</span></div><p class="sub">Courses with AI teachers. They are computer programs, not people. It is shown apart from the independent schools, so its link to us cannot move it up.</p><div><a class="b g s" href="#/ai-school">See the AI School</a></div></div></div></section>`);
}
function mkMeetSchool(id){
  const x=mkSchools().find(y=>y.id===id); if(!x) return mkSay("School not found","This school is not listed any more.",`<a class="b" href="#/find-school">See schools</a>`);
  const s=x.s, p=MK.spage[id]||{}, web=/^https?:\/\//i.test(s.website||"")?s.website:"";
  return mkPage("find-school",`<section class="band night tight" style="--brand:${MK_BRAND[p.color]||MK_BRAND.purple};border-bottom:10px solid var(--brand)"><div class="in"><div class="stack"><h1 style="font-size:clamp(2rem,5vw,3.4rem)">${esc(s.name)}</h1>${p.line?`<p class="big">${esc(p.line)}</p>`:""}<p class="big sub">${[mkPlace(s),esc(s.school_type||""),s.founded_year?"Founded "+esc(String(s.founded_year)):""].filter(Boolean).join(" · ")}</p></div></div></section>
  <section class="band sand tight"><div class="in"><div class="card stack"><h3>About the school</h3><p style="white-space:pre-wrap;overflow-wrap:anywhere">${esc(s.about||"The school has not written about itself yet.")}</p><p class="sub sm">Documents reviewed by SeastackSchool. This is not an accreditation. The school sets its own courses, prices and rules.</p>${web?`<div><a class="txt" href="${esc(web)}" target="_blank" rel="noopener noreferrer nofollow">Website of the school</a></div>`:""}</div>
    ${(p.courses||[]).length?`<h2 style="font-size:1.8rem">Courses</h2><div class="cards">${p.courses.map(c=>`<article class="card stack"><h3>${esc(c.name)}</h3><p class="sub" style="white-space:pre-wrap;overflow-wrap:anywhere">${esc(c.about)}</p></article>`).join("")}</div>`:""}
    ${Object.keys(p.rules||{}).length?`<div class="card stack"><h3>The rules of this school</h3>${MK_RULES.filter(([k])=>p.rules[k]).map(([k,t])=>`<div><b>${t}</b><p style="white-space:pre-wrap;overflow-wrap:anywhere">${esc(p.rules[k])}</p></div>`).join("")}<p class="sub sm">Written by the school. The 24-hour refund rule of SeastackSchool also applies.</p></div>`:""}
    <h2 style="font-size:1.8rem">Teachers</h2>${x.ts.length?`<div class="cards">${mkOrder(x.ts.map(t=>({...t,fit:1})),new Date().toISOString().slice(0,10)).map(mkCard).join("")}</div>`:`<p class="sub">No teacher is listed yet.</p>`}</div></section>`);
}

/* ---------- the school's own office ---------- */
const MK_BRAND={purple:"#7050cb",blue:"#1f5fae",green:"#2b6340",red:"#b3261e",orange:"#b85c00",black:"#15102f"}, MK_RULES=[["booking","Booking and cancelling"],["work","Homework and tests"],["results","Results and certificates"],["safety","Safety and behaviour"]];
// the school this account acts for: its own, or one it manages (the database decides)
const mkSchool = () => (MK.st&&MK.st.school)||(A.school?{id:A.school.id,name:A.school.name,owner:true}:null);
async function mkJoin(){ const c=(MK.d.mcode||"").trim(); if(!c) return toast("Type the code first"); const r=await mkDo("school_manager_join",{p_code:c}); if(r){ MK.d.mcode=""; MK.office=null; await mkLoad(); toast("You now help manage "+((r&&r.school)||"the school")); location.hash="#/my-school" } }
async function mkInvite(){ const r=await sb.rpc("school_manager_invite"); if(r.error) return toast(r.error.message); MK.invite=r.data; MK.office.invites=(MK.office.invites||0)+1; render() }
async function mkManagerOut(id,mine){ if(await mkDo("school_manager_remove",{p_user:id},mine?"You no longer manage this school":"Manager removed")){ MK.office=null; MK.invite=""; if(mine){ await mkLoad(); location.hash="#/learn" } else render() } }
async function mkInvitesOff(){ if(await mkDo("school_invites_cancel",{},"Open invitations withdrawn")){ MK.invite=""; MK.office.invites=0; render() } }
async function mkOfficeLoad(){ MK.office={}; const r=await sb.rpc("school_office"), p=MK.spage[mkSchool().id]||{}; MK.office=r.data?{...r.data,p:{line:p.line||"",color:p.color||"purple",courses:(p.courses||[]).map(c=>({...c})),rules:{...(p.rules||{})}}}:{err:(r.error&&r.error.message)||"This school account is not open."}; if(routeName()==="my-school") render() }
function mkOffice(){
  const S=mkSchool(); if(!S) return mkSay("This page is for schools","Sign in with a school account to manage your school. If a school gave you a manager's code, type it here.",A.user?`<div class="row" style="align-items:flex-end;justify-content:center"><label class="f sm">Manager's code${mkIn("mcode","","input",'maxlength="20" autocomplete="off"')}</label><button class="b" onclick="mkJoin()">Join the school</button></div>`:`<a class="b" href="#/account">Go to your account</a>`);
  if(!MK.office) mkOfficeLoad(); const o=MK.office; if(o.err) return mkSay("Your school could not be opened",esc(o.err)); if(!o.p) return mkPage("my-school",`<section class="band"><div class="in"><p>Loading…</p></div></section>`);
  const n=(v,a,b)=>`${v} ${v===1?a:b}`, t=MK.otab||"today", own=!o.school||o.school.owner, mg=o.managers||[], tabs=[["today","Timetable"],["teachers",`Teachers (${o.teachers.length})`],["students",`Students (${o.students.length})`],["page","School page"],["managers",`Managers (${mg.length})`]], P=o.p, table=(h,rows)=>`<div class="scroll"><table class="sheet"><thead><tr>${h.map(x=>`<th scope="col">${x}</th>`).join("")}</tr></thead><tbody>${rows.map(r=>`<tr>${r.map(c=>`<td>${c}</td>`).join("")}</tr>`).join("")}</tbody></table></div>`;
  const body=t==="today"?(o.week.length?table(["When","Class","Teacher","Students"],o.week.map(l=>[mkWhen(new Date(l.at)),esc(l.title),esc(l.teacher),l.students])):`<p class="sub">No lesson is booked in the next 14 days.</p>`)
    :t==="teachers"?(o.teachers.length?table(["Teacher","Classes","Open hours a week","Lessons given","Next 14 days","Cancelled by the teacher","Work to mark"],o.teachers.map(x=>[`<b>${esc(x.name)}</b>${x.status==="approved"?"":` <span class="tag am">${x.status==="suspended"?"Suspended":"Waiting"}</span>`}`,x.classes,Math.round(x.open_hours*10)/10,x.given,x.next_14_days,x.dropped,x.to_mark])):`<p class="sub">No teacher has joined yet.</p>`)+(own?`<p class="sub">Invite, approve or remove teachers, and change classes and prices, in <a class="txt" href="#/myschool">School settings</a>.</p>`:`<p class="sub">Only the school account itself can approve or remove teachers.</p>`)
    :t==="students"?(o.students.length?table(["Student","Teacher","Lessons","Missed","Goals reached","Work marked","Next lesson",""],o.students.map(x=>[`<b>${esc(x.student)}</b>`,esc(x.teacher_name),x.lessons,x.missed,x.goals?`${x.reached} of ${x.goals}`:"None set",x.marked,x.next_at?mkWhen(new Date(x.next_at)):"None",own?`<a class="b g s" href="#/room/${mkPath(x)}" aria-label="Open the room of ${esc(x.student)}">Open</a>`:""])):`<p class="sub">No student has booked with your teachers yet.</p>`)+`<p class="sub sm">${own?"You can read homework and shared notes. A teacher's private notes stay private.":"A manager sees these numbers. Only the school account itself opens a student's homework and notes."}</p>`
    :t==="managers"?`<div class="card stack"><h3>Who manages this school</h3><p class="sub">A manager sees the timetable, the teachers and the students' numbers, and can change the school page. Only the school account itself approves or removes teachers, checks qualifications, reads messages, and adds or removes managers.</p>
        <ul class="plain"><li class="line2"><span><b>${esc(S.name||"The school account")}</b><br><span class="sub sm">School account, owner</span></span></li>${mg.map(m=>`<li class="line2"><span><b>${esc(m.name)}</b><br><span class="sub sm">Manager since ${mkDay(String(m.since).slice(0,10))}</span></span>${own?`<button class="b g s" onclick="mkManagerOut('${m.id}')">Remove</button>`:m.id===A.user.id?`<button class="b g s" onclick="mkManagerOut('${m.id}',true)">Stop managing this school</button>`:""}</li>`).join("")}</ul></div>
      ${own?`<div class="card stack"><h3>Add a manager</h3><p class="sub">Make a code and give it to the person yourself. They sign in to their own account, open seastackschool.com/#/my-school and type the code. A code works once, for 7 days.</p>${MK.invite?`<p class="big" style="letter-spacing:.12em;user-select:all"><b>${esc(MK.invite.replace(/(.{4})(?=.)/g,"$1 "))}</b></p><p class="sub sm">This code is shown only now. Write it down or send it before you leave this page.</p>`:""}<div class="row"><button class="b" onclick="mkInvite()" ${mg.length+(o.invites||0)>=10?"disabled":""}>Make a manager's code</button>${o.invites?`<button class="b g" onclick="mkInvitesOff()">Withdraw open codes (${o.invites})</button>`:""}</div></div>`:""}`
    :`<div class="card stack"><h3>How your school looks</h3><label class="f">One line about your school<input data-k="sline" maxlength="160" value="${esc(P.line)}" oninput="MK.office.p.line=this.value"></label><div><b>Your colour</b><div class="inks" role="group" aria-label="Your colour">${Object.keys(MK_BRAND).map(k=>`<button type="button" aria-pressed="${P.color===k}" aria-label="${k}" style="--c:${MK_BRAND[k]}" onclick="MK.office.p.color='${k}';render()"></button>`).join("")}</div></div></div>
      <div class="card stack"><h3>Courses</h3><p class="sub">Your own programme, in your own words. Classes with times and prices stay with your teachers.</p>${P.courses.map((c,i)=>`<div class="stack dayrow" style="display:flex"><label class="f">Course name<input data-k="scn${i}" maxlength="120" value="${esc(c.name)}" oninput="MK.office.p.courses[${i}].name=this.value"></label><label class="f">About this course<textarea data-k="sca${i}" rows="3" maxlength="800" oninput="MK.office.p.courses[${i}].about=this.value">${esc(c.about||"")}</textarea></label><div><button class="b g s" onclick="MK.office.p.courses.splice(${i},1);render()">Remove this course</button></div></div>`).join("")}${P.courses.length<20?`<div><button class="b g" onclick="MK.office.p.courses.push({name:'',about:''});render()">Add a course</button></div>`:""}</div>
      <div class="card stack"><h3>Your rules</h3><p class="sub">You decide how your school works. Leave a box empty if you have no rule.</p>${MK_RULES.map(([k,h])=>`<label class="f">${h}<textarea data-k="sr${k}" rows="3" maxlength="1500" oninput="MK.office.p.rules['${k}']=this.value">${esc(P.rules[k]||"")}</textarea></label>`).join("")}</div>
      <div class="row"><button class="b" onclick="mkPageSave()">Save the school page</button><a class="b g" href="#/meet-school/${S.id}">See the school page</a></div>`;
  return mkPage("my-school",`<section class="band night tight"><div class="in"><div class="stack"><h1>${esc(S.name||"My school")}</h1><p class="big sub">${n(o.teachers.length,"teacher","teachers")}, ${n(o.students.length,"student","students")}, ${n(o.week.length,"lesson","lessons")} in the next 14 days</p></div></div></section>
  <div class="tabs2"><div role="tablist">${tabs.map(([k,h])=>`<button role="tab" aria-selected="${t===k}" onclick="MK.otab='${k}';render()">${h}</button>`).join("")}</div></div><section class="band sand tight"><div class="in">${body}</div></section>`);
}
async function mkPageSave(){ if(MK.office.p.courses.some(c=>!c.name.trim())) return toast("Give every course a name, or remove it"); if(await mkDo("school_page_save",{p:MK.office.p},"School page saved")){ const t=MK.otab; MK.office=null; await mkLoad(); MK.otab=t } }

/* ---------- lesson files: the teacher's private library, shared class by class ----------
   Stored privately. Only PDF and pictures, 10 MB each. A family opens a file only while it has a booked lesson in a class the file is shared with. */
const MK_FTYPES = {"application/pdf":"PDF","image/jpeg":"Picture","image/png":"Picture","image/webp":"Picture"}, mkSize = b => b<1048576?Math.max(1,Math.round(b/1024))+" KB":(b/1048576).toFixed(1)+" MB";
// the first bytes must be what the type says: a renamed program is refused before it is sent
async function mkFileReal(f){ const b=new Uint8Array(await f.slice(0,12).arrayBuffer()), s=String.fromCharCode(...b); return f.type==="application/pdf"?s.startsWith("%PDF"):f.type==="image/jpeg"?b[0]===0xFF&&b[1]===0xD8&&b[2]===0xFF:f.type==="image/png"?s.startsWith("\x89PNG"):f.type==="image/webp"?s.startsWith("RIFF")&&s.slice(8,12)==="WEBP":false }
async function mkFilesLoad(){ const T=!!A.teacher; MK.files={T}; const r=await sb.rpc(T?"lesson_files_mine":"lesson_files_for_me"); if(T!==!!A.teacher) return; MK.files=r.error?{T,err:r.error.message}:T?{...r.data,T}:{T,list:r.data||[]};
  if(T&&r.data&&r.data.stray&&r.data.stray.length) sb.storage.from("lesson-files").remove(r.data.stray);      // files that were sent but never recorded
  if(MK.st&&MK.st.boss){ const s=await sb.rpc("lesson_files_staff"); MK.fstaff=s.error?null:s.data }
  if(routeName()==="files") render() }
const MK_SCAN = {waiting:"Waiting for the safety check",checked:"Passed the safety check",blocked:"Not accepted"};
async function mkFileCheck(id,quiet){ const r=await sb.functions.invoke("file-check",{body:{file:id}}), d=r.data; if(r.error||!d||!d.ok){ if(!quiet) toast("The safety check could not run. Try again in a minute."); return mkFilesLoad() } toast(d.result==="checked"?"The file passed the safety check. You can share it now.":d.note||"This file was not accepted."); mkFilesLoad() }
async function mkFileReport(id){ const d=MK.d, t=(d.freptext||"").trim(); if(t.length<10) return toast("Describe the problem in a sentence"); if(await mkDo("lesson_file_report",{p_file:id,p_reason:d.frepwhy||"copyright",p_detail:t},"Thank you. Our staff will look at this report.")){ MK.frep=null; d.freptext="" } render() }
async function mkFileDecide(id,block){ const t=(MK.d.fdecide||"").trim(); if(t.length<3) return toast("Write the reason for the decision"); if(await mkDo("lesson_file_report_close",{p_id:id,p_block:block,p_reason:t},block?"File blocked and report closed":"Report closed")){ MK.d.fdecide=""; mkFilesLoad() } }
async function mkFileLimits(){ const d=MK.d, l=MK.fstaff.limits, t=(d.flreason||"").trim(); if(t.length<3) return toast("Write the reason for the change"); if(await mkDo("lesson_limits_save",{p_file_mb:+(d.flfile||l.file_bytes/1048576),p_files:+(d.flfiles||l.files),p_teacher_mb:+(d.flteacher||l.teacher_bytes/1048576),p_link_seconds:+(d.fllink||l.link_seconds),p_reason:t},"Limits saved")){ d.flreason=""; mkFilesLoad() } }
function mkFilesStaff(){ const s=MK.fstaff; if(!s) return ""; const l=s.limits, open=s.reports.filter(r=>r.status==="open");
  return `<div class="card stack"><h3>Staff: storage and reports</h3><p class="sub sm">Staff cannot open teachers' files. ${s.files} files from ${s.teachers} teachers use ${mkSize(s.bytes)}. In storage: ${s.stored_objects} objects, ${mkSize(s.stored_bytes)}. Waiting for the check: ${s.waiting}. Not accepted: ${s.blocked}. Opened by students in 30 days: ${s.opens_30d}.</p>
    ${s.top.length?`<p class="sub sm"><b>Largest libraries:</b> ${s.top.slice(0,5).map(t=>esc(t.teacher)+" "+mkSize(t.bytes)+" ("+t.files+")").join("; ")}</p>`:""}
    <h3>Reports (${open.length} open)</h3>${open.length?open.map(r=>`<div class="stack" style="gap:6px;padding:10px 0;border-top:1px solid rgba(23,18,58,.1)"><p class="sm"><b>${esc(r.file)}</b> from ${esc(r.teacher||"")}. Reason: ${esc(r.reason)}. ${new Date(r.at).toLocaleDateString("en-CA",{dateStyle:"medium"})}</p><p class="sm">${esc(r.detail)}</p></div>`).join("")+`<label class="f">Reason for the decision${mkIn("fdecide","","input",'maxlength="300"')}</label><div class="row">${open.map(r=>`<button class="b s" onclick="mkFileDecide(${r.id},true)">Block "${esc(r.file)}"</button><button class="b g s" onclick="mkFileDecide(${r.id},false)">Close, keep the file</button>`).join("")}</div>`:'<p class="sub sm">No open reports.</p>'}
    ${s.boss?`<h3>Limits</h3><div class="row"><label class="f sm">MB a file${mkIn("flfile",String(l.file_bytes/1048576),"input",'type="number" min="0.1" max="50" step="0.1" style="max-width:110px"')}</label><label class="f sm">Files a teacher${mkIn("flfiles",String(l.files),"input",'type="number" min="1" max="5000" style="max-width:110px"')}</label><label class="f sm">MB a teacher${mkIn("flteacher",String(l.teacher_bytes/1048576),"input",'type="number" min="1" max="10240" style="max-width:120px"')}</label><label class="f sm">Link lasts (seconds)${mkIn("fllink",String(l.link_seconds),"input",'type="number" min="30" max="900" style="max-width:120px"')}</label></div><p class="sub sm">Now: ${l.file_bytes/1048576} MB a file, ${l.files} files and ${l.teacher_bytes/1048576} MB a teacher, links last ${l.link_seconds} seconds.</p><label class="f">Reason${mkIn("flreason","","input",'maxlength="300"')}</label><div><button class="b s" onclick="mkFileLimits()">Save limits</button></div>`:""}</div>` }
async function mkFileUp(){
  const el=$("#mkfile"), f=el&&el.files[0], L=MK.files; if(!f) return toast("Choose a file first");
  if(!MK_FTYPES[f.type]) return toast("Upload a PDF, JPG, PNG or WEBP file"); if(f.size>L.max_file) return toast("That file is larger than "+mkSize(L.max_file)); if(!f.size) return toast("That file is empty");
  if(L.files.length>=L.max_files||L.used+f.size>L.max_bytes) return toast("Your library is full. Remove a file first.");
  if(!(await mkFileReal(f))) return toast("This file is not what its name says. It was not uploaded.");
  MK.fbusy=true; render(); const path=A.user.id+"/"+Date.now()+"-"+f.name.replace(/[^A-Za-z0-9._-]/g,"_").slice(-80), st=sb.storage.from("lesson-files"), up=await st.upload(path,f,{contentType:f.type});
  if(up.error){ MK.fbusy=false; toast(up.error.message); return render() }
  const r=await sb.rpc("lesson_file_add",{p_path:path,p_name:(MK.d.fname||"").trim()||f.name.replace(/\.[A-Za-z0-9]+$/,""),p_folder:(MK.d.ffolder||"").trim()});
  MK.fbusy=false; if(r.error){ await st.remove([path]); toast(r.error.message); return render() } MK.d.fname=""; toast("File added. It is being checked."); await mkFilesLoad(); mkFileCheck(r.data,true);
}
async function mkFileOpen(id){ const w=window.open("about:blank","_blank"), o=await sb.rpc("lesson_file_open",{p_file:id}), r=o.error?o:await sb.storage.from("lesson-files").createSignedUrl(o.data.path,o.data.seconds); if(r.error||!r.data){ if(w) w.close(); return toast("This file is not open to you") } if(w){ w.opener=null; w.location=r.data.signedUrl } else location.href=r.data.signedUrl }
async function mkFileShare(id,cls,on){ if(await mkDo("lesson_file_share",{p_file:id,p_class:cls,p_on:on},on?"Shared with this class":"No longer shared with this class")){ const f=MK.files.files.find(x=>x.id===id); f.classes=on?[...f.classes,cls]:f.classes.filter(c=>c!==cls) } render() }
async function mkFileGone(id){ const r=await sb.rpc("lesson_file_remove",{p_file:id}); if(r.error) return toast(r.error.message); await sb.storage.from("lesson-files").remove([r.data]); MK.fdel=null; toast("File removed"); mkFilesLoad() }
function mkFiles(){
  if(!A.user) return mkSay("Sign in first","Lesson files are in your account.",`<a class="b" href="#/account">Sign in</a>`);
  const T=!!A.teacher; if(!MK.files||MK.files.T!==T) mkFilesLoad(); const L=MK.files, head=(h,p)=>`<section class="band night tight"><div class="in"><div class="stack"><h1>${h}</h1><p class="big sub">${p}</p></div></div></section>`;
  if(!T) return mkPage("files",head("Files from my teachers","Worksheets and notes your teachers shared with your classes.")+`<section class="band sand tight"><div class="in">${L.err?`<p class="note">${esc(L.err)}</p>`:!L.list?"<p>Loading…</p>":L.list.length?`<div class="card stack">${L.list.map(f=>`<div class="line2"><div><b>${esc(f.name)}</b><p class="sub sm">${esc(f.class)}, from ${esc(f.teacher)}. ${MK_FTYPES[f.mime]}, ${mkSize(f.size)}</p></div><div class="row"><button class="b g s" onclick="mkFileOpen('${f.id}')">Open</button><button class="b g s" onclick="MK.frep=MK.frep==='${f.id}'?null:'${f.id}';render()">Report</button></div></div>${MK.frep===f.id?`<div class="stack" style="gap:8px"><label class="f sm">What is wrong?<select data-k="frepwhy" onchange="MK.d.frepwhy=this.value"><option value="copyright" ${(MK.d.frepwhy||"copyright")==="copyright"?"selected":""}>It copies someone's work without permission</option><option value="unsafe" ${MK.d.frepwhy==="unsafe"?"selected":""}>It is not safe or not suitable</option><option value="other" ${MK.d.frepwhy==="other"?"selected":""}>Something else</option></select></label><label class="f sm">Tell us more${mkIn("freptext","One or two sentences","input",'maxlength="1000"')}</label><div><button class="b s" onclick="mkFileReport('${f.id}')">Send report</button></div></div>`:""}`).join("")}</div>`:`<div class="card stack"><h3>No files yet</h3><p class="sub">When a teacher shares a file with a class you have booked, it appears here.</p></div>`}${mkFilesStaff()}</div></section>`);
  if(L.err) return mkPage("files",head("Lesson files","Your own teaching materials.")+`<section class="band sand tight"><div class="in"><p class="note">${esc(L.err)}</p></div></section>`);
  if(!L.files) return mkPage("files",head("Lesson files","Your own teaching materials.")+`<section class="band sand tight"><div class="in"><p>Loading…</p></div></section>`);
  const folders=[...new Set(L.files.map(f=>f.folder))].sort();
  return mkPage("files",head("Lesson files","Keep your worksheets and notes here, and use them again with any class. You choose who sees each file.")+`<section class="band sand tight"><div class="in">
    <div class="card stack"><h3>Add a file</h3><p class="sub sm">PDF, JPG, PNG or WEBP, up to ${mkSize(L.max_file)}. A new file is checked first, and it stays private until you share it. Used: ${mkSize(L.used)} of ${mkSize(L.max_bytes)}, ${L.files.length} of ${L.max_files} files.</p>
      <label class="f">File<input type="file" id="mkfile" accept="application/pdf,image/jpeg,image/png,image/webp"></label><label class="f">Name students will see${mkIn("fname","For example: Fractions worksheet 1","input",'maxlength="120"')}</label><label class="f">Folder (optional)${mkIn("ffolder","For example: Week 1","input",'maxlength="60" list="mkfolders"')}</label><datalist id="mkfolders">${folders.filter(Boolean).map(x=>`<option value="${esc(x)}">`).join("")}</datalist>
      <div><button class="b s" onclick="mkFileUp()" ${MK.fbusy?"disabled":""}>${MK.fbusy?"Uploading…":"Add file"}</button></div></div>
    ${L.files.length?folders.map(fo=>`<div class="card stack"><h3>${esc(fo||"No folder")}</h3>${L.files.filter(f=>f.folder===fo).map(f=>`<div class="stack" style="gap:6px;padding:10px 0;border-top:1px solid rgba(23,18,58,.1)"><div class="line2"><div><b>${esc(f.name)}</b><p class="sub sm">${MK_FTYPES[f.mime]}, ${mkSize(f.size)}. ${f.classes.length?"Shared with "+f.classes.length+(f.classes.length===1?" class":" classes"):"Private: only you see it"}. ${f.opens?"Opened by students "+f.opens+(f.opens===1?" time":" times")+".":""} <span class="tag ${f.scan==="checked"?"":"am"}">${MK_SCAN[f.scan]}</span>${f.scan==="blocked"&&f.scan_note?" "+esc(f.scan_note):""}</p></div><div class="row"><button class="b g s" onclick="mkFileOpen('${f.id}')">Open</button>${f.scan==="waiting"?`<button class="b g s" onclick="mkFileCheck('${f.id}')">Check now</button>`:""}${MK.fdel===f.id?`<button class="b s" onclick="mkFileGone('${f.id}')">Yes, remove</button><button class="b g s" onclick="MK.fdel=null;render()">Keep</button>`:`<button class="b g s" onclick="MK.fdel='${f.id}';render()">Remove</button>`}</div></div>
      ${f.scan!=="checked"?`<p class="sub sm">${f.scan==="blocked"?"This file cannot be shared. Remove it and add a safe copy.":"You can share this file after it passes the safety check."}</p>`:L.classes.length?`<div class="row" role="group" aria-label="Share ${esc(f.name)} with">${L.classes.map(c=>`<label class="sm" style="display:inline-flex;gap:6px;align-items:center"><input type="checkbox" ${f.classes.includes(c.id)?"checked":""} onchange="mkFileShare('${f.id}','${c.id}',this.checked)">${esc(c.title)}</label>`).join("")}</div>`:`<p class="sub sm">Add a class first, then you can share this file with it.</p>`}</div>`).join("")}</div>`).join(""):`<div class="card stack"><h3>No files yet</h3><p class="sub">Add your first worksheet above.</p></div>`}
    <p class="sub sm">Students open a shared file only while they have a booked lesson in that class. Each link works for a short time, and every opening is recorded. SeastackSchool staff cannot open your files. The safety check looks for hidden programs and scripts; it is not a virus scanner.</p>${mkFilesStaff()}</div></section>`);
}

/* ---------- staff: tuition of each Seastack AI School course (hidden; nothing here is shown to the public or charged) ---------- */
const MK_PSTEPS = ["draft","research","commercial","compliance","owner","published"], MK_PNAMES = {draft:"Draft",research:"Market research",commercial:"Commercial review",compliance:"Compliance review",owner:"Owner approval",published:"Published"};
async function mkTuitionLoad(){ MK.tu={}; const r=await sb.rpc("pricing_load"); MK.tu=r.error?{err:r.error.message}:r.data; if(routeName()==="tuition") render() }
async function mkTuSave(code){ const d=MK.d, reason=(d.tureason||"").trim(); if(reason.length<3) return toast("Write the reason for the change"); if(!(+d.turegular>=0)||d.turegular==="") return toast("Enter the regular tuition");
  const r=await sb.rpc("pricing_price_save",{p_code:code,p_region:(d.turegion||"CA").toUpperCase(),p_currency:(d.tucur||"CAD").toUpperCase(),p_regular:+d.turegular,p_intro:d.tuintro===""||d.tuintro==null?null:+d.tuintro,p_promo_percent:+d.tupromo||0,p_promo_until:d.tuuntil||null,p_reason:reason});
  if(r.error) return toast(r.error.message); toast("Saved as a draft"); d.tureason=""; mkTuitionLoad() }
async function mkTuStep(code,region,to){ const reason=(MK.d.tureason||"").trim(); if(reason.length<3) return toast("Write the reason for this step"); if(await mkDo("pricing_step",{p_code:code,p_region:region,p_to:to,p_reason:reason},to==="draft"?"Back to draft":"Moved to: "+MK_PNAMES[to])){ MK.d.tureason=""; mkTuitionLoad() } }
function mkTuPick(code,region){ const c=MK.tu.courses.find(x=>x.code===code), p=c.prices.find(x=>x.region===region)||{}; Object.assign(MK.d,{tucode:code,turegion:region||"CA",tucur:p.currency||"CAD",turegular:p.regular??"",tuintro:p.intro??"",tupromo:p.promo_percent||0,tuuntil:p.promo_until||"",tureason:""}); render(); window.scrollTo(0,0) }
function mkTuition(){
  if(!MK.tu) mkTuitionLoad(); const L=MK.tu, head=`<section class="band night tight"><div class="in"><div class="stack"><h1>Tuition</h1><p class="big sub">Seastack AI School courses only. Staff see this page. No price here is public, and payment is closed.</p></div></div></section>`;
  if(L.err||!L.courses) return mkPage("tuition",head+`<section class="band sand tight"><div class="in"><p class="${L.err?"note":""}">${L.err?esc(L.err):"Loading…"}</p></div></section>`);
  const lim=L.limits[0]||{}, cur=MK.d.tucode&&L.courses.find(c=>c.code===MK.d.tucode), cp=cur&&cur.prices.find(p=>p.region===MK.d.turegion), money=p=>p?`${p.currency} ${(+p.regular).toLocaleString("en-CA")}${p.intro!=null?" (intro "+(+p.intro).toLocaleString("en-CA")+")":""}`:"No price yet", n=cp?MK_PSTEPS.indexOf(cp.status):-1, next=MK_PSTEPS[n+1];
  return mkPage("tuition",head+`<section class="band sand tight"><div class="in">
    <div class="card stack"><h3>Our limits (${esc(lim.jurisdiction||"")})</h3><p class="sub sm">Threshold as we understand it: ${lim.ref_hours} hours and ${esc(lim.currency||"")} ${(+lim.ref_tuition).toLocaleString("en-CA")}. Our own limit: <b>${lim.max_hours} hours</b> and <b>${esc(lim.currency||"")} ${(+lim.max_tuition).toLocaleString("en-CA")}</b>. ${lim.verified?"Confirmed by a lawyer.":"<b>Not yet confirmed by a lawyer.</b>"}</p></div>
    ${cur?`<div class="card stack"><h3>${esc(cur.code)}: ${esc(cur.title)}</h3><p class="sub sm">${cur.lessons} lessons, ${cur.hours} hours${cur.bundle_of.length?", bundle of "+esc(cur.bundle_of.join(", ")):""}. Stage: ${esc(cur.stage)}. Compliance: ${esc(cur.regulatory.replace("_"," "))}. ${cp?"Now: <b>"+MK_PNAMES[cp.status]+"</b>":"No price for this region yet"}</p>
      ${cp&&cp.problems.length?`<p class="note"><b>Cannot be approved yet:</b> ${cp.problems.map(esc).join(" ")}</p>`:""}${cp&&cp.warnings.length?`<p class="sub sm"><b>Note:</b> ${cp.warnings.map(esc).join(" ")}</p>`:""}
      <div class="row"><label class="f sm">Region${mkIn("turegion","CA","input",'maxlength="2" style="max-width:90px"')}</label><label class="f sm">Currency${mkIn("tucur","CAD","input",'maxlength="3" style="max-width:100px"')}</label><label class="f sm">Regular tuition${mkIn("turegular","","input",'type="number" min="0" step="1" style="max-width:140px"')}</label><label class="f sm">Introductory tuition${mkIn("tuintro","","input",'type="number" min="0" step="1" style="max-width:140px"')}</label><label class="f sm">Discount %${mkIn("tupromo","0","input",'type="number" min="0" max="90" style="max-width:100px"')}</label><label class="f sm">Discount until${mkIn("tuuntil","","input",'type="date"')}</label></div>
      <label class="f">Reason (kept in the history)${mkIn("tureason","For example: market study of 13 December","input",'maxlength="300"')}</label>
      <div class="row"><button class="b s" onclick="mkTuSave('${cur.code}')">Save price as draft</button>${cp&&next&&(L.boss||!["owner","published"].includes(next))?`<button class="b am s" onclick="mkTuStep('${cur.code}','${cp.region}','${next}')">Move to: ${MK_PNAMES[next]}</button>`:""}${cp&&next&&!L.boss&&["owner","published"].includes(next)?`<span class="sub sm">Only the admin boss can take the next step.</span>`:""}${cp&&n>0?`<button class="b g s" onclick="mkTuStep('${cur.code}','${cp.region}','draft')">Back to draft</button>`:""}<button class="b g s" onclick="MK.d.tucode='';render()">Close</button></div>
      <p class="sub sm">Changing the amounts always starts again at Draft. A student who has enrolled keeps the price agreed at that time.</p></div>`:""}
    <div class="card stack"><h3>All courses (${L.courses.filter(c=>!c.bundle_of.length).length}) and learning paths (${L.courses.filter(c=>c.bundle_of.length).length})</h3><div style="overflow-x:auto"><table class="tb"><thead><tr><th>Code</th><th>Course</th><th>Level</th><th>Hours</th><th>Stage</th><th>Prices</th><th></th></tr></thead><tbody>${L.courses.map(c=>`<tr><td><b>${esc(c.code)}</b></td><td>${esc(c.title)}${c.teacher?`<br><span class="sub sm">${esc(c.teacher)}</span>`:""}</td><td>${esc(c.level)}</td><td>${c.hours}</td><td>${esc(c.stage)}</td><td>${c.prices.length?c.prices.map(p=>`${esc(p.region)}: ${money(p)} <span class="tag ${p.status==="published"?"":"am"}">${MK_PNAMES[p.status]}</span>${p.problems.length?' <span class="tag am">blocked</span>':""}`).join("<br>"):'<span class="sub sm">No price yet</span>'}</td><td><button class="b g s" onclick="mkTuPick('${c.code}','${c.prices[0]?c.prices[0].region:"CA"}')">Open</button></td></tr>`).join("")}</tbody></table></div></div>
    <div class="card stack"><h3>History</h3>${L.history.length?L.history.slice(0,40).map(h=>`<p class="sm"><b>${new Date(h.at).toLocaleString("en-CA",{dateStyle:"medium",timeStyle:"short"})}</b> ${esc(h.course||"")} ${esc(({price_change:"price changed",price_step:"step",course_details:"course details",price_limit:"limit changed"})[h.action]||h.action)}${h.detail&&h.detail.from?": "+esc(h.detail.from)+" to "+esc(h.detail.to):""}${h.detail&&h.detail.after&&h.detail.after.regular!=null?": "+(h.detail.before&&h.detail.before.regular!=null?esc(h.detail.before.currency+" "+h.detail.before.regular)+" to ":"")+esc(h.detail.after.currency+" "+h.detail.after.regular):""}. By ${esc(h.who||"")}. <span class="sub">${esc(h.reason||"")}</span></p>`).join(""):'<p class="sub">No changes yet.</p>'}</div></div></section>`);
}

/* ---------- the teacher's own hours ---------- */
const mkClock = m => `${String(Math.floor(m/60)).padStart(2,"0")}:${String(m%60).padStart(2,"0")}`, mkMin = v => v==="24:00"?1440:(+v.slice(0,2))*60+(+v.slice(3,5));
async function mkHoursLoad(){ MK.hours={}; const r=await sb.rpc("my_schedule"); MK.hours=r.data?{...r.data,cls:(r.data.classes||[]).filter(c=>c.on).map(c=>c.id)}:{err:(r.error&&r.error.message)||"Only a teacher has hours."}; if(routeName()==="my-hours") render() }
function mkHours(){
  if(!A.teacher) return mkSay("This page is for teachers","Sign in with a teacher account to set your hours.",`<a class="b" href="#/account">Go to your account</a>`);
  if(!MK.hours) mkHoursLoad(); const h=MK.hours; if(h.err) return mkSay("Your hours could not be opened",esc(h.err)); if(!h.hours) return mkPage("my-hours",`<section class="band"><div class="in"><p>Loading…</p></div></section>`);
  const times=(from,v,end)=>{ const o=[]; for(let m=from;m<=(end?1440:1410);m+=30) o.push(m); if(!o.includes(v)) o.push(v); return o.sort((a,b)=>a-b).map(m=>`<option value="${m}" ${m===v?"selected":""}>${mkClock(m)}</option>`).join("") };
  const day=d=>{ const l=h.hours.map((x,i)=>[x,i]).filter(([x])=>x[0]===d); return `<div class="line2 dayrow"><b>${MK_DAYS[d]}</b><div class="stack" style="gap:8px">${l.map(([x,i])=>`<div class="row"><select aria-label="${MK_DAYS[d]}, from" onchange="MK.hours.hours[${i}][1]=+this.value;render()">${times(0,x[1])}</select><span>to</span><select aria-label="${MK_DAYS[d]}, until" onchange="MK.hours.hours[${i}][2]=+this.value;render()">${times(30,x[2],true)}</select><button class="b g s" aria-label="Remove this time on ${MK_DAYS[d]}" onclick="MK.hours.hours.splice(${i},1);render()">Remove</button></div>`).join("")||`<span class="sub">No open hours</span>`}</div><button class="b g s" aria-label="Add a time on ${MK_DAYS[d]}" onclick="mkHourAdd(${d})">Add</button></div>` };
  return mkPage("my-hours",`<section class="band night tight"><div class="in"><div class="stack"><h1>My hours</h1><p class="big sub">Say when you can teach. Families choose a time inside these hours. You can change them at any time, and booked lessons stay booked.</p></div></div></section>
  <section class="band sand tight"><div class="in"><div class="card stack"><h3>Open hours each week</h3><p class="sub">Times are on your own clock: ${esc((h.zone||"UTC").replace(/_/g," "))}. A lesson can start every half hour and has to end inside the hours.</p>${[1,2,3,4,5,6,0].map(day).join("")}</div>
    <div class="card stack"><h3>Which classes use these hours?</h3>${(h.classes||[]).length?`<p class="sub">One-to-one classes only. The fixed weekly time of a class stays open too.</p>${h.classes.map(c=>`<label class="tick"><input type="checkbox" ${h.cls.includes(c.id)?"checked":""} onchange="MK.hours.cls=this.checked?[...MK.hours.cls,'${c.id}']:MK.hours.cls.filter(x=>x!=='${c.id}')"> <span>${esc(c.title)}, ${c.mins} minutes</span></label>`).join("")}`:`<p class="sub">You have no one-to-one class yet.</p>`}</div>
    <div class="card stack"><h3>Your rules</h3><div class="row"><label class="f sm">Notice before a lesson<select onchange="MK.hours.notice=+this.value">${[[0,"None"],[2,"2 hours"],[6,"6 hours"],[12,"12 hours"],[24,"1 day"],[48,"2 days"],[72,"3 days"],[168,"1 week"]].map(([v,n])=>`<option value="${v}" ${v===h.notice?"selected":""}>${n}</option>`).join("")}</select></label><label class="f sm">Break between lessons<select onchange="MK.hours.break=+this.value">${[0,5,10,15,30].map(v=>`<option value="${v}" ${v===h.break?"selected":""}>${v?v+" minutes":"None"}</option>`).join("")}</select></label></div><div><button class="b" onclick="mkHoursSave()">Save my hours</button></div></div>
    <div class="card stack"><h3>Days off</h3><p class="sub">Nobody can book on these days. Lessons that are already booked stay booked until you cancel them.</p>${h.off.length?`<ul class="plain">${h.off.map(o=>`<li class="line2"><span>${mkDay(o.from)}${o.to!==o.from?" to "+mkDay(o.to):""}${o.booked?`<br><b>${o.booked} booked ${o.booked===1?"lesson":"lessons"} in these days</b>`:""}</span><button class="b g s" onclick="mkOff('time_off_remove',{p_id:'${o.id}'},'Day off removed')">Remove</button></li>`).join("")}</ul>`:""}
      <div class="row" style="align-items:flex-end"><label class="f sm">First day${mkIn("of1","","input",'type="date"')}</label><label class="f sm">Last day${mkIn("of2","","input",'type="date"')}</label><button class="b g" onclick="mkOffAdd()">Add days off</button></div></div></div></section>`);
}
const mkDay = d => fmtDay(new Date(d+"T12:00:00"));
function mkHourAdd(d){ const l=MK.hours.hours.filter(x=>x[0]===d), from=l.length?Math.max(...l.map(x=>x[2]))+60:540; if(from>=1410) return toast("There is no room for another time on this day"); MK.hours.hours.push([d,from,Math.min(1440,from+(l.length?120:480))]); render() }
async function mkHoursSave(){ const h=MK.hours; if(await mkDo("schedule_save",{p_hours:h.hours,p_notice:h.notice,p_break:h.break,p_classes:h.cls},"Your hours are saved")){ await refresh(); MK.hours=null; await mkLoad() } }
async function mkOff(f,a,ok){ if(await mkDo(f,a,ok)){ const keep={hours:MK.hours.hours,cls:MK.hours.cls,notice:MK.hours.notice,break:MK.hours.break}, r=await sb.rpc("my_schedule"); if(r.data) MK.hours={...r.data,...keep}; MK.d.of1=MK.d.of2=""; render() } }      // changes to the hours that are not saved yet stay on the page
function mkOffAdd(){ const a=MK.d.of1, b=MK.d.of2||a; if(!a) return toast("Choose the first day"); mkOff("time_off_add",{p_from:a,p_to:b},"Days off added") }

/* ---------- one teacher: ask, try, book ---------- */
function mkMeet(id){
  const x=mkTeachers().find(y=>y.id===id); if(!x) return mkSay("Teacher not found","This teacher is not here any more.",`<a class="b" href="#/find-teacher">Find a teacher</a>`);
  const t=x.t, trial=x.cl.filter(c=>c.trial), known=(A.contacts||[]).find(c=>c.other_id===id), rv=reviewsFor(id).filter(r=>!r.demo), P=MK.pick&&MK.pick.t===id?MK.pick:{}, kids=A.children||[], parent=A.learner&&A.learner.role==="parent";
  const school=A.schools.find(s=>s.id===t.school), nm=esc(t.name), slot=(c,s)=>`<button aria-pressed="${P.key===s.key}" onclick="MK.pick={t:'${id}',c:'${c.id}',key:'${s.key}',at:${s.start.getTime()}};render()">${mkWhen(s.start)}</button>`;
  return mkPage("find-teacher",`<section class="band night tight"><div class="in"><div class="row nowrap" style="align-items:flex-start;gap:22px">${mkPic(t,112)}<div class="stack" style="min-width:0;gap:8px"><h1 style="font-size:clamp(2rem,5vw,3.4rem)">${nm}</h1><p class="big">${esc(t.headline||"")}</p><p class="sub">${x.reviews?`★ ${x.avg.toFixed(1)} from ${x.reviews} ${x.reviews===1?"review":"reviews"}`:x.given?"No reviews yet":"New here, no reviews yet"}${t.checked?" · Identity checked":""}${x.given?` · ${x.given} ${x.given===1?"lesson":"lessons"} given here`:""}</p>${school?`<p class="sub">Teaches at <a style="color:inherit" href="#/meet-school/${school.id}">${esc(school.name)}</a></p>`:""}</div></div></div></section>
  <section class="band sand tight"><div class="in"><div class="two top">
    <div class="stack" style="gap:24px"><div class="card stack"><h3>About ${nm}</h3><p style="white-space:pre-wrap">${esc(t.intro||"")}</p>${(t.langs||[]).length?`<p class="sub">Speaks ${t.langs.map(esc).join(", ")}</p>`:""}${(t.quals||[]).length?`<div><b>Checked qualifications</b><ul class="need">${t.quals.map(q=>`<li>${esc([q.title,q.issuer,q.year].filter(Boolean).join(", "))}, checked by ${q.by==="school"?"the school":"SeastackSchool"}</li>`).join("")}</ul></div>`:""}</div>
      <div class="card stack"><h3>Classes</h3>${x.cl.map(c=>`<div class="line2"><div><b>${esc(c.title)}</b><p class="sub sm">${esc(c.subject)} · ${c.mins} minutes · ages ${c.ages[0]} to ${c.ages[1]} · ${c.type==="group"?"group of up to "+c.cap:"one to one"}</p></div><div class="row"><b>${mkMoney(c.price)}</b><button class="b g s" aria-label="Book ${esc(c.title)}" onclick="openBooking('${c.id}')">Choose a time</button></div></div>`).join("")||`<p class="sub">No classes yet.</p>`}</div>
      ${rv.length?`<div class="card stack"><h3>Reviews</h3>${rv.slice(0,6).map(r=>`<div><b>${starStr(r.stars)}</b> <span class="sub">${esc(r.name||"")}</span>${r.text?`<p>${esc(r.text)}</p>`:""}</div>`).join("")}</div>`:""}</div>
    <div class="stack" style="gap:24px">${trial.length?`<div class="card stack"><h3>Start with a trial</h3><p class="sub">One short lesson to see if you fit together. One trial for each student with each teacher.</p>${trial.map(c=>`<p><b>${esc(c.title)}</b>: ${c.trial} minutes, ${c.trialPrice?mkMoney(c.trialPrice):"free"}</p><div class="picks">${sessions(c).filter(s=>s.left>0).slice(0,6).map(s=>slot(c,s)).join("")||`<span class="sub">No free time in the next two weeks.</span>`}</div>`).join("")}
        ${!A.user?`<a class="b" href="#/account">Sign in to book a trial</a>`:!A.learner?`<p class="note">Student and parent accounts can book a trial.</p>`:`${parent?`<label class="f">Who is the trial for?<select onchange="MK.d.kid=this.value"><option value="">Choose a child</option>${kids.map(k=>`<option value="${k.id}" ${MK.d.kid===k.id?"selected":""}>${esc(k.first_name)}</option>`).join("")}</select></label>`:""}<button class="b" ${P.key?"":"disabled"} onclick="mkTrial()">Book the trial</button>`}</div>`:""}
      <div class="card stack"><h3>Ask a question</h3><p class="sub">You do not need to book first. Phone numbers, email addresses and links to other apps are not allowed, for everyone's safety.</p>
        ${!A.user?`<a class="b" href="#/account">Sign in to ask</a>`:!A.learner?`<p class="note">Student and parent accounts can ask a question.</p>`:`<label class="f">Your question${mkIn("ask"+id,"For example: do you teach beginners?","textarea",'rows="3" maxlength="2000"')}</label><div class="row"><button class="b" onclick="mkAsk('${id}')">Send question</button>${known?`<a class="txt" href="#/messages/${id}">See your messages</a>`:""}</div>`}</div></div></div></div></section>`);
}
async function mkAsk(id){
  const t=(MK.d["ask"+id]||"").trim(); if(!t) return toast("Write your question first");
  if(!await mkDo("send_message",{p_other:id,p_body:t},"Question sent")) return;
  MK.d["ask"+id]=""; const r=await sb.rpc("my_message_contacts"); A.contacts=r.data||A.contacts; location.hash="#/messages/"+id;
}
async function mkTrial(){
  const p=MK.pick, parent=A.learner.role==="parent"; if(parent&&!MK.d.kid) return toast("Choose who the trial is for");
  if(!await mkDo("book_trial",{p_class_id:p.c,p_starts_at:new Date(p.at).toISOString(),p_child_id:parent?MK.d.kid:null},"Trial booked")) return;
  MK.pick=null; MK.rooms=null; await refresh(); location.hash="#/rooms";
}

/* ---------- my students / my teachers ---------- */
const mkPath = r => [r.teacher,r.learner,r.child].filter(Boolean).join("/");
async function mkRoomsLoad(){ MK.rooms={list:null}; const r=await sb.rpc("my_rooms"); MK.rooms={list:r.data||[],err:r.error&&r.error.message}; if(routeName()==="rooms") render() }
function mkRooms(){
  if(!A.user) return mkSay("Sign in first","Your lessons, homework and notes are in your account.",`<a class="b" href="#/account">Sign in</a>`);
  if(!MK.rooms) mkRoomsLoad(); const L=MK.rooms.list, T=!!A.teacher, mine=(A.classes||[]);
  return mkPage("rooms",`<section class="band night tight"><div class="in"><div class="stack"><h1>${T?"My students":A.learner?"My teachers":"Rooms"}</h1><p class="big sub">${T?"Homework, tests, notes and goals for each student. You decide how you teach.":"Homework, notes and goals from each teacher."}</p></div></div></section>
  <section class="band sand tight"><div class="in">${MK.rooms.err?`<p class="note">${esc(MK.rooms.err)}</p>`:""}${!L?`<p>Loading…</p>`:L.length?`<div class="cards">${L.map(r=>`<article class="card stack tc"><h3>${esc(r.role==="family"?r.teacher_name:r.student)}</h3><p class="sub sm">${r.role==="family"?"For "+esc(r.student):r.role==="school"?"Teacher: "+esc(r.teacher_name):r.lessons+(r.lessons===1?" lesson":" lessons")+" so far"}</p>
      ${r.role!=="family"&&r.to_mark?`<p><span class="tag am">${r.to_mark} to mark</span></p>`:""}${r.role==="family"&&r.to_do?`<p><span class="tag am">${r.to_do} to do</span></p>`:""}<div class="gap"></div><p class="sm">${r.next_at?`Next lesson: <b>${mkWhen(new Date(r.next_at))}</b>`:"No lesson booked"}</p>
      <div class="row"><a class="b s" href="#/room/${mkPath(r)}">Open room</a>${r.next_class?`<a class="b g s" href="#/board/${r.next_class}/${Date.parse(r.next_at)}">Board</a>`:""}</div></article>`).join("")}</div>`
      :`<div class="card stack"><h3>${T?"No students yet":"No teachers yet"}</h3><p class="sub">${T?"When a family books a lesson with you, their room opens here.":"Book a lesson or a trial, and the room opens here."}</p>${T?"":`<div><a class="b" href="#/find-teacher">Find a teacher</a></div>`}</div>`}
    ${T&&mine.length?`<div class="card stack"><h3>Trial lessons</h3><p class="sub">A trial is optional. You choose the length and the price. While online payment is closed, nothing is charged.</p>${mine.map(c=>{ const k="tr"+c.id, m=MK.d[k+"m"]??(c.trial_minutes||""), p=MK.d[k+"p"]??(c.trial_price??0);
      return `<div class="line2"><b>${esc(c.title)}</b><div class="row"><label class="f sm">Length<select onchange="MK.d['${k}m']=this.value"><option value="">No trial</option>${[15,20,25,30,45,60].filter(x=>x<=c.duration_min).map(x=>`<option value="${x}" ${+m===x?"selected":""}>${x} minutes</option>`).join("")}</select></label><label class="f sm">Price in US$<input type="number" min="0" max="${+c.price}" step="1" value="${+p}" oninput="MK.d['${k}p']=this.value" style="max-width:120px"></label><button class="b g s" onclick="mkTrialSet('${c.id}')">Save</button></div></div>` }).join("")}</div>`:""}
    ${MK.st.boss?`<div class="card stack"><h3>Who can see these tools</h3><p class="sub">Boss only. Add or remove a test account by its email address. The public sees nothing.</p><label class="f">Email address${mkIn("pilot","","input",'type="email" autocomplete="off"')}</label><div class="row"><button class="b s" onclick="mkPilot(true)">Add account</button><button class="b g s" onclick="mkPilot(false)">Remove account</button></div></div>`:""}</div></section>`);
}
async function mkPilot(on){ const e=(MK.d.pilot||"").trim(); if(!e) return toast("Write the email address first"); if(await mkDo("boss_market_pilot",{p_email:e,p_on:on},on?"Account added":"Account removed")){ MK.d.pilot=""; render() } }
async function mkTrialSet(id){
  const c=A.classes.find(x=>x.id===id), k="tr"+id, m=MK.d[k+"m"]??(c.trial_minutes||""), p=MK.d[k+"p"]??(c.trial_price??0);
  if(await mkDo("teacher_trial_set",{p_class:id,p_minutes:m?+m:null,p_price:m?+p||0:null},m?"Trial saved":"Trial taken away")){ c.trial_minutes=m?+m:null; c.trial_price=m?+p||0:null; delete MK.d[k+"m"]; delete MK.d[k+"p"]; render() }
}

/* ---------- the room of one teacher and one student ---------- */
const mkR = () => { const [,t,l,c]=location.hash.replace(/^#\/?/,"").split("/"); return {p_teacher:t,p_learner:l,p_child:c||null} };
async function mkRoomLoad(){ const key=location.hash; MK.room={...(MK.room&&MK.room.key===key?MK.room:{}),key,loading:true}; const r=await sb.rpc("room_get",mkR()); if(location.hash!==key) return; MK.room={key,d:r.data,err:r.error&&r.error.message}; render() }
const MK_GOAL=["Not started","Working on it","Reached"], MK_ST={draft:"Draft, not sent",sent:"To do",handed_in:"Handed in",marked:"Marked"};
function mkRoom(){
  if(!A.user) return mkSay("Sign in first","Your room is in your account.",`<a class="b" href="#/account">Sign in</a>`);
  if(!MK.room||MK.room.key!==location.hash){ MK.tab="work"; MK.edit=null; mkRoomLoad() }
  const d=MK.room.d; if(MK.room.err) return mkSay("This room is not open to you",esc(MK.room.err),`<a class="b" href="#/rooms">Back</a>`); if(!d) return mkPage("rooms",`<section class="band"><div class="in"><p>Loading…</p></div></section>`);
  const T=d.role==="teacher", x=(MK.rooms&&MK.rooms.list||[]).find(r=>"#/room/"+mkPath(r)===location.hash); if(!MK.rooms) mkRoomsLoad().then(()=>{ if(routeName()==="room") render() });
  const link=x&&x.next_class&&(A.links||{})[x.next_class], n=s=>d.work.filter(w=>w.status===s).length, tabs=[["work",T&&n("handed_in")?`Work (${n("handed_in")} to mark)`:!T&&n("sent")?`Work (${n("sent")} to do)`:"Work"],["goals","Goals"],["notes","Notes"],["progress","Progress"]];
  return mkPage("rooms",`<section class="band night tight"><div class="in"><div class="stack"><a class="txt" style="color:#d6cef2" href="#/rooms">${T?"All students":"Back"}</a><h1 style="font-size:clamp(2rem,5vw,3.4rem)">${esc(d.role==="family"?d.teacher_name:d.student)}</h1><p class="big sub">${d.role==="family"?"For "+esc(d.student):"With "+esc(d.teacher_name)}${d.role==="school"?". You can look, the teacher decides.":""}</p>
      ${x&&x.next_at?`<p>Next lesson: <b>${mkWhen(new Date(x.next_at))}</b></p><div class="row">${link?`<a class="b am" href="${esc(link)}" target="_blank" rel="noopener noreferrer">Join the video call</a>`:""}<a class="b ${link?"sw":"am"}" href="#/board/${x.next_class}/${Date.parse(x.next_at)}">Open the board</a></div>`:`<p class="sub">No lesson booked.</p>`}</div></div></section>
  <div class="tabs2"><div role="tablist">${tabs.map(([k,t])=>`<button role="tab" aria-selected="${MK.tab===k}" onclick="MK.tab='${k}';render()">${t}</button>`).join("")}</div></div>
  <section class="band sand tight"><div class="in">${MK.tab==="work"?mkWork(d,T):MK.tab==="goals"?mkGoals(d,T):MK.tab==="progress"?mkProgress(d):mkNotes(d,T)}</div></section>`);
}
async function mkAct(f,args,good){ if(await mkDo(f,args,good)){ await mkRoomLoad(); return true } return false }
// counts only, made from what the teacher recorded. Nothing is guessed and nobody is compared with anybody.
function mkProgress(d){
  const L=(d.lessons||[]).filter(l=>!l.cancelled), held=L.filter(l=>l.attendance!=="no_show"), M=d.work.filter(w=>w.status==="marked"), P=M.filter(w=>w.points.length), got=P.reduce((a,w)=>a+(w.marks||[]).filter(Boolean).length,0), all=P.reduce((a,w)=>a+w.points.length,0), G=d.goals;
  const fact=(b,t)=>`<div class="card stack" style="gap:4px"><b style="font:500 2rem var(--display)">${b}</b><span class="sub">${t}</span></div>`;
  return `<div class="cards four">${fact(held.length,held.length===1?"lesson held":"lessons held")}${fact(L.length-held.length,"missed")}${fact(G.length?`${G.filter(g=>g.state===2).length} of ${G.length}`:"None","goals reached")}${fact(all?`${got} of ${all}`:"None","points met in marked work")}</div>
    ${(d.lessons||[]).length?`<div class="scroll"><table class="sheet"><thead><tr><th scope="col">Lesson</th><th scope="col">When</th><th scope="col">Attendance</th></tr></thead><tbody>${d.lessons.map(l=>`<tr><td>${esc(l.title)}${l.trial?" (trial)":""}</td><td>${mkWhen(new Date(l.at))}</td><td>${l.cancelled?"Cancelled":l.attendance==="no_show"?"Missed":l.attendance==="attended"?"Attended":"Not marked"}</td></tr>`).join("")}</tbody></table></div>`:`<p class="sub">No lesson has been held yet.</p>`}<p class="sub sm">A lesson that nobody marked counts as held. The teacher marks attendance in the teacher studio.</p>`;
}
function mkGoals(d,T){
  return `${d.goals.length?`<ul class="plain">${d.goals.map(g=>`<li class="card line2"><b>${esc(g.name)}</b>${T?`<div class="row"><label class="f sm"><span class="vh">Progress for ${esc(g.name)}</span><select onchange="mkAct('room_goal',{...mkR(),p_id:'${g.id}',p_name:null,p_state:+this.value},'Saved')">${MK_GOAL.map((s,i)=>`<option value="${i}" ${i===g.state?"selected":""}>${s}</option>`).join("")}</select></label><button class="b g s" onclick="mkAct('room_goal',{...mkR(),p_id:'${g.id}',p_name:null,p_state:null},'Goal removed')">Remove</button></div>`:`<span class="tag ${g.state<2?"am":""}">${MK_GOAL[g.state]}</span>`}</li>`).join("")}</ul>`:`<p class="sub">${T?"Write the first goal. You decide what progress means for this student.":"Your teacher has not written goals yet."}</p>`}
    ${T?`<div class="card stack"><label class="f">New goal${mkIn("goal","For example: can read a short story aloud","input",'maxlength="160"')}</label><div><button class="b" onclick="mkGoalAdd()">Add goal</button></div></div>`:""}`;
}
async function mkGoalAdd(){ const g=(MK.d.goal||"").trim(); if(!g) return toast("Write the goal first"); MK.d.goal=""; if(!await mkAct("room_goal",{...mkR(),p_id:null,p_name:g,p_state:null},"Goal added")){ MK.d.goal=g; render() } }
function mkNotes(d,T){
  return `${T?`<div class="card stack"><label class="f">Lesson note${mkIn("note","What you did, and what comes next","textarea",'rows="4" maxlength="4000"')}</label><div class="row"><button class="b" onclick="mkNote(true)">Share with the family</button><button class="b g" onclick="mkNote(false)">Keep private</button></div></div>`:""}
    ${d.notes.length?`<ul class="plain">${d.notes.map(n=>`<li class="card stack" style="gap:8px"><p class="sub sm">${fmtDay(new Date(n.at))}${T?` · ${n.shared?"The family can read this":"Only you can read this"}`:""}</p><p style="white-space:pre-wrap;overflow-wrap:anywhere">${esc(n.body)}</p>${T?`<div><button class="b g s" onclick="mkAct('room_note_delete',{p_id:'${n.id}'},'Note removed')">Remove</button></div>`:""}</li>`).join("")}</ul>`:`<p class="sub">No notes yet.</p>`}`;
}
async function mkNote(sh){ const t=(MK.d.note||"").trim(); if(!t) return toast("Write the note first"); MK.d.note=""; if(!await mkAct("room_note",{...mkR(),p_body:t,p_shared:sh},sh?"Shared with the family":"Saved for you")){ MK.d.note=t; render() } }
function mkWork(d,T){
  const E=MK.edit;
  return `${T&&!E?`<div class="row"><button class="b" onclick="mkNew('homework')">New homework</button><button class="b g" onclick="mkNew('test')">New test</button></div>`:""}${T&&E?`<div class="card stack"><h3>${E.kind==="test"?"Test":"Homework"}</h3><label class="f">Title${mkIn("wt","","input",'maxlength="160"')}</label><label class="f">What should the student do?${mkIn("wk","","textarea",'rows="5" maxlength="6000"')}</label>
      <label class="f">What you look for, one point on each line${E.kind==="test"?"":" (optional)"}${mkIn("wp","Every step is shown","textarea",'rows="3"')}</label><div class="row" style="align-items:flex-end"><label class="f sm">Points needed to pass (optional)${mkIn("ws","","input",'type="number" min="0" max="20" style="max-width:130px"')}</label><label class="f sm">Number of tries (optional)${mkIn("wr","","input",'type="number" min="1" max="20" style="max-width:130px"')}</label><label class="f sm">Hand in by (optional)${mkIn("wd","","input",'type="date"')}</label></div>
      <p class="sub sm">These are your rules. Leave a box empty if you do not use it.</p><div class="row"><button class="b" onclick="mkSave(true)">Send to the student</button><button class="b g" onclick="mkSave(false)">Save as a draft</button><button class="b g" onclick="MK.edit=null;render()">Close</button></div></div>`:""}
    ${d.work.length?`<ul class="plain">${d.work.map(w=>mkWorkCard(w,d.role)).join("")}</ul>`:`<p class="sub">${T?"No work yet.":"Your teacher has not sent any work yet."}</p>`}`;
}
function mkWorkCard(w,role){
  const T=role==="teacher", got=(w.marks||[]).filter(Boolean).length, marking=T&&w.status==="handed_in", M=MK.d["m"+w.id]=MK.d["m"+w.id]||[];
  return `<li class="card stack"><div class="line2"><div><h3>${esc(w.title)}</h3><p class="sub sm">${w.kind==="test"?"Test":"Homework"}${w.due?` · hand in by ${fmtDay(new Date(w.due+"T12:00:00"))}`:""}${w.tries?` · try ${w.try_no} of ${w.tries}`:w.try_no>1?` · try ${w.try_no}`:""}</p></div><span class="tag ${w.status==="marked"?"":"am"}">${MK_ST[w.status]}</span></div>
    <p style="white-space:pre-wrap;overflow-wrap:anywhere">${esc(w.task)}</p>
    ${w.status==="sent"&&w.comment?`<div class="tip"><b>${T?"Your comment":"From your teacher"}</b><p>${esc(w.comment)}</p></div>`:""}
    ${role==="family"&&w.status==="sent"?`${w.points.length?`<div><b>Your teacher looks for</b><ul class="need">${w.points.map(p=>`<li>${esc(p)}</li>`).join("")}</ul></div>`:""}<label class="f">Your answer<textarea data-k="a${w.id}" rows="5" maxlength="8000" oninput="MK.d['a${w.id}']=this.value">${esc(MK.d["a"+w.id]??w.answer)}</textarea></label><div class="row"><button class="b" onclick="mkAnswer('${w.id}',true)">Hand in</button><button class="b g" onclick="mkAnswer('${w.id}',false)">Save for later</button></div>`:""}
    ${["handed_in","marked"].includes(w.status)?`<div><b>${role==="family"?"Your answer":"Answer"}</b><p class="mine">${esc(w.answer)}</p></div>`:""}
    ${marking?`${w.points.length?`<div class="stack" style="gap:10px">${w.points.map((p,i)=>`<div class="line2"><span>${esc(p)}</span><div class="picks"><button aria-pressed="${M[i]===true}" aria-label="Met: ${esc(p)}" onclick="MK.d['m${w.id}'][${i}]=true;render()">Met</button><button aria-pressed="${M[i]===false}" aria-label="Not yet: ${esc(p)}" onclick="MK.d['m${w.id}'][${i}]=false;render()">Not yet</button></div></div>`).join("")}</div>`:""}<label class="f">Comment for the student${mkIn("c"+w.id,"","textarea",'rows="3" maxlength="3000"')}</label><div class="row"><button class="b" onclick="mkMark('${w.id}',${w.points.length},false)">Finish marking</button>${!w.tries||w.try_no<w.tries?`<button class="b g" onclick="mkMark('${w.id}',${w.points.length},true)">Ask for another try</button>`:""}</div>`:""}
    ${w.status==="marked"?`${w.points.length?`<ul class="chk">${w.points.map((p,i)=>`<li class="${w.marks[i]?"on":""}"><span class="dot"></span><span>${esc(p)}: <b>${w.marks[i]?"met":"not yet"}</b></span></li>`).join("")}</ul><p><b>${got} of ${w.points.length} points${w.pass_points!=null?got>=w.pass_points?". Passed":`. ${w.pass_points} needed to pass`:""}</b></p>`:""}${w.comment?`<div class="tip"><b>${T?"Your comment":"From your teacher"}</b><p style="white-space:pre-wrap">${esc(w.comment)}</p></div>`:""}`:""}
    ${T&&w.status==="draft"?`<div class="row"><button class="b g s" onclick="mkEdit('${w.id}')">Change or send</button><button class="b g s" onclick="mkAct('room_work_delete',{p_id:'${w.id}'},'Removed')">Remove</button></div>`:""}</li>`;
}
function mkNew(kind){ MK.edit={kind}; ["wt","wk","wp","ws","wr","wd"].forEach(k=>MK.d[k]=""); render() }
function mkEdit(id){ const w=MK.room.d.work.find(x=>x.id===id); MK.edit={kind:w.kind,id}; Object.assign(MK.d,{wt:w.title,wk:w.task,wp:w.points.join("\n"),ws:w.pass_points??"",wr:w.tries??"",wd:w.due||""}); render(); scrollTo(0,0) }
async function mkSave(send){
  const D=MK.d, n=x=>x===""||x==null?null:+x, p={kind:MK.edit.kind,title:D.wt,task:D.wk,points:(D.wp||"").split("\n").map(x=>x.trim()).filter(Boolean),pass_points:n(D.ws),tries:n(D.wr),due:D.wd||null};
  if(await mkDo("room_work_save",{...mkR(),p_id:MK.edit.id||null,p,p_send:send},send?"Sent to the student":"Draft saved")){ MK.edit=null; mkRoomLoad() }
}
async function mkAnswer(id,hand){ const w=MK.room.d.work.find(x=>x.id===id); if(await mkDo("room_work_answer",{p_id:id,p_answer:MK.d["a"+id]??w.answer,p_hand_in:hand},hand?"Handed in":"Saved")){ delete MK.d["a"+id]; mkRoomLoad() } }
async function mkMark(id,n,again){ const m=MK.d["m"+id]||[]; for(let i=0;i<n;i++) if(typeof m[i]!=="boolean") return toast("Choose Met or Not yet for every point"); if(await mkDo("room_work_mark",{p_id:id,p_marks:m.slice(0,n),p_comment:MK.d["c"+id]||"",p_again:again},again?"The student can try again":"Marked")){ delete MK.d["m"+id]; delete MK.d["c"+id]; mkRoomLoad() } }

/* ---------- the teaching board ---------- */
const MK_INK={ink:"#15102f",purple:"#7050cb",red:"#b3261e",green:"#2b6340",amber:"#b86e00",white:"#ffffff"}, MK_W=1600, MK_H=1000;
function mkBoard(c,ms){
  if(!A.user) return mkSay("Sign in first","The board is for the people in this lesson.",`<a class="b" href="#/account">Sign in</a>`);
  const key=c+"@"+ms; if(!MK.b||MK.b.key!==key){ MK.b={key,c,at:new Date(+ms).toISOString(),items:[],wait:[],last:0,ink:"ink",tool:"pen",n:0}; mkPoll(true) }
  const b=MK.b, T=b.role==="teacher"; if(b.err) return mkSay("This board is not open to you",esc(b.err),`<a class="b" href="#/rooms">Back</a>`);
  setTimeout(mkMount);
  const tool=(k,t)=>`<button aria-pressed="${b.tool===k}" onclick="MK.b.tool='${k}';render()">${t}</button>`;
  return `<div class="sc room mk"><div class="bar1"><a class="b sw s" href="#/rooms">Leave</a><b class="gap" style="min-width:0">${esc(b.title||"Board")}<span class="sm" style="display:block;font-weight:400;color:#cfc4f5">${mkWhen(new Date(+ms))}</span></b>${(A.links||{})[c]?`<a class="b am s" href="${esc(A.links[c])}" target="_blank" rel="noopener noreferrer">Video call</a>`:""}</div>
    <div class="desk one wide"><div class="board white"><canvas id="mk-c" width="${MK_W}" height="${MK_H}" role="img" aria-label="Teaching board"></canvas><p id="mk-read" class="vh" aria-live="polite"></p>
      ${b.draw?`<div class="ctl"><div class="picks">${tool("pen","Pen")}${tool("rub","Eraser")}${tool("text","Text")}</div><div class="inks" role="group" aria-label="Colour">${Object.keys(MK_INK).filter(k=>k!=="white").map(k=>`<button aria-pressed="${b.ink===k}" aria-label="${k==="ink"?"black":k}" style="--c:${MK_INK[k]}" onclick="MK.b.ink='${k}';if(MK.b.tool==='rub')MK.b.tool='pen';render()"></button>`).join("")}</div>
        <button class="b g s" onclick="mkAdd({k:'undo'})">Undo</button>${T?`<button class="b g s" onclick="mkClear()">${b.sure?"Yes, clear it all":"Clear"}</button>`:""}</div>
        ${b.tool==="text"?`<form class="ctl" onsubmit="event.preventDefault();mkText()"><label class="f" style="flex:1;min-width:200px">Words for the board${mkIn("bt","","input",'maxlength="300"')}</label><button class="b s" style="align-self:flex-end">Place it</button><p class="sub sm" style="flex-basis:100%">Or tap the board where the words should go.</p></form>`:""}`:`<div class="ctl"><p>${b.role?"You are watching. The teacher can open the board so you can draw too.":"Loading…"}</p></div>`}
      ${T?`<div class="ctl"><button class="b ${b.open?"g":""} s" aria-pressed="${!!b.open}" onclick="mkOpen(${!b.open})">${b.open?"Stop students drawing":"Let students draw"}</button><p class="sub sm">${b.open?"Students can draw from one hour before the lesson until one day after.":"Only you can draw now."}</p></div>`:""}</div></div></div>`;
}
async function mkPoll(first){
  const b=MK.b; clearTimeout(MK.pt); if(!b||routeName()!=="board") return;
  const all=first||++b.n%12===0, r=document.hidden&&!first?null:await sb.rpc("board_get",{p_class:b.c,p_starts:b.at,p_after:all?0:b.last}); if(MK.b!==b) return;
  if(r&&r.error){ if(!b.role){ b.err=r.error.message; return render() } b.off=true } else if(r&&r.data){
    const d=r.data, was=[b.role,b.draw,b.open,b.off].join(); Object.assign(b,{role:d.role,draw:d.draw,open:d.students_draw,title:d.title,off:false});
    if(all) b.items=d.items; else b.items.push(...d.items.filter(x=>!b.items.some(y=>y.id===x.id)));
    if(b.items.length) b.last=Math.max(b.last,b.items[b.items.length-1].id);
    b.wait=b.wait.filter(w=>!w.id||!b.items.some(x=>x.id===w.id)); if(was!==[b.role,b.draw,b.open,b.off].join()) render(); else mkPaint();
  }
  MK.pt=setTimeout(mkPoll,1500);
}
// the marks that are left after every "undo" and "clear", in order
function mkLeft(items){
  const out=[]; for(const x of items){ const k=x.i.k; if(k==="clear") out.length=0; else if(k==="undo"){ for(let j=out.length-1;j>=0;j--) if(out[j].a===x.a){ out.splice(j,1); break } } else out.push(x) } return out;
}
function mkPaint(){
  const el=$("#mk-c"), b=MK.b; if(!el||!b) return; const g=el.getContext("2d"), list=mkLeft(b.items.concat(b.wait)); g.fillStyle="#fff"; g.fillRect(0,0,MK_W,MK_H); g.lineCap=g.lineJoin="round";
  const line=i=>{ const p=i.p; g.strokeStyle=MK_INK[i.c]||MK_INK.ink; g.lineWidth=i.w; g.beginPath(); g.moveTo(p[0],p[1]); for(let j=2;j+1<p.length;j+=2) g.lineTo(p[j],p[j+1]); g.stroke() };
  for(const x of list){ const i=x.i; if(i.k==="line") line(i); else { g.fillStyle=MK_INK[i.c]||MK_INK.ink; g.font='64px "Atkinson Hyperlegible",sans-serif'; g.textBaseline="top"; let y=i.y, row=""; for(const w of i.s.split(" ")){ if(row&&g.measureText(row+" "+w).width>MK_W-i.x-20){ g.fillText(row,i.x,y); y+=76; row=w } else row=row?row+" "+w:w } g.fillText(row,i.x,y) } }
  if(b.now) line(b.now);
  const words=list.filter(x=>x.i.k==="text").map(x=>x.i.s).join(". "), rd=$("#mk-read"); if(rd&&rd.textContent!==words) rd.textContent=words;
}
function mkMount(){
  const el=$("#mk-c"), b=MK.b; if(!el||!b) return; mkPaint(); if(el.dataset.on) return; el.dataset.on=1; el.style.touchAction=b.draw?"none":"auto"; el.style.cursor=b.draw?"crosshair":"default";
  const at=e=>{ const r=el.getBoundingClientRect(), f=(v,m)=>Math.max(0,Math.min(m,Math.round(v))); return [f((e.clientX-r.left)*MK_W/r.width,MK_W),f((e.clientY-r.top)*MK_H/r.height,MK_H)] };
  el.onpointerdown=e=>{ if(!b.draw||e.button||b.now) return; e.preventDefault(); const p=at(e); if(b.tool==="text") return mkText(p); el.setPointerCapture(e.pointerId); b.now={k:"line",p:[...p,...p],c:b.tool==="rub"?"white":b.ink,w:b.tool==="rub"?40:6} };
  el.onpointermove=e=>{ const n=b.now; if(!n) return; const p=at(e), q=n.p; if(Math.abs(p[0]-q[q.length-2])+Math.abs(p[1]-q[q.length-1])<5) return; q.push(...p); if(q.length>=780){ mkAdd(n); b.now={...n,p:[...p,...p]} } mkPaint() };
  el.onpointerup=el.onpointercancel=()=>{ const n=b.now; if(!n) return; b.now=null; mkAdd(n) };
}
async function mkAdd(i){
  const b=MK.b, me=(b.items.find(x=>x.mine)||{}).a||"me"; if(i.k!=="undo"&&i.k!=="clear"){ b.wait.push({i,a:me}); mkPaint() }
  const r=await sb.rpc("board_add",{p_class:b.c,p_starts:b.at,p_item:i}); const w=b.wait.find(x=>x.i===i);
  if(r.error){ b.wait=b.wait.filter(x=>x!==w); mkPaint(); return toast(r.error.message) } if(w) w.id=r.data; if(i.k==="undo"||i.k==="clear") mkPoll();
}
function mkText(p){ const t=(MK.d.bt||"").trim(); if(!t) return toast("Write the words first"); MK.d.bt=""; const n=mkLeft(MK.b.items.concat(MK.b.wait)).filter(x=>x.i.k==="text").length; mkAdd({k:"text",s:t,x:p?p[0]:60,y:p?p[1]:50+(n%11)*84,c:MK.b.ink}); render() }
function mkClear(){ const b=MK.b; if(!b.sure){ b.sure=true; render(); return setTimeout(()=>{ if(MK.b===b&&b.sure){ b.sure=false; if(routeName()==="board") render() } },4000) } b.sure=false; mkAdd({k:"clear"}); render() }
async function mkOpen(on){ if(await mkDo("board_open",{p_class:MK.b.c,p_starts:MK.b.at,p_on:on},on?"Students can draw now":"Only you can draw now")){ MK.b.open=on; render() } }

/* ---------- routes ---------- */
function mkView(){
  const [r,a,b]=location.hash.replace(/^#\/?/,"").split("/"), who=(A.user&&A.user.id)||"";
  if(MK.who!==who){ MK.who=who; MK.st=null; MK.sched={}; MK.office=MK.hours=MK.rooms=MK.room=MK.b=MK.pick=null; MK.d={} }
  if(!A.ready||!MK.st){ if(A.ready&&!MK.loading) mkLoad(); return `<div class="sc"><section class="band"><div class="in"><p>Loading…</p></div></section></div>` }
  if(!MK.st.on) return `<div class="sc"><section class="band"><div class="in"><div class="stack"><h2>This page is not open yet</h2><p class="big sub">New tools for teachers are being prepared.</p><div><a class="b" href="#/">Go to the home page</a></div></div></div></section></div>`;
  return r==="learn"?mkLearn():r==="find-school"?mkFindSchool():r==="meet-school"?mkMeetSchool(a):r==="my-hours"?mkHours():r==="my-school"?mkOffice():r==="meet"?mkMeet(a):r==="how-order"?mkOrderPage():r==="rooms"?mkRooms():r==="room"?mkRoom():r==="board"?mkBoard(a,b):r==="files"?mkFiles():r==="tuition"?mkTuition():mkFind();
}
const mkPrevRender = render;
render = function(){
  const on=MK_ROUTES.includes(routeName());
  if(!on){ if(MK.was){ MK.was=false; MK.office=MK.hours=MK.rooms=null; MK.b=null; document.body.classList.remove("sc-on"); aiSchoolNoindex(false) } return mkPrevRender() }
  MK.was=true; document.body.classList.add("sc-on"); aiSchoolNoindex(true);
  const f=document.activeElement, k=f&&f.dataset&&f.dataset.k; let at=null; try{ at=k&&f.selectionStart }catch(e){}      // keep the typing place when the page redraws
  $("#app").innerHTML=mkView();
  if(k){ const n=document.querySelector(`.sc [data-k="${CSS.escape(k)}"]`); if(n){ n.focus({preventScroll:true}); try{ n.setSelectionRange(at,at) }catch(e){} } }
};
window.addEventListener("hashchange",()=>{ if(MK_ROUTES.includes(routeName())) aiSchoolNoindex(true) });
if(MK_ROUTES.includes(routeName())) render();
