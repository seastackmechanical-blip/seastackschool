/* ---------- Live teaching: the teacher leads, speaks and works on the board (staff only, like the classroom) ----------
   For every AI teacher. A lesson can carry its own script in steps.live; without one, the script is made from the lesson's Explain and Show.
   A line: {s: step 0 or 1, say: words, see: text on the board to point at, lab: settings of the lab, ask: true when the teacher waits for an answer, mood, slow}
   The words are always written as well. The voice is the browser's own: no outside service and no cost. */
const LV = {on:false,hold:false,asked:false,n:0,key:"",run:0,mute:false,busy:false,lines:[],pre:"",lost:0,ease:1,ear:false,earAsk:false,hand:null};
/* ---------- Seastack Teaching Engine: classroom actions ----------
   The lesson speaks to the classroom only in these actions. The voice, the face and the board carry them out, so each of them can be replaced
   (another voice, a 3D teacher) without touching a lesson. A line of a lesson script is turned into actions by lvPlan; a script may also give its own list in "do". */
const LV_ACTS = ["SPEAK","DRAW","POINT","HIGHLIGHT","ASK","WAIT","LISTEN","DEMONSTRATE","ASSESS","ADAPT","SUMMARIZE"];
function lvPlan(x,opens){ const a=[]; if(x.adapt) a.push({act:"ADAPT",how:x.adapt}); if(opens) a.push({act:"DRAW",step:x.s}); if(x.lab) a.push({act:"DEMONSTRATE",set:x.lab}); if(x.see) a.push({act:"POINT",at:x.see},{act:"HIGHLIGHT",at:x.see}); a.push({act:x.sum?"SUMMARIZE":"SPEAK",say:x.say,slow:!!x.slow}); if(x.ask) a.push({act:"ASK"},{act:"LISTEN"}); else a.push({act:"WAIT",ms:x.wait||(x.lab?1800:700)}); return a }
// a script line written as actions becomes the same kind of line as every other
function lvNorm(x){ if(!Array.isArray(x.do)) return x; const g=k=>x.do.find(a=>a.act===k)||{}, sp=x.do.find(a=>a.act==="SPEAK"||a.act==="SUMMARIZE")||{}; return {...x,say:sp.say||x.say||"",slow:sp.slow||x.slow,see:g("POINT").at||g("HIGHLIGHT").at||x.see,lab:g("DEMONSTRATE").set||x.lab,ask:x.do.some(a=>a.act==="ASK")||x.ask,wait:g("WAIT").ms||x.wait,sum:sp.act==="SUMMARIZE"} }
/* ---------- the director: turns a REAL reply of the AI teacher into classroom actions ----------
   It uses only what the AI really sent: the words, the drawing, the marking, the step and whether the student is lost. No extra AI call and no cost.
   It knows nothing about the 3D figure or the voice. Both only receive the actions. */
const LV_SMALL = new Set("about after again also because been before being both came could does each even every first from give have here into just know let like look made make many more most much must need next only other over same should some such take tell than that their them then there these they thing this those very want well were what when where which while will with would your you're write answer show shows example good right".split(" "));
const lvKey = t => new Set((String(t).toLowerCase().match(/[a-z][a-z'-]{3,}|\d+(?:[.,]\d+)*/g)||[]).map(w=>w.replace(/(?:'s|s|ing|ed)$/,"")).filter(w=>w.length>1||/\d/.test(w)).filter(w=>!LV_SMALL.has(w)));
// which part of the board is this sentence about? -1 = none, or not clear enough
const LV_NTH={first:0,second:1,third:2,fourth:3,fifth:4};
function lvMatch(say,parts){ if(/^\s*(?:(?:very |a )?good (?:question|try|start|point|idea)|great(?: question)?|well done|yes|no|sure|of course|no problem|close|sorry)\b[^.!?]{0,14}[.!?]*\s*$/i.test(say)) return -1;       // a few words of courtesy are about nothing on the board
  if(/^\s*(?:now|next|then)?,?\s*(?:now |next )?(?:try|is|ready|let's go on|there is one)\b|^\s*next\b|^\s*(?:now try|write|work out|think of|imagine|hello|hi)\b/i.test(say)||/\?["”’)]*\s*$/.test(say)) return -1;       // the next exercise, a comparison, a greeting - or a question: pointing there would give the answer away
  const o=/\b(?:the|a) (first|second|third|fourth|fifth|last) (?:request|one|question|step|part|line|row|message|version|fact)\b|\bstep (\d)\b/i.exec(say); if(o&&parts.length>1){ const n=o[2]?+o[2]-1:o[1].toLowerCase()==="last"?parts.length-1:LV_NTH[o[1].toLowerCase()]; if(n<parts.length) return n }
  const s=lvKey(say), K=parts.map(lvKey); if(K.filter(k=>k.size===1&&s.has([...k][0])).length>2) return -1;      // several cells at once: pointing at one would be wrong
  let best=-1, top=0, second=0;
  K.forEach((k,i)=>{ let n=0; k.forEach(w=>{ if(s.has(w)) n+=1/K.filter(o=>o.has(w)).length }); n/=Math.sqrt(Math.max(1,Math.min(k.size,9))); if(n>top){ second=top; top=n; best=i } else if(n>second) second=n });
  return top>=.3&&top>second*1.15?best:-1 }
function lvDirect(m){ const k=m.check_result||{}, parts=lvParts(String(m.body||"")).filter(p=>p.trim()), out=[]; let off=0;
  parts.forEach((p,i)=>{ const a=[], first=i===0, last=i===parts.length-1, q=/\?["”’)]*\s*$/.test(p);
    if(m.fixed) a.push("CARE");                                                             // a fixed safety text: calm, no teaching gestures
    else { if(first&&k.board) a.push("DRAW"); if(first&&k.exercise) a.push(k.passed?"PRAISE":"CARE"); if(first&&!k.exercise&&k.learner==="lost") a.push("ADAPT"); if(first&&!k.exercise&&k.learner==="ready") a.push("PRAISE");
      a.push(q?"ASK":(last&&k.step===5)||/^\s*(?:to sum up|in short|so,? remember|remember)\b/i.test(p)?"SUMMARIZE":"SPEAK") }
    out.push({say:p,off,acts:a}); off+=p.length });
  return out }
const lvSpans = text => { let i=0; return String(text).split(/(\s+)/).map(w=>{ const k=i; i+=w.length; return w.trim()?`<span data-i="${k}">${esc(w)}</span>`:" " }).join("") };
const lvSpots = () => { const b=$(".sc .canvas"); return b?[...b.querySelectorAll(".draw,td,.pt,.duo>div,.bars>div,ol.flow>li,ul.ideas>li,.check li,li,pre.code")].filter((e,i,A1)=>e.textContent.trim()&&!A1.some(o=>o!==e&&e.contains(o)&&!/^PRE$/.test(o.tagName))):[] };
// a part of the board that is out of sight comes into view before the teacher points at it; never while the student is typing
const lvTop = () => { const t=scNarrow.matches&&$(".sc .teach"); return t&&getComputedStyle(t).position==="sticky"?t.offsetHeight+10:60 };       // on a phone the teacher and the words stay at the top
const lvSee = e => { if(/^(?:INPUT|TEXTAREA|SELECT)$/.test((document.activeElement||{}).tagName||"")) return; const r=e.getBoundingClientRect(), s=e.closest(".scroll"), q=s&&s.getBoundingClientRect(); if(r.top<lvTop()||r.bottom>innerHeight-(scNarrow.matches?80:20)||(q&&(r.left<q.left||r.right>q.right+1))) e.scrollIntoView({block:"nearest",inline:"center",behavior:"instant"}); if(LV.d3) lv3Follow() };
const lv3At = r => ({x:r.left+Math.min(r.width*.06,5),y:r.top+Math.min(r.height/2,26)});       // the finger stops where the text begins, so the hand never covers the words
const lvUnmark = () => document.querySelectorAll(".sc .lv-now").forEach(e=>e.classList.remove("lv-now"));
// the reply is performed: first the drawing, piece by piece, then each sentence with its own movement
async function lvPerform(id){
  const m=T.msgs.find(x=>x.id===id); if(!m) return; lvHush(); const run=LV.run, ok=()=>run===LV.run&&SC.said&&routeName()==="classroom", plan=lvDirect(m), wait=ms=>new Promise(r=>{ LV.timer=setTimeout(r,ms) }); LV.perf=id; LV.plan=[]; if(lvOn()&&!LV.asked&&!LV.hold){ LV.hold=true; lvNote("INTERRUPT",{how:"question during part "+(LV.n+1)}) } render(); const still=scMem("still");
  if(plan[0]&&plan[0].acts.includes("DRAW")){ const els=lvSpots(); if(els.length){ if(!still) els.forEach(e=>e.classList.add("lv-hid")); lv3("DRAW"); for(const e of els){ if(!ok()) break; const r=e.getBoundingClientRect(); lv3("POINT",{x:r.left+Math.min(r.width*.7,180),y:r.top+Math.min(r.height/2,30)}); e.classList.remove("lv-hid"); await wait(still?0:Math.min(700,180+e.textContent.length*9,9000/els.length)) } els.forEach(e=>e.classList.remove("lv-hid")) } }
  for(const x of plan){ if(!ok()) return; lvUnmark(); const spots=lvSpots(), i=x.acts.includes("CARE")&&m.fixed?-1:lvMatch(x.say,spots.map(e=>e.textContent)), acts=x.acts.filter(a=>a!=="DRAW"), main=acts[acts.length-1];
    if(i<0) lv3("HOME"); lv3("LINE",[{act:i>=0&&main!=="ASK"?"POINT":main==="SUMMARIZE"?"SUMMARIZE":"SPEAK"}]); acts.forEach(a=>{ if(a!=="SPEAK"&&a!=="SUMMARIZE") lv3(a) });
    if(i>=0){ lvSee(spots[i]); spots[i].classList.add("lv-now"); const r=spots[i].getBoundingClientRect(); if(main!=="ASK") lv3("POINT",lv3At(r)) }
    LV.plan.push({say:x.say.trim(),acts:(x.acts.concat(i>=0?["POINT"]:[])),at:i>=0?spots[i].textContent.trim().slice(0,60):""}); lvNote(acts.join("+")+(i>=0?"+POINT":""),{real:true});
    await new Promise(done=>{ LV.perfDone=done; lvSay({say:x.say,off:x.off,ok,end:done,asks:main==="ASK"}) }); if(!ok()) return; lvMouth(false); if(main==="ASK") lv3("ASK"); await wait((main==="ASK"?650:260)/lvRate()) }
  if(!ok()) return; lvUnmark(); LV.perf=null; const c=m.check_result||{}; lv3(/\?["”’)]*\s*$/.test(m.body)?"LISTEN":"WAIT"); if(c.exercise&&(LV.led||lvOn())) lvSum();
}
/* ---------- 3D teacher (test, staff only). The figure only receives classroom actions; see avatar.js ---------- */
const LV3_FILE = "vendor/3d/model/teacher-test.vrm", lv3Can = () => (/^(localhost|127\.0\.0\.1)$/.test(location.hostname)||A.staffer)&&!scLite();
const lv3 = (a,m) => { if(LV.d3&&window.LV3D&&LV3D.ready){ try{ LV3D.act(a,m) }catch(e){} } };
// the figure's file: on the PC from disk, on the site from the private store that only staff can open. Each teacher may have an own figure (page.style.figure) and own liveliness (page.style.energy).
async function lv3Url(){ if(/^(localhost|127\.0\.0\.1)$/.test(location.hostname)) return LV3_FILE; const f=String(lvStyle().figure||"teacher-test.vrm").replace(/[^a-z0-9.-]/gi,""); if((LV.d3Files||{})[f]) return LV.d3Files[f]; const r=await sb.storage.from("staff-files").download(f); if(r.error||!r.data) throw new Error("Only staff can open this figure."); LV.d3Files=LV.d3Files||{}; return LV.d3Files[f]=URL.createObjectURL(r.data) }
// on a wide screen the teacher stands beside the board and walks to it; on a phone the teacher stays in the corner and points
const lv3Wide = () => matchMedia("(min-width:1000px)").matches;
const lv3Place = () => { const h=$(".sc .lv3d"); if(!h||!window.LV3D) return; const w=h.classList.contains("lv3w"), sig=w+"x"+h.clientWidth+"x"+h.clientHeight; if(sig!==LV.d3Sig){ LV3D.view(w?"stage":LV.d3View||"upper"); LV3D.place(h); const b=$(".sc .canvas"), r=h.getBoundingClientRect(), left=b?(b.getBoundingClientRect().left+parseFloat(getComputedStyle(b).paddingLeft)-r.left)/r.width:.3; LV3D.stage(w,left*.46,left*.68); LV.d3Sig=sig } else LV3D.place(h); lv3Follow() };
// a board taller than the screen: the teacher stays in the part that the student sees
function lv3Follow(){ const h=$(".sc .lv3w"), b=$(".sc .canvas"); if(!h||!b) return; const foot=h.closest(".teach").getBoundingClientRect().top+26, up=Math.max(0,Math.min(foot-innerHeight+8,foot-b.getBoundingClientRect().top-h.offsetHeight)); h.style.transform=up?`translateY(${-Math.round(up)}px)`:"" }
addEventListener("scroll",()=>{ if(LV.d3&&!LV.d3Fl){ LV.d3Fl=true; requestAnimationFrame(()=>{ LV.d3Fl=false; lv3Follow() }) } },{passive:true});
addEventListener("resize",()=>{ if(LV.d3&&routeName()==="classroom"){ clearTimeout(LV.d3Rs); LV.d3Rs=setTimeout(render,300) } });
const lv3Calm = () => !!scMem("still")||matchMedia("(prefers-reduced-motion:reduce)").matches;
const lv3Again = () => { if(!LV.d3&&!LV.d3No&&scMem("d3")&&lv3Can()&&routeName()==="classroom") Promise.resolve().then(()=>{ if(!LV.d3&&!LV.d3No&&routeName()==="classroom") lv3Turn() }) };      // the student's choice of classroom is remembered; after a failure it is not tried again in this visit
const lvFace = (t,size,mood) => { lv3Again(); if(LV.d3&&!scLite()&&window.LV3D&&LV3D.ready){ LV3D.calm(lv3Calm()); Promise.resolve().then(lv3Place); if(mood==="think") lv3("ASSESS"); else if(mood==="happy"&&LV.mood3!=="happy") lv3("PRAISE"); LV.mood3=mood; return `<div class="lv3d ${lv3Wide()?"lv3w":""}" aria-hidden="true"></div>` } return scFace(t,size,null,mood) };
function lv3Off(why){ LV.d3=LV.d3Wait=false; LV.d3Sig=""; LV.d3Run=(LV.d3Run||0)+1; LV.d3Why=why||""; if(why) LV.d3No=true; if(window.LV3D) LV3D.free(); if(routeName()==="classroom") render() }          // the lesson, the voice, the words and the board go on without the figure
function lv3Turn(){ if(LV.d3){ scMem("d3",""); return lv3Off() } scMem("d3","1"); LV.d3No=false; LV.d3=true; LV.d3Why=""; const mine=LV.d3Run=(LV.d3Run||0)+1, gone=()=>mine!==LV.d3Run;
  LV.d3Wait=true; render();
  Promise.all([import("./avatar.js?v=9"),lv3Url()]).then(([m,u])=>{ if(gone()) throw new Error("stopped"); window.LV3D=m.default; return m.default.load(u,{hide:lvStyle().figure_hide||["robo_arm"]}) }).then(a=>{ a.onfail=()=>lv3Off("The 3D teacher stopped on this device. The lesson goes on with the drawn teacher."); a.persona(lvStyle()); LV.d3Wait=false; render(); lv3("LINE",LV.acts) }).catch(e=>{ if(!gone()) lv3Off("The 3D teacher could not start on this device. The drawn teacher is used.") }) }
function lv3View(){ const v=["upper","full","board"], n=v[(v.indexOf(LV.d3View||"upper")+1)%3]; LV.d3View=n; LV3D.view(n); render() }
addEventListener("hashchange",()=>{ if(LV.d3&&!/^#\/classroom/.test(location.hash)) lv3Off() });        // leaving the classroom gives the memory back
// the student writes an answer: the teacher stops asking and listens
function lv3Hear(){ if(LV.d3&&window.LV3D&&LV3D.ready&&LV3D.state().pose!=="listen") lv3("LISTEN") }
const lvNote = (act,more) => { (LV.log=LV.log||[]).push({at:Date.now(),n:LV.n,act,...more}); if(LV.log.length>400) LV.log.shift() };
// each teacher's way of speaking; a new teacher works without a line here
// Each teacher's identity is data, kept with the course (page.style), never written into the engine: rate and pitch of the voice, patience (how soon the teacher slows down, how long it waits), and the teacher's own phrases.
const lvStyle = () => { const c=scCourse((LV.key||SC.key||"").split("/")[0]); return (c&&c.page&&c.page.style)||{} };
function lvLines(l){
  const s=(SC.st.steps||{})[l.n]||{}; if(Array.isArray(s.live)&&s.live.length) return s.live;
  const out=[{s:0,say:`${s.goal?`Today you will learn to ${s.goal}`:`Today we look at this: ${l.title}.`} Stop me whenever you like.`}], h=s.show||{}, end=t=>/[.!?"”]$/.test(t.trim())?t:t+".";
  scSplit(s.explain||l.summary).forEach(t=>out.push({s:0,say:t,see:t}));
  // the teacher works with the tool first, one change at a time, and only then asks
  if(s.lab){ const L=s.lab;
    if(L.type==="sheet") L.choices.forEach((c,i)=>out.push({s:1,lab:{n:i},see:c.formula,say:`${i?"Now look at this formula.":"Watch the table while I try the first formula."} The result is ${c.result}. ${c.note||""}`,wait:1800}));
    else if(L.type==="code") L.colours.forEach((c,i)=>out.push({s:1,lab:{col:i},say:i?`I change one word in the code to ${c}. Now the heading on the page is ${c}.`:`In the code there is the word ${c}, and the heading on the page is ${c}.`,wait:1800}));
    if(L.type==="sheet"||L.type==="code") out.push({s:1,say:L.type==="sheet"?"These formulas use the same table and give different results. Why? Tell me in your own words.":"What did I change, and what happened on the page? Tell me in your own words.",ask:true});
    else out.push({s:1,say:"Here is something to try with your own hands. Change one thing at a time, and watch what happens."}) }
  else if(h.left){ if(h.intro) out.push({s:1,say:h.intro,see:h.intro}); out.push({s:1,say:`Look at the first one. ${end(h.left.text)}`,see:h.left.text},{s:1,say:`Now this one. ${end(h.right.text)}`,see:h.right.text},{s:1,say:"What is the difference between the two? Tell me in your own words.",ask:true}) }
  else { scSplit(h.text).concat(scSplit(h.after)).forEach(t=>out.push({s:1,say:t,see:t})); out.push({s:1,say:"Before you try alone: what would you do first? Tell me in one sentence.",ask:true}) }
  if(s.hint) out.push(/\?\s*$/.test(s.hint)?{s:1,say:`Think about this for a moment. ${s.hint}`,slow:true,wait:6000}:{s:1,say:s.hint,slow:true});      // a question needs time, even without an answer
  return out;
}
const lvHush = () => { LV.run++; LV.busy=false; LV.quiet=false; if(LV.perf){ LV.perf=null; lvUnmark(); document.querySelectorAll(".sc .lv-hid").forEach(e=>e.classList.remove("lv-hid")) } if(LV.perfDone){ const f=LV.perfDone; LV.perfDone=null; f() } LV.due=0; clearTimeout(LV.timer); clearTimeout(LV.fb); clearTimeout(LV.guard); if(window.speechSynthesis) speechSynthesis.cancel(); if(LV.audio){ try{ LV.audio.pause() }catch(e){} LV.audio=null } T.speaking=null };
/* ---------- natural voice (test, staff only): our server speaks the sentence with the voice provider; the key never comes to the browser ----------
   Anything that goes wrong (no key, monthly limit, no connection) switches this lesson back to the device voice at the same sentence. */
const LV_HEARD = new Map();
const lvNat = () => LV.nat&&!scLite()&&!LV.natOff&&!LV.mute;
async function lvAzure(text){
  if(LV_HEARD.has(text)) return new Audio(LV_HEARD.get(text));
  try{ const t0=Date.now(), r=await sb.functions.invoke("teacher-voice",{body:{text,voice:lvStyle().azure_voice}}), b=r.data;
    if(!(b instanceof Blob)||!/^audio\//.test(b.type)){ let why=b&&b.reason; if(!why&&r.error&&r.error.context){ try{ why=(await r.error.context.json()).reason }catch(e){} } LV.natWhy=why||"no answer"; return null }
    const u=URL.createObjectURL(b); LV_HEARD.set(text,u); lvNote("VOICE",{ms:Date.now()-t0,chars:text.length}); return new Audio(u) }catch(e){ LV.natWhy="no connection"; return null }
}
const lvOn = () => LV.on&&LV.key===SC.key;
// the opening changes with the student: what was done last time, and whether this lesson is new or a second visit
function lvOpen(l){
  const d=scDone(), all=((SC.st&&SC.st.state.lessons)||[]).filter(x=>x.tutor===l.tutor), prev=all.find(x=>x.pos===l.pos-1), ex=l.exercises||[], got=ex.filter(e=>d.has(l.n+":"+e.id)).length;
  if(ex.length&&got===ex.length) return {s:0,say:`Good to see you again. You have already finished this lesson, so this is a second look. I will go through it once more, and you stop me where it was not clear.`,mood:"happy"};
  if(got) return {s:0,say:`Welcome back. You have done ${got} of the ${ex.length} exercises in this lesson. Let us look at the idea once more, and then you finish the rest.`};
  if(!prev) return null;
  const pg=((SC.st.steps||{})[prev.n]||{}).goal; return {s:0,adapt:"greeting from the record",say:scLessonDone(prev,d)?`Good to see you again. Last time you finished ${prev.title}.${pg?` You showed that you can ${pg.replace(/\.$/,"")}.`:""} Today builds on it.`:`Good to see you again. Last time we started ${prev.title}, and you still have work open there. We can go on today, and you can return to it later.`,mood:"happy"};
}
const lvRate = () => (+scMem("lv-speed")||1)*LV.ease;
function lvSpeed(){ const now=+scMem("lv-speed")||1; scMem("lv-speed",now===1?"0.85":now<1?"1.15":""); lvGo(LV.n) }
const lvAt = () => Math.max(0,+scMem("lv-at:"+SC.key)||0);
function lvStart(resume){ const c=scCourse(SC.key.split("/")[0]), l=scLessonAt(SC.key); if(!c||!l) return; lvHush(); if(!resume||!scMem("lv-sit:"+SC.key)) scMem("lv-sit:"+SC.key,String(Date.now())); /* a new sitting: the closing summary speaks only about this one */ const o=lvOpen(l), at=resume?lvAt():0; Object.assign(LV,{on:true,hold:false,asked:false,key:SC.key,lines:(o?[o]:[]).concat(lvLines(l)).map(lvNorm),slug:c.slug,pre:at?"Welcome back. We stopped here. ":"",lost:0,ease:1,hand:null,told:-1,t0:Date.now(),log:[]}); lvGo(Math.min(at,LV.lines.length-1)) }
// twice "say it again" or "stop": the teacher slows down without being asked
function lvLost(){ const st=lvStyle(); if(++LV.lost===(st.slow_after||2)&&LV.ease===1){ LV.ease=.88; LV.pre=(st.say_slower||"I will go a little slower now.")+" "; lvNote("ADAPT",{how:"slower"}) } }
function lvAgain(){ lvLost(); lvGo(LV.n-1) }
function lvStop(){ lvHush(); lvEar(false); LV.on=LV.hold=LV.asked=LV.earAsk=false }
// after the talk the teacher keeps leading: gives the exercise aloud, and the marked answer is spoken too
function lvVoice(t,rate){ const u=new SpeechSynthesisUtterance(t), v=lvStyle(), lg=(u.lang=document.documentElement.lang||"en").slice(0,2), vs=speechSynthesis.getVoices(), me=vs.find(o=>o.localService&&o.lang.startsWith(lg))||vs.find(o=>o.localService); if(me) u.voice=me; u.rate=rate||(v.rate||1)*lvRate(); u.pitch=v.pitch||1; return u }
function lvTell(t){ if(LV.mute) return; if(LV.d3){ lvHush(); const run=LV.run; LV.quiet=true; lv3("LINE",[{act:"SPEAK"}]); return lvSay({say:t,ok:()=>run===LV.run,end:()=>{ LV.quiet=false; lvMouth(false); lv3("WAIT") }}) } LV.heard=t; const dev=()=>{ if(window.speechSynthesis) speechSynthesis.speak(lvVoice(t)) }; if(lvNat()&&t.length<=1200) lvAzure(t).then(a=>{ if(!a) return dev(); if(window.speechSynthesis) speechSynthesis.cancel(); a.play().catch(dev) }); else dev() }
// the end of a lesson: what the student's own marked work shows. Only from the recorded marks, never from the AI's opinion, so it cannot contradict them.
// marks of this sitting only; earlier sittings stay in the record but do not shape today's summary
const lvSitting = () => { const since=+scMem("lv-sit:"+SC.key)||0; return scMarked().filter(m=>!since||!m.created_at||Date.parse(m.created_at)>=since-2000) };
function lvReview(l){
  const s=((SC.st&&SC.st.steps)||{})[l.n]||{}, next=((SC.st&&SC.st.state.lessons)||[]).find(x=>x.tutor===l.tutor&&x.pos===l.pos+1), ids=(l.exercises||[]).map(e=>e.id), strong=[], later=[];
  ids.forEach(id=>{ const a=lvSitting().filter(m=>m.check_result.exercise===id).map(m=>m.check_result), end=a.findIndex(scPassed); if(end<0) return;
    (a[end].criteria||[]).forEach(c=>(a.slice(0,end).some(k=>(k.criteria||[]).some(x=>x.name===c.name&&!x.met))?later:strong).push(c.name)) });
  const news=lvSitting().map(m=>m.check_result).filter(k=>k.exercise==="challenge"), fresh=news.length&&scPassed(news[news.length-1])?news.length:0;
  return {goal:s.goal?s.goal.replace(/\.$/,""):"",keep:scSplit(s.explain||l.summary||""),strong,later,fresh,next,nextGoal:next?((((SC.st&&SC.st.steps)||{})[next.n]||{}).goal||""):""};
}
const lvList = a => a.map(x=>x.replace(/[.]$/,"")).join("; ");
function lvReviewHtml(l){ const r=lvReview(l), li=a=>`<ul class="need">${a.map(x=>`<li>${esc(x)}</li>`).join("")}</ul>`;
  return `<div class="stack" id="lv-review">${r.goal?`<p class="big">You worked on this: ${esc(r.goal)}.</p>`:""}<h3>Keep this in mind</h3>${li(r.keep)}${r.strong.length?`<h3>Right at your first try</h3>${li(r.strong)}`:""}${r.later.length?`<h3>Needed another try. Practise this</h3>${li(r.later)}`:""}${r.fresh?`<p class="done">You also used the skill in a new situation without help${r.fresh>1?`, at try ${r.fresh}`:""}.</p>`:""}${r.next?`<p class="sub">Next lesson: ${esc(r.next.title)}${r.nextGoal?`. You will learn to ${esc(r.nextGoal.replace(/\.$/,""))}`:""}.</p>`:""}</div>` }
function lvReviewSay(l){ const r=lvReview(l); return `That was this lesson. ${r.goal?`You worked on this: ${r.goal}. `:""}Keep this in mind. ${r.keep.slice(0,2).join(" ")} ${r.strong.length?`This was right at your first try: ${lvList(r.strong.slice(0,2))}. `:""}${r.later.length?`This needed another try, so practise it once more: ${lvList(r.later.slice(0,2))}. `:""}${r.fresh?"You also used the skill in a new situation, without help. ":""}${r.next?`Next time: ${r.next.title}.`:"This was the last lesson of the course."}` }
// when the work is marked: say where the student stands and what comes next
function lvSum(){ const l=scLessonAt(SC.key); if(!l||!LV.led) return; const d=scDone(), ex=l.exercises||[], got=ex.filter(e=>d.has(l.n+":"+e.id)).length, last=scLast(), k=(last&&last.check_result)||{}, no=last&&!scPassed(k), miss=(k.criteria||[]).find(c=>!c.met); lvNote("SUMMARIZE");
  if(last&&k.exercise==="challenge"&&scPassed(k)){ const run=LV.run; LV.timer=setTimeout(()=>{ if(run!==LV.run||document.hidden) return; lvNote("SUMMARIZE",{how:"lesson, after the new situation"}); lvTell(lvReviewSay(l)) },4000); return }       // the new situation is passed: the teacher closes the lesson
  if(ex.length&&got===ex.length&&!no&&!SC.scene){ const run=LV.run; LV.timer=setTimeout(()=>{ if(run!==LV.run||SC.step!==3||document.hidden) return; scStep(4); lvNote("SUMMARIZE",{how:"lesson"}); lvTell(lvReviewSay(l)) },3500); return }       // time to read the marking, then the teacher closes the lesson
  if(ex.length&&got===ex.length&&!no) return lvTell("That was the last exercise. One thing is left: a new situation in the step Improve. There you work alone.");
  lvTell(no?`This one is not there yet. Take your time.${miss&&k.exercise!=="challenge"?" Read my question on the board, then try again in your own words.":""}`:`That is ${got} of ${ex.length} exercises done.`) }
function lvEnd(){ scMem("lv-at:"+LV.key,""); lvStop(); LV.led=true; const l=scLessonAt(SC.key), d=scDone(), ex=(l&&l.exercises)||[], e=ex.find(x=>!d.has(l.n+":"+x.id))||ex[0]; if(e) SC.ex=e.id; scStep(2); lvNote("ASSESS",{how:"exercise"}); if(e) lvTell("Now it is your turn. "+e.task+" Write your answer, and I will check it with you.") }
function lvGo(n){
  lvHush(); const x=LV.lines[n]; if(!x) return lvEnd();
  LV.n=n; LV.due=0; LV.hold=LV.asked=false; SC.ask=false; SC.bm=null; SC.view="board"; if(SC.step!==x.s) window.scrollTo(0,0); SC.step=x.s;
  const lab=LV.lines.slice(0,n+1).filter(y=>y.lab).pop(); if(lab) SC.lab=JSON.parse(JSON.stringify(lab.lab));
  LV.acts=x.do||lvPlan(x,!n||LV.lines[n-1].s!==x.s); LV.acts.forEach(a=>lvNote(a.act)); lv3("LINE",LV.acts); scMem("lv-at:"+LV.key,String(n));
  LV.busy=true; render(); lvSay(x);
}
/* ---------- a quiet student ----------
   Silence is never a wrong answer. The classroom looks at what the student is doing: thinking about a question, reading a task, writing, away, or without a connection.
   Help is offered at most twice for one question or task, and only the student's own press asks the AI. Times in seconds; a teacher may have others in page.style.wait_for. */
const LV_WAIT = {think:40,read:75,write:90,alone:150,away:300,held:90};
const lvWaitFor = k => (({...LV_WAIT,...(lvStyle().wait_for||{})})[k]||60)*1000;
LV.w={key:"",from:0,offers:0,more:1,box:""};
function lvDoing(){ if(routeName()!=="classroom"||T.sending||SC.ask) return ""; if(LV.hold) return lvOn()&&!LV.busy&&!LV.perf?"held":""; if(lvOn()) return LV.asked?"think":""; if(!LV.led) return ""; if(SC.step===4&&SC.scene) return "alone"; return SC.step===2?($(".sc .canvas textarea")||{value:""}).value.trim()?"write":"read":"" }
const LV_BOX = {think:"Take your time. A short answer is fine.",read:"Take your time with this task. Shall I help you start?",write:"You have started, good. Go on, or choose what would help.",alone:"Take the time you need. This one is for you alone, so I cannot help with it.",away:"I am waiting for you. Everything you wrote is kept.",held:"We are paused. Carry on when you are ready, or tell me what is not clear.",offline:"The connection is lost. Your words are kept on this device, and we go on when it is back."};
function lvWaitHtml(){ const b=LV.w.box; if(!b) return ""; const q=(t,f)=>`<button type="button" class="b g s" onclick="${f}">${t}</button>`, go=q("Continue when I am ready","lvMore(0)");
  return `<p class="sm">${LV_BOX[b]}</p>${b==="offline"?"":`<div class="row">${b==="away"?q("I am back","lvMore(1)"):b==="alone"?q("I need more time","lvMore(2)")+go:b==="held"?q("Carry on with the lesson","lvMore(0);lvBack()")+q("I still do not follow","lvMore(0);scSend('I still do not understand this.')")+q("I need more time","lvMore(2)"):q("I need more time","lvMore(2)")+q("Give me a hint","lvHelp('Please give me a small hint.')")+q("Explain it differently","lvHelp('Please explain it differently.')")+q("Show another example","lvHelp('Please show me another example on the board.')")+go}</div>`}` }
const lvWaitBox = () => `<div id="lv-wait" class="stack" role="status" ${LV.w.box?"":"hidden"}>${lvWaitHtml()}</div>`;
function lvBox(b){ if(LV.w.box===b) return; LV.w.box=b; const e=$("#lv-wait"); if(e){ e.innerHTML=lvWaitHtml(); e.hidden=!b } if(b) lvNote("ADAPT",{how:"quiet student: "+b}) }
function lvMore(n){ const w=LV.w; w.from=Date.now(); if(n) w.more*=n; else w.offers=9; lvBox(""); const b=$("#lv-a")||$(".sc .canvas textarea"); if(b) b.focus({preventScroll:true}) }
// help with a question of the live lesson comes back to the same question, so the student still answers it alone
function lvHelp(t){ if(T.sending) return; const l=scLessonAt(SC.key), live=lvOn()&&LV.asked, e=!live&&l&&((l.exercises||[]).find(x=>x.id===SC.ex)||(l.exercises||[])[0]), q=live?LV.lines[LV.n].say:""; LV.w.from=Date.now(); lvBox(""); if(live){ LV.hold=true; LV.asked=false } scSend(t+(live?` I am thinking about your question: ${q}`:e?` I am working on exercise ${e.id}.`:"")) }
function lvTick(){
  const w=LV.w, now=Date.now(), kind=lvDoing(); if(routeName()!=="classroom") return;
  if(lvOn()&&!LV.busy&&!LV.asked&&!LV.hold&&!LV.perf&&!document.hidden&&navigator.onLine&&LV.due&&LV.dueRun===LV.run&&LV.dueN===LV.n&&now>LV.due+4000){ lvNote("ADVANCE",{how:"recovery: part "+(LV.n+1)+" was spoken, its timer was lost"}); LV.due=0; lvGo(LV.n+1); return }       // a step that was lost by the device never leaves the class waiting
  if(!navigator.onLine&&(LV.led||lvOn())){ if(w.box!=="offline"){ if(lvOn()&&!LV.asked&&!LV.hold){ lvHush(); LV.off=true; render() } lvBox("offline") } return }
  if(w.box==="offline"){ w.from=now; lvBox(""); if(LV.off){ LV.off=false; if(lvOn()&&!LV.hold){ LV.pre="The connection is back. "; lvGo(LV.n) } } return }
  if(!kind){ if(w.box) lvBox(""); w.key=""; return }
  const key=SC.key+":"+(kind==="held"?"h"+LV.n:lvOn()?"q"+LV.n:kind==="alone"?"new":SC.ex); if(key!==w.key){ Object.assign(w,{key,from:now,offers:0,more:1}); lvBox(""); return }
  if(LV.busy||LV.perf||LV.quiet||LV.audio||(window.speechSynthesis&&speechSynthesis.speaking)){ w.from=now; return }       // the teacher is still talking
  const idle=now-w.from; if(document.hidden||idle>lvWaitFor("away")){ if(idle>lvWaitFor("away")) lvBox("away"); return }            // nobody is looking: no words, no voice
  if(!w.box&&w.offers<2&&idle>lvWaitFor(kind)*w.more){ w.offers++; lvBox(kind); if(kind==="think"||kind==="read") lvTell(lvStyle().say_wait||LV_BOX[kind]) } }       // never speak into someone's writing
setInterval(lvTick,1000);
["input","keydown","pointerdown","wheel","touchstart"].forEach(n=>document.addEventListener(n,e=>{ const w=LV.w; if(!w.key||(e.target.closest&&e.target.closest("#lv-wait"))) return; w.from=Date.now(); if(w.box&&w.box!=="offline"&&(n==="input"||w.box==="away")) lvBox("") },{passive:true}));
function lvDone(x){ LV.busy=false; LV.pre=""; if(x.ask){ LV.asked=true; lv3("TALK",false); lv3("ASK"); render(); const b=$("#lv-a"); if(b) b.focus({preventScroll:true}); return } const run=LV.run, w=(LV.acts||[]).find(a=>a.act==="WAIT")||{}, ms=(w.ms||700)*(lvStyle().wait||1)/lvRate(); LV.due=Date.now()+ms; LV.dueRun=run; LV.dueN=LV.n; LV.timer=setTimeout(()=>{ if(run===LV.run&&LV.due){ LV.due=0; lvNote("ADVANCE",{how:"part "+(LV.n+1)+" spoken"}); lvGo(LV.n+1) } },ms); lvMouth(false); lv3("WAIT") }
// sentences; a point inside a number (12.50), an address or "1." at the start of a line does not end one
const lvParts = t => (String(t).match(/[\s\S]+?(?:[.!?]+["”’)]*(?=\s|$)\s*|$)/g)||[String(t)]).reduce((a,p)=>{ if(a.length&&/(?:^|\s)(?:\d+|[A-Za-z]|e\.g|i\.e|etc|vs|Mr|Mrs|Ms|Dr)\.\s*$/.test(a[a.length-1])&&!/\S[^\S\n]+\S*\d+\.\s*$/.test(a[a.length-1])) a[a.length-1]+=p; else a.push(p); return a },[]);
function lvSay(x){
  const run=LV.run, text=(x.ok?"":LV.pre)+x.say, ok=x.ok||(()=>run===LV.run&&lvOn()), end=()=>(x.end||lvDone)(x), base=x.off||0, v=lvStyle(), rate=(v.rate||1)*(x.slow?.86:1)*lvRate(), count=t=>t.trim().split(/\s+/).length;
  const read=t=>{ LV.timer=setTimeout(()=>{ if(ok()) end() },((x.ok?250:1200)+count(t)*360)/lvRate()); if(x.ok&&LV.d3){ lvMouth(true); const ws=[...t.matchAll(/\S+/g)]; let w=0; const go=()=>{ if(ok()&&w<ws.length){ lvWord(base+ws[w++].index,ws[w-1][0]); setTimeout(go,360/lvRate()) } }; go() } };      // without sound: time to read it
  LV.heard=text; if(LV.mute||!window.speechSynthesis) return read(text);
  const parts=lvParts(text); let at=0, i=0, began=false;
  const next=()=>{ if(!ok()) return; const p=parts[i++]; if(p===undefined) return end();
    if(lvNat()){ const off=at, back=()=>{ if(!ok()) return; LV.natOff=true; at=off; i--; render(); next() }; at+=p.length;
      return void lvAzure(p.trim()).then(a=>{ if(!ok()) return; if(!a) return back(); LV.audio=a; a.playbackRate=Math.min(1.4,Math.max(.7,rate)); const starts=[...p.matchAll(/\S+/g)].map(m=>m.index), len=p.trim().length;
        a.onplaying=()=>{ if(ok()){ began=true; clearTimeout(LV.timer); lvMouth(true) } };
        a.ontimeupdate=()=>{ if(ok()&&a.duration){ const c=a.currentTime/a.duration*len; { const s0=starts.filter(s=>s<=c).pop()||0; lvWord(base+off+s0,p.slice(s0).split(/\s/)[0]) } } };
        a.onended=()=>{ if(!ok()) return; if(i<parts.length){ lvMouth(false); LV.timer=setTimeout(next,(/\?["”’)]*\s*$/.test(p)?720:300)/lvRate()) } else next() };
        a.onerror=back; a.play().catch(back) }) }
    const off=at, u=lvVoice(p.trim(),rate); at+=p.length;
    let on=false, t0=Date.now(); const want=(600+count(p)*430)/rate, done=f=>{ clearTimeout(LV.guard); if(f) return f(); };
    LV.guard=setTimeout(()=>{ if(!ok()) return; lvNote("SPEECH",{how:"end missing, part "+(LV.n+1)+" shown as text"}); speechSynthesis.cancel(); lvMouth(false); i=parts.length; read(parts.slice(parts.indexOf(p)+1).join("")||" ") },want*2+4000);
    u.onstart=()=>{ if(!ok()) return; began=on=true; t0=Date.now(); clearTimeout(LV.fb); lvMouth(true) };       // only its own check: a late start must never cancel the next step
    u.onboundary=e=>{ if(ok()&&(e.name==="word"||!e.name)) lvWord(base+off+e.charIndex,p.slice(e.charIndex).split(/\s/)[0]) };
    u.onend=()=>{ if(!ok()) return; clearTimeout(LV.guard); if(!on||Date.now()-t0<want*.25){ lvNote("SPEECH",{how:"ended without speaking, part "+(LV.n+1)+" shown as text"}); lvMouth(false); i=parts.length; return read(parts.slice(parts.indexOf(p)).join("")) } if(i<parts.length){ lvMouth(false); LV.timer=setTimeout(next,(/\?["”’)]*\s*$/.test(p)?720:300)/lvRate()) } else next() };
    u.onerror=()=>{ if(!ok()) return; clearTimeout(LV.guard); clearTimeout(LV.timer); lvMouth(false); read(parts.slice(i-1).join("")) };
    speechSynthesis.speak(u);
    if(i===1) LV.fb=setTimeout(()=>{ if(ok()&&!began){ if(x.ok){ speechSynthesis.cancel(); i=parts.length; return read(text) } LV.run++; speechSynthesis.cancel(); const r=LV.run; LV.timer=setTimeout(()=>{ if(r===LV.run&&(x.ok||lvOn())) end() },count(text)*360) } },2500);   // a device without a voice
  };
  next();
}
/* ---------- speaking to the teacher: the browser's own speech service turns the voice into text; nothing is recorded by us ----------
   While the teacher talks, the microphone also hears the teacher. Words that the teacher is saying are ignored; other words stop the teacher. */
const lvCanHear = () => !!(window.SpeechRecognition||window.webkitSpeechRecognition);
const lvWordsOf = t => String(t||"").toLowerCase().replace(/[^a-z0-9' ]+/g," ").split(/\s+/).filter(Boolean);
function lvEcho(t){ const w=lvWordsOf(t); if(!w.length) return true; const m=scSaid&&scSaid(), ref=new Set(lvWordsOf((LV.heard||"")+" "+((m&&m.body)||""))); return w.filter(x=>ref.has(x)).length/w.length>=.6 }
function lvEar(on){
  if(LV.rec){ const r=LV.rec; LV.rec=null; try{ r.onend=null; r.abort() }catch(e){} }
  LV.ear=!!on&&lvCanHear(); if(!LV.ear) return;
  const R=window.SpeechRecognition||window.webkitSpeechRecognition, r=LV.rec=new R(); r.lang=navigator.language||"en-GB"; r.continuous=true; r.interimResults=true;
  r.onresult=e=>{ const res=e.results[e.results.length-1], t=(res[0].transcript||"").trim(); if(t) lvHear(t,res.isFinal) };
  r.onerror=e=>{ if(e.error==="not-allowed"||e.error==="service-not-allowed"){ LV.rec=null; LV.ear=false; LV.earNo=true; render() } };
  r.onend=()=>{ if(LV.rec===r&&LV.ear&&lvOn()){ try{ r.start() }catch(e){} } };
  try{ r.start() }catch(e){}
}
function lvHear(t,done){
  if(!lvOn()||T.sending) return;
  if(LV.asked){ if(done&&!lvEcho(t)){ const b=$("#lv-a"); if(b){ b.value=t.slice(0,400); lvAnswer(new Event("submit")) } } return }
  if(!LV.hold){ if(lvWordsOf(t).length>=2&&!lvEcho(t)){ lvLost(); lvHold(); LV.cut=true } if(!done) return }      // the student speaks over the teacher
  if(LV.hold&&done&&!lvEcho(t)){ const cut=LV.cut; LV.cut=false; if(lvWordsOf(t).length>=4||!cut) scSend(t.slice(0,600)) }
}
function lvMic(){ if(LV.ear){ lvEar(false); return render() } if(scMem("lv-mic")){ lvEar(true); return render() } LV.earAsk=true; render() }
function lvMicYes(yes){ LV.earAsk=false; if(yes){ scMem("lv-mic","1"); lvEar(true) } render() }
const lvMouth = on => { const b=$(".sc .teach"); if(b) b.classList.toggle("lv-talk",on); lv3("TALK",on) };
function lvWord(i,word){ if(LV.quiet){ if(word) lv3("WORD",word); return } document.querySelectorAll(".lv-words span").forEach(e=>{ const on=+e.dataset.i<=i&&i<+e.dataset.i+e.textContent.length; if(on&&LV.w3!==e.dataset.i){ LV.w3=e.dataset.i; lv3("WORD",e.textContent); const b=e.closest(".lv-words"), r=e.getBoundingClientRect(), q=b.getBoundingClientRect(); if(r.bottom>q.bottom-4||r.top<q.top) b.scrollTop+=r.top-q.top-q.height/3 } e.classList.toggle("on",on) }) }
// point at the part of the board the teacher speaks about; what has not been said yet stays in the background
function lvShow(){
  const box=$(".sc .canvas"); if(!box||!lvOn()||LV.hold) return; const flat=t=>t.replace(/\s+/g," ").trim(), seen=new Set();
  LV.lines.forEach((x,i)=>{ if(x.s!==SC.step||!x.see) return; const w=flat(x.see); let el=null;
    box.querySelectorAll("h2,p,li,td,tr,b,span,button,.back").forEach(e=>{ if(flat(e.textContent).includes(w)&&(!el||el.contains(e))) el=e });
    if(!el) return; const b=el.closest(".duo>div,li,.pt")||el;
    if(i===LV.n){ b.classList.remove("lv-wait"); b.classList.add("lv-now"); const r=b.getBoundingClientRect(); if(r.bottom>innerHeight-90||r.top<lvTop()) b.scrollIntoView({block:"center",behavior:scMem("still")?"auto":"smooth"}); lvPoint(box,b) }
    if(i<=LV.n) seen.add(b); else if(!seen.has(b)) b.classList.add("lv-wait") });
}
function lvPoint(box,b){
  const o=box.getBoundingClientRect(), r=b.getBoundingClientRect(), to={x:Math.max(0,r.left-o.left-14),y:r.top-o.top+Math.min(r.height/2,26)}, from=LV.hand&&LV.hand.k===LV.key+":"+SC.step?LV.hand:{x:o.width-30,y:-10};
  Promise.resolve().then(()=>{ const q=b.getBoundingClientRect(); lv3("POINT",lv3At(q)) });      // after lv3Place has put the figure back on the page, or the pointing is lost
  let h=box.querySelector(".lv-hand"); if(!h){ h=document.createElement("span"); h.className="lv-hand"; h.setAttribute("aria-hidden","true"); h.innerHTML='<svg viewBox="0 0 40 40" width="34" height="34"><path d="M4 20h22M18 10l10 10-10 10" fill="none" stroke="#17123a" stroke-width="9" stroke-linecap="round" stroke-linejoin="round"/><path d="M4 20h22M18 10l10 10-10 10" fill="none" stroke="#ffc76a" stroke-width="5" stroke-linecap="round" stroke-linejoin="round"/></svg>'; box.appendChild(h) }
  h.style.transform=`translate(${from.x-30}px,${from.y-17}px)`; LV.hand={x:to.x,y:to.y,k:LV.key+":"+SC.step};
  if(scMem("still")) h.style.transition="none"; requestAnimationFrame(()=>requestAnimationFrame(()=>{ h.style.transform=`translate(${to.x-30}px,${to.y-17}px)` }));
}
function lvHold(){ lvHush(); lv3("TALK",false); lv3("LISTEN"); LV.hold=true; LV.asked=false; SC.ask=true; SC.said=false; render() }            // the student interrupts
function lvBack(){ LV.pre=LV.n?(lvStyle().say_back||"Back to where we were.")+" ":""; lvGo((LV.lines[LV.n]||{}).ask&&LV.told===LV.n?LV.n+1:LV.n) }            // a question that is not answered yet is asked again
function lvAnswer(ev){ ev.preventDefault(); const a=($("#lv-a").value||"").trim(), q=LV.lines[LV.n].say; if(!a) return; LV.hold=true; LV.asked=false; LV.told=LV.n; lvNote("ASSESS",{how:"answer"}); scSend(`You asked me: ${q}\nMy answer: ${a}`) }
function lvTeach(c){
  const t=c.teacher, x=LV.lines[LV.n]||{say:""}, text=LV.pre+x.say; let i=0; Promise.resolve().then(lvShow);
  return `<div class="teach ${LV.busy&&LV.mute?"lv-talk":""}">${lvFace(t,118,x.mood||"talk")}<div class="bub"><span>${esc(t.name)}, AI teacher, not a person</span><div class="words lv-words" aria-live="polite">${text.split(/(\s+)/).map(w=>{ const k=i; i+=w.length; return w.trim()?`<span data-i="${k}">${esc(w)}</span>`:" " }).join("")}</div>
    ${LV.asked?`<form class="stack" onsubmit="lvAnswer(event)"><label class="f">Your answer<input id="lv-a" oninput="lv3Hear()" maxlength="400" autocomplete="off" required></label><div class="row"><button class="b am s" ${scOff()?"disabled":""}>Answer</button><button type="button" class="b g s" onclick="lvGo(LV.n+1)">Carry on without answering</button></div></form>`:""}${lvWaitBox()}</div></div>`;
}
function lvCtl(){
  const off=LV.n<1?"disabled":"", sp=+scMem("lv-speed")||1, mic=lvCanHear()?`<button type="button" class="b g s" aria-pressed="${LV.ear}" onclick="lvMic()">Microphone: ${LV.ear?"on":"off"}</button>`:"";
  if(LV.earAsk) return `<div class="ctl lv-ask"><p class="sm">With the microphone on, you can stop the teacher and answer by speaking. Your browser's speech service turns your voice into text (in Chrome that is Google). SeastackSchool keeps no recording: only the words you say to the teacher are saved, like typed words.</p><button type="button" class="b s" onclick="lvMicYes(true)">Turn the microphone on</button><button type="button" class="b g s" onclick="lvMicYes(false)">No, I will type</button></div>`;
  if(LV.hold) return `<div class="ctl"><button type="button" class="b s" onclick="lvBack()" ${T.sending?"disabled":""}>Carry on with the lesson</button>${SC.said&&!T.sending?`<button type="button" class="b g s" onclick="scSend('I still do not understand this.')">I still do not follow</button>`:""}${LV.ear?`<span class="sub sm">Listening. Ask your question aloud, or type it.</span>`:""}${LV.earNo?`<span class="sub sm">The microphone is blocked in this browser.</span>`:""}<span class="gap"></span>${mic}<button type="button" class="b g s" onclick="lvStop();SC.ask=false;render()">Leave live teaching</button></div>`;
  return `<div class="ctl"><button type="button" class="b s" onclick="lvHold()">Stop, I have a question</button>${LV.busy||LV.asked?`<button type="button" class="b g s" onclick="lvPause()" ${LV.asked?"disabled":""}>Pause</button>`:`<button type="button" class="b g s" onclick="lvGo(LV.n)">Carry on</button>`}<button type="button" class="b g s" ${off} onclick="lvAgain()">Say the last part again</button><button type="button" class="b g s" aria-pressed="${!LV.mute}" onclick="LV.mute=!LV.mute;lvGo(LV.n)">Sound</button>${lv3Can()?`<button type="button" class="b g s" aria-pressed="${!!LV.d3}" onclick="lv3Turn()">Teacher: ${LV.d3Wait?"loading, press to cancel":LV.d3?"3D (test)":"drawn"}</button>${LV.d3&&!LV.d3Wait?lv3Wide()?"":`<button type="button" class="b g s" onclick="lv3View()">View: ${LV.d3View||"upper"}</button>`:""}`:""}<button type="button" class="b g s" aria-pressed="${!!lvNat()}" title="${LV.natOff?"Natural voice is not available: "+esc(LV.natWhy||""):""}" onclick="LV.nat=!lvNat();LV.natOff=false;lvGo(LV.n)">Voice: ${lvNat()?"natural (test)":LV.nat&&LV.natOff?"device, natural not available":"device"}</button><button type="button" class="b g s" onclick="lvSpeed()">Speed: ${sp===1?"normal":sp<1?"slower":"faster"}</button>${mic}
    ${LV.d3Why?`<span class="sub sm" role="status">${esc(LV.d3Why)}</span>`:""}<span class="gap"></span><span class="sub sm">Part ${LV.n+1} of ${LV.lines.length}, minute ${Math.floor((Date.now()-(LV.t0||Date.now()))/60000)+1}. Take the time you need.</span><button type="button" class="b g s" onclick="lvStop();render()">Leave live teaching</button></div>`;
}
function lvPause(){ lvHush(); render() }
addEventListener("hashchange",()=>{ LV.led=false; if(LV.on) lvStop() });
document.addEventListener("visibilitychange",()=>{ if(document.hidden&&LV.ear) lvEar(false); if(document.hidden&&(LV.perf||lvOn()&&!LV.hold&&!LV.asked)){ const was=lvOn()&&!LV.hold&&!LV.asked; lvHush(); if(was){ LV.hold=true; LV.w.from=Date.now(); lvNote("INTERRUPT",{how:"page hidden during part "+(LV.n+1)+"; held, Carry on repeats it"}) } render() } if(!document.hidden&&lvOn()&&LV.hold){ LV.w.from=Date.now(); render() } });   // nobody is watching: wait
