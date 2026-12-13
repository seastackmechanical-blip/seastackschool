/* ---------- Live teaching: the teacher leads, speaks and works on the board (staff only, like the classroom) ----------
   For every AI teacher. A lesson can carry its own script in steps.live; without one, the script is made from the lesson's Explain and Show.
   A line: {s: step 0 or 1, say: words, see: text on the board to point at, lab: settings of the lab, ask: true when the teacher waits for an answer, mood, slow}
   The words are always written as well. The voice is the browser's own: no outside service and no cost. */
const LV = {on:false,hold:false,asked:false,n:0,key:"",run:0,mute:false,busy:false,lines:[],pre:""};
// each teacher's way of speaking; a new teacher works without a line here
const LV_VOICE = {echo:{rate:1,pitch:1.08}, vector:{rate:.93,pitch:.88}};
function lvLines(l){
  const s=(SC.st.steps||{})[l.n]||{}; if(Array.isArray(s.live)&&s.live.length) return s.live;
  const out=[{s:0,say:`${s.goal?`Today you will learn to ${s.goal}`:`Today we look at this: ${l.title}.`} Stop me whenever you like.`}], h=s.show||{}, end=t=>/[.!?"”]$/.test(t.trim())?t:t+".";
  scSplit(s.explain||l.summary).forEach(t=>out.push({s:0,say:t,see:t}));
  if(s.lab) out.push({s:1,say:"Here is something to try with your own hands. Change one thing at a time, and watch what happens."});
  else if(h.left){ if(h.intro) out.push({s:1,say:h.intro,see:h.intro}); out.push({s:1,say:`Look at the first one. ${end(h.left.text)}`,see:h.left.text},{s:1,say:`Now this one. ${end(h.right.text)}`,see:h.right.text},{s:1,say:"What is the difference between the two? Tell me in your own words.",ask:true}) }
  else scSplit(h.text).concat(scSplit(h.after)).forEach(t=>out.push({s:1,say:t,see:t}));
  if(s.hint) out.push({s:1,say:s.hint,slow:true});
  return out;
}
const lvHush = () => { LV.run++; LV.busy=false; clearTimeout(LV.timer); if(window.speechSynthesis) speechSynthesis.cancel(); T.speaking=null };
const lvOn = () => LV.on&&LV.key===SC.key;
function lvStart(){ const c=scCourse(SC.key.split("/")[0]), l=scLessonAt(SC.key); if(!c||!l) return; lvHush(); Object.assign(LV,{on:true,hold:false,asked:false,key:SC.key,lines:lvLines(l),slug:c.slug,pre:""}); lvGo(0) }
function lvStop(){ lvHush(); LV.on=LV.hold=LV.asked=false }
// after the talk the teacher keeps leading: gives the exercise aloud, and the marked answer is spoken too
function lvTell(t){ if(LV.mute||!window.speechSynthesis) return; const u=new SpeechSynthesisUtterance(t), v=LV_VOICE[LV.slug]||{}, lg=(u.lang=document.documentElement.lang||"en").slice(0,2), vs=speechSynthesis.getVoices(), me=vs.find(o=>o.localService&&o.lang.startsWith(lg))||vs.find(o=>o.localService); if(me) u.voice=me; u.rate=v.rate||1; u.pitch=v.pitch||1; speechSynthesis.speak(u) }
function lvEnd(){ lvStop(); LV.led=true; scStep(2); const l=scLessonAt(SC.key), d=scDone(), ex=(l&&l.exercises)||[], e=ex.find(x=>!d.has(l.n+":"+x.id))||ex[0]; if(e) lvTell("Now it is your turn. "+e.task+" Write your answer, and I will check it with you.") }
function lvGo(n){
  lvHush(); const x=LV.lines[n]; if(!x) return lvEnd();
  LV.n=n; LV.hold=LV.asked=false; SC.ask=false; SC.bm=null; SC.view="board"; if(SC.step!==x.s) window.scrollTo(0,0); SC.step=x.s;
  const lab=LV.lines.slice(0,n+1).filter(y=>y.lab).pop(); if(lab) SC.lab=JSON.parse(JSON.stringify(lab.lab));
  LV.busy=true; render(); lvSay(x);
}
function lvDone(x){ LV.busy=false; LV.pre=""; if(x.ask){ LV.asked=true; render(); const b=$("#lv-a"); if(b) b.focus({preventScroll:true}); return } const run=LV.run; LV.timer=setTimeout(()=>{ if(run===LV.run) lvGo(LV.n+1) },x.wait||(x.lab?1800:700)); lvMouth(false) }
function lvSay(x){
  const run=LV.run, text=LV.pre+x.say, live=f=>(...a)=>{ if(run===LV.run&&lvOn()) f(...a) }, words=text.split(/\s+/).length, v=LV_VOICE[LV.slug]||{};
  const read=()=>{ LV.timer=setTimeout(live(()=>lvDone(x)),1200+words*360) };      // without sound: time to read it
  if(LV.mute||!window.speechSynthesis) return read();
  const u=new SpeechSynthesisUtterance(text), lg=(u.lang=document.documentElement.lang||"en").slice(0,2), vs=speechSynthesis.getVoices(), me=vs.find(o=>o.localService&&o.lang.startsWith(lg))||vs.find(o=>o.localService);
  if(me) u.voice=me; u.rate=(v.rate||1)*(x.slow?.86:1); u.pitch=v.pitch||1; let began=false;
  u.onstart=live(()=>{ began=true; clearTimeout(LV.timer); lvMouth(true) });
  u.onboundary=live(e=>{ if(e.name==="word"||!e.name) lvWord(e.charIndex) });
  u.onend=live(()=>lvDone(x)); u.onerror=live(()=>{ clearTimeout(LV.timer); lvMouth(false); read() });
  speechSynthesis.speak(u); LV.timer=setTimeout(live(()=>{ if(!began){ LV.run++; speechSynthesis.cancel(); const r=LV.run; LV.timer=setTimeout(()=>{ if(r===LV.run&&lvOn()) lvDone(x) },words*360) } }),2500);   // a device without a voice
}
const lvMouth = on => { const b=$(".sc .teach"); if(b) b.classList.toggle("lv-talk",on) };
function lvWord(i){ document.querySelectorAll(".lv-words span").forEach(e=>e.classList.toggle("on",+e.dataset.i<=i&&i<+e.dataset.i+e.textContent.length)) }
// point at the part of the board the teacher speaks about; what has not been said yet stays in the background
function lvShow(){
  const box=$(".sc .canvas"); if(!box||!lvOn()||LV.hold) return; const flat=t=>t.replace(/\s+/g," ").trim(), seen=new Set();
  LV.lines.forEach((x,i)=>{ if(x.s!==SC.step||!x.see) return; const w=flat(x.see); let el=null;
    box.querySelectorAll("h2,p,li,td,tr,b,span,button,.back").forEach(e=>{ if(flat(e.textContent).includes(w)&&(!el||el.contains(e))) el=e });
    if(!el) return; const b=el.closest(".duo>div,li,.pt")||el;
    if(i===LV.n){ b.classList.remove("lv-wait"); b.classList.add("lv-now"); const r=b.getBoundingClientRect(); if(r.bottom>innerHeight-90||r.top<60) b.scrollIntoView({block:"center",behavior:scMem("still")?"auto":"smooth"}) }
    if(i<=LV.n) seen.add(b); else if(!seen.has(b)) b.classList.add("lv-wait") });
}
function lvHold(){ lvHush(); LV.hold=true; LV.asked=false; SC.ask=true; SC.said=false; render() }            // the student interrupts
function lvBack(){ LV.pre=LV.n?"Back to where we were. ":""; lvGo(LV.asked||(LV.lines[LV.n]||{}).ask?LV.n+1:LV.n) }
function lvAnswer(ev){ ev.preventDefault(); const a=($("#lv-a").value||"").trim(), q=LV.lines[LV.n].say; if(!a) return; LV.hold=true; LV.asked=false; scSend(`You asked me: ${q}\nMy answer: ${a}`) }
function lvTeach(c){
  const t=c.teacher, x=LV.lines[LV.n]||{say:""}, text=LV.pre+x.say; let i=0; Promise.resolve().then(lvShow);
  return `<div class="teach ${LV.busy&&LV.mute?"lv-talk":""}">${scFace(t,118,null,x.mood||"talk")}<div class="bub"><span>${esc(t.name)}, AI teacher, not a person</span><div class="words lv-words" aria-live="polite">${text.split(/(\s+)/).map(w=>{ const k=i; i+=w.length; return w.trim()?`<span data-i="${k}">${esc(w)}</span>`:" " }).join("")}</div>
    ${LV.asked?`<form class="stack" onsubmit="lvAnswer(event)"><label class="f">Your answer<input id="lv-a" maxlength="400" autocomplete="off" required></label><div class="row"><button class="b am s" ${scOff()?"disabled":""}>Answer</button><button type="button" class="b g s" onclick="lvGo(LV.n+1)">Carry on without answering</button></div></form>`:""}</div></div>`;
}
function lvCtl(){
  const off=LV.n<1?"disabled":"";
  if(LV.hold) return `<div class="ctl"><button type="button" class="b s" onclick="lvBack()" ${T.sending?"disabled":""}>Carry on with the lesson</button><span class="gap"></span><button type="button" class="b g s" onclick="lvStop();SC.ask=false;render()">Leave live teaching</button></div>`;
  return `<div class="ctl"><button type="button" class="b s" onclick="lvHold()">Stop, I have a question</button>${LV.busy||LV.asked?`<button type="button" class="b g s" onclick="lvPause()" ${LV.asked?"disabled":""}>Pause</button>`:`<button type="button" class="b g s" onclick="lvGo(LV.n)">Carry on</button>`}<button type="button" class="b g s" ${off} onclick="lvGo(LV.n-1)">Say the last part again</button><button type="button" class="b g s" aria-pressed="${!LV.mute}" onclick="LV.mute=!LV.mute;lvGo(LV.n)">Sound</button>
    <span class="gap"></span><span class="sub sm">Part ${LV.n+1} of ${LV.lines.length}</span><button type="button" class="b g s" onclick="lvStop();render()">Leave live teaching</button></div>`;
}
function lvPause(){ lvHush(); render() }
addEventListener("hashchange",()=>{ LV.led=false; if(LV.on) lvStop() });
document.addEventListener("visibilitychange",()=>{ if(document.hidden&&lvOn()&&!LV.hold&&!LV.asked){ lvHush(); render() } });   // nobody is watching: wait
