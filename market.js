/* ---------- Tools for independent human teachers and their students ----------
   Loaded after school.js, uses the same styles (.sc in school.css). Routes: #/find-teacher, #/how-order, #/meet/<teacher>, #/rooms,
   #/room/<teacher>/<family>[/<child>], #/board/<class>/<time>.
   HIDDEN: only staff and the accounts the boss adds see these pages (market_state in the database). Every rule is enforced in the database.
   Nothing from Seastack AI School applies here: the teacher decides the goals, the work, the marks, the pass mark and the tries. */
const MK_ROUTES = ["find-teacher","how-order","meet","rooms","room","board"];
var MK = { st:null, who:"", f:{q:"",subject:"",max:"",trial:false,soon:false}, d:{}, tab:"work", room:null, rooms:null, b:null, pick:null };

/* ---------- the order of teachers: the same written rule for everyone (shown on #/how-order) ---------- */
// t = {id, fit, free7, complete, reviews, avg}. Payment, price, ownership, country, age and gender are not inputs, so they cannot change the order.
function mkOrder(list, day){
  const h = s => { let n=7; for(const c of s) n=(n*31+c.charCodeAt(0))>>>0; n^=n>>>15; return Math.imul(n,2654435761)>>>0 };
  const care = t => Math.round(((t.avg||0)*t.reviews+4*5)/(t.reviews+5)*10)/10;      // five neutral reviews of 4 stars are added, so one review cannot decide
  const a = list.slice().sort((x,y)=> y.fit-x.fit || (y.free7+y.complete)-(x.free7+x.complete) || care(y)-care(x) || h(day+x.id)-h(day+y.id));
  // every fourth place goes to the best placed teacher without reviews, if there is one further down that fits equally well
  for(let i=3;i<a.length;i+=4){ if(a.slice(i-3,i+1).some(t=>!t.reviews)) continue; const j=a.findIndex((t,k)=>k>i&&!t.reviews&&t.fit===a[i].fit); if(j>i) a.splice(i,0,a.splice(j,1)[0]) }
  return a;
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
  MK.loading=true; const r=await sb.rpc("market_state"); MK.loading=false; MK.st=r.data||{on:false}; if(MK_ROUTES.includes(routeName())) render();
}
const mkHead = (on="") => `<div class="hidden-note">Hidden: only staff and invited test accounts can see this.</div><header class="top2"><div><a class="brand" href="#/find-teacher"><img src="app/icon-192.png" width="38" height="38" alt="" onerror="this.remove()">SeastackSchool</a>
  <nav aria-label="Marketplace">${[["find-teacher","Find a teacher"],["rooms",A.teacher?"My students":"My teachers"],["messages","Messages"]].map(([r,t])=>`<a href="#/${r}" ${r===on?'aria-current="page"':""}>${t}</a>`).join("")}<a href="#/">Home</a></nav></div></header>`;
const mkPage = (on,body) => `<div class="sc mk">${mkHead(on)}${body}</div>`;
const mkSay = (h,t,b="") => mkPage("",`<section class="band"><div class="in"><div class="stack"><h2>${h}</h2><p class="big sub">${t}</p><div class="row">${b}</div></div></div></section>`);

/* ---------- find a teacher ---------- */
function mkTeachers(){
  const now=Date.now();
  return TEACHERS.filter(t=>t.real).map(t=>{
    const cl=CLASSES.filter(c=>c.real&&c.t===t.id), rv=reviewsFor(t.id).filter(r=>!r.demo), open=cl.flatMap(c=>sessions(c).filter(s=>s.left>0).map(s=>({c,s}))).sort((a,b)=>a.s.start-b.s.start);
    return {id:t.id, t, cl, next:open[0], free7:+(!!open[0]&&open[0].s.start-now<7*864e5), complete:+!!(t.intro&&t.headline&&(t.langs||[]).length&&cl.length), reviews:rv.length, avg:rv.length?rv.reduce((a,b)=>a+b.stars,0)/rv.length:0};
  });
}
function mkFind(){
  const F=MK.f, all=mkTeachers(), subs=[...new Set(all.flatMap(x=>x.cl.map(c=>c.subject)))].sort();
  const list=mkOrder(all.map(x=>({...x,fit:mkFit(F.q,[...x.cl.map(c=>c.title),...x.cl.map(c=>c.subject),...(x.t.subj||[])],[x.t.name,x.t.headline,x.t.intro,...(x.t.langs||[])].join(" "))}))
    .filter(x=>x.fit>0&&(!F.subject||x.cl.some(c=>c.subject===F.subject))&&(!F.max||x.cl.some(c=>c.price<=+F.max))&&(!F.trial||x.cl.some(c=>c.trial))&&(!F.soon||x.free7)), new Date().toISOString().slice(0,10));
  return mkPage("find-teacher",`<section class="band night tight"><div class="in"><div class="stack"><h1>Find a teacher</h1><p class="big sub">Real people who teach their own way. Ask a question, or try a short lesson first.</p></div>
    <form class="finder" role="search" onsubmit="event.preventDefault()"><label class="f">What do you want to learn?<input data-k="q" type="search" value="${esc(F.q)}" oninput="MK.f.q=this.value;mkSoon()"></label>
    <label class="f">Subject<select onchange="MK.f.subject=this.value;render()"><option value="">Any subject</option>${subs.map(s=>`<option ${s===F.subject?"selected":""}>${esc(s)}</option>`).join("")}</select></label>
    <label class="f">Highest price<select onchange="MK.f.max=this.value;render()"><option value="">Any price</option>${[15,25,40,60].map(p=>`<option value="${p}" ${+F.max===p?"selected":""}>${mkMoney(p)} a lesson</option>`).join("")}</select></label></form>
    <div class="picks"><button aria-pressed="${F.trial}" onclick="MK.f.trial=!MK.f.trial;render()">Offers a trial</button><button aria-pressed="${F.soon}" onclick="MK.f.soon=!MK.f.soon;render()">Free this week</button></div></div></section>
  <section class="band sand tight"><div class="in"><div class="row" style="justify-content:space-between"><p role="status"><b>${list.length} ${list.length===1?"teacher":"teachers"}</b></p><a class="txt" href="#/how-order">How this order works</a></div>
    ${list.length?`<div class="cards">${list.map(mkCard).join("")}</div>`:`<div class="card stack"><h3>No teacher matches all of this</h3><p class="sub">Take away one choice, or use other words.</p><div><button class="b g" onclick="MK.f={q:'',subject:'',max:'',trial:false,soon:false};render()">Clear all</button></div></div>`}</div></section>`);
}
const mkSoon = () => { clearTimeout(MK.t); MK.t=setTimeout(()=>{ if(routeName()==="find-teacher") render() },350) };
const mkPic = (t,s) => t.photo ? `<img class="pic" src="${esc(t.photo)}" width="${s}" height="${s}" alt="">` : `<span class="pic" style="width:${s}px;height:${s}px" aria-hidden="true">${esc((t.name||"?").trim()[0]||"?")}</span>`;
function mkCard(x){
  const t=x.t, p=x.cl.length?Math.min(...x.cl.map(c=>c.price)):null, tr=x.cl.find(c=>c.trial);
  return `<article class="card stack tc"><div class="row nowrap">${mkPic(t,64)}<div style="min-width:0"><h3>${esc(t.name)}</h3><p class="sub sm">${x.reviews?`★ ${x.avg.toFixed(1)} from ${x.reviews} ${x.reviews===1?"review":"reviews"}`:"New here, no reviews yet"}</p></div></div>
    <p>${esc(t.headline||t.intro||"").slice(0,140)}</p><p class="sub sm">${[[...new Set(x.cl.map(c=>c.subject))].join(", "),(t.langs||[]).length?"Speaks "+t.langs.join(", "):""].filter(Boolean).map(esc).join("<br>")}</p>
    <div class="gap"></div>${tr?`<p><span class="tag">${tr.trialPrice?`Trial ${tr.trial} minutes, ${mkMoney(tr.trialPrice)}`:`Free trial, ${tr.trial} minutes`}</span></p>`:""}
    <p class="sm">${x.next?`Next free: <b>${mkWhen(x.next.s.start)}</b>`:"No free time in the next two weeks"}</p>
    <div class="row" style="justify-content:space-between"><span>${p===null?"":`From <b>${mkMoney(p)}</b>`}</span><a class="b s" href="#/meet/${t.id}" aria-label="See ${esc(t.name)}">See teacher</a></div></article>`;
}
function mkOrderPage(){
  return mkPage("find-teacher",`<section class="band night tight"><div class="in"><div class="stack"><h1>How the order works</h1><p class="big sub">One written rule for every teacher. Nobody can buy a place.</p></div></div></section>
  <section class="band tight"><div class="in"><ol class="rule">${[["What you asked for","Teachers whose subject or class matches your words come first."],["Ready to teach","Then teachers with a free time in the next 7 days and a complete profile."],["Reviews, with care","Then the review average. Five neutral reviews are added to everyone, so one review cannot decide."],["Room for new teachers","Every fourth place goes to a teacher without reviews, if one fits equally well."],["A fair turn","Teachers who are still equal change places every day."]].map(([a,b])=>`<li><div><h3>${a}</h3><p class="sub">${b}</p></div></li>`).join("")}</ol>
    <div class="card stack"><h3>What never changes the order</h3><p>Payment to us, the price of a lesson, a link to Seastack, country, age or gender. Seastack AI School is a school with AI teachers. It is never placed among human teachers.</p></div><div><a class="b" href="#/find-teacher">Back to teachers</a></div></div></section>`);
}

/* ---------- one teacher: ask, try, book ---------- */
function mkMeet(id){
  const x=mkTeachers().find(y=>y.id===id); if(!x) return mkSay("Teacher not found","This teacher is not here any more.",`<a class="b" href="#/find-teacher">Find a teacher</a>`);
  const t=x.t, trial=x.cl.filter(c=>c.trial), known=(A.contacts||[]).find(c=>c.other_id===id), rv=reviewsFor(id).filter(r=>!r.demo), P=MK.pick&&MK.pick.t===id?MK.pick:{}, kids=A.children||[], parent=A.learner&&A.learner.role==="parent";
  const nm=esc(t.name), slot=(c,s)=>`<button aria-pressed="${P.key===s.key}" onclick="MK.pick={t:'${id}',c:'${c.id}',key:'${s.key}',at:${s.start.getTime()}};render()">${mkWhen(s.start)}</button>`;
  return mkPage("find-teacher",`<section class="band night tight"><div class="in"><div class="row nowrap" style="align-items:flex-start;gap:22px">${mkPic(t,112)}<div class="stack" style="min-width:0;gap:8px"><h1 style="font-size:clamp(2rem,5vw,3.4rem)">${nm}</h1><p class="big">${esc(t.headline||"")}</p><p class="sub">${x.reviews?`★ ${x.avg.toFixed(1)} from ${x.reviews} ${x.reviews===1?"review":"reviews"}`:"New here, no reviews yet"}${t.checked?" · Identity checked":""}</p></div></div></div></section>
  <section class="band sand tight"><div class="in"><div class="two top">
    <div class="stack" style="gap:24px"><div class="card stack"><h3>About ${nm}</h3><p style="white-space:pre-wrap">${esc(t.intro||"")}</p>${(t.langs||[]).length?`<p class="sub">Speaks ${t.langs.map(esc).join(", ")}</p>`:""}</div>
      <div class="card stack"><h3>Classes</h3>${x.cl.map(c=>`<div class="line2"><div><b>${esc(c.title)}</b><p class="sub sm">${esc(c.subject)} · ${c.mins} minutes · ages ${c.ages[0]} to ${c.ages[1]} · ${c.type==="group"?"group of up to "+c.cap:"one to one"}</p></div><div class="row"><b>${mkMoney(c.price)}</b><button class="b g s" onclick="openBooking('${c.id}')">Book</button></div></div>`).join("")||`<p class="sub">No classes yet.</p>`}</div>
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
  const link=x&&x.next_class&&(A.links||{})[x.next_class], n=s=>d.work.filter(w=>w.status===s).length, tabs=[["work",T&&n("handed_in")?`Work (${n("handed_in")} to mark)`:!T&&n("sent")?`Work (${n("sent")} to do)`:"Work"],["goals","Goals"],["notes","Notes"]];
  return mkPage("rooms",`<section class="band night tight"><div class="in"><div class="stack"><a class="txt" style="color:#d6cef2" href="#/rooms">${T?"All students":"Back"}</a><h1 style="font-size:clamp(2rem,5vw,3.4rem)">${esc(d.role==="family"?d.teacher_name:d.student)}</h1><p class="big sub">${d.role==="family"?"For "+esc(d.student):"With "+esc(d.teacher_name)}${d.role==="school"?". You can look, the teacher decides.":""}</p>
      ${x&&x.next_at?`<p>Next lesson: <b>${mkWhen(new Date(x.next_at))}</b></p><div class="row">${link?`<a class="b am" href="${esc(link)}" target="_blank" rel="noopener noreferrer">Join the video call</a>`:""}<a class="b ${link?"sw":"am"}" href="#/board/${x.next_class}/${Date.parse(x.next_at)}">Open the board</a></div>`:`<p class="sub">No lesson booked.</p>`}</div></div></section>
  <div class="tabs2"><div role="tablist">${tabs.map(([k,t])=>`<button role="tab" aria-selected="${MK.tab===k}" onclick="MK.tab='${k}';render()">${t}</button>`).join("")}</div></div>
  <section class="band sand tight"><div class="in">${MK.tab==="work"?mkWork(d,T):MK.tab==="goals"?mkGoals(d,T):mkNotes(d,T)}</div></section>`);
}
async function mkAct(f,args,good){ if(await mkDo(f,args,good)){ await mkRoomLoad(); return true } return false }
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
  if(MK.who!==who){ MK.who=who; MK.st=null; MK.rooms=MK.room=MK.b=MK.pick=null; MK.d={} }
  if(!A.ready||!MK.st){ if(A.ready&&!MK.loading) mkLoad(); return `<div class="sc"><section class="band"><div class="in"><p>Loading…</p></div></section></div>` }
  if(!MK.st.on) return `<div class="sc"><section class="band"><div class="in"><div class="stack"><h2>This page is not open yet</h2><p class="big sub">New tools for teachers are being prepared.</p><div><a class="b" href="#/">Go to the home page</a></div></div></div></section></div>`;
  return r==="meet"?mkMeet(a):r==="how-order"?mkOrderPage():r==="rooms"?mkRooms():r==="room"?mkRoom():r==="board"?mkBoard(a,b):mkFind();
}
const mkPrevRender = render;
render = function(){
  const on=MK_ROUTES.includes(routeName());
  if(!on){ if(MK.was){ MK.was=false; MK.rooms=null; MK.b=null; document.body.classList.remove("sc-on"); aiSchoolNoindex(false) } return mkPrevRender() }
  MK.was=true; document.body.classList.add("sc-on"); aiSchoolNoindex(true);
  const f=document.activeElement, k=f&&f.dataset&&f.dataset.k; let at=null; try{ at=k&&f.selectionStart }catch(e){}      // keep the typing place when the page redraws
  $("#app").innerHTML=mkView();
  if(k){ const n=document.querySelector(`.sc [data-k="${CSS.escape(k)}"]`); if(n){ n.focus({preventScroll:true}); try{ n.setSelectionRange(at,at) }catch(e){} } }
};
window.addEventListener("hashchange",()=>{ if(MK_ROUTES.includes(routeName())) aiSchoolNoindex(true) });
if(MK_ROUTES.includes(routeName())) render();
