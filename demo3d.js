/* ---------- 3D teacher demonstration (#/demo3d). Staff only: the figure itself is in a private store that only staff can open. ----------
   A technical test of movement. No AI and no student data: the lesson, the questions and the replies on this page are written in advance.
   Loaded only when the page is opened. Uses avatar.js, the same file as the practice classroom. */
const DM = { el:null, A:null, state:"", run:0, n:-1, mode:"idle", speed:1, mute:false, err:"", timer:0, test:null };
const DM_LINES = [
  { title:"Adding fractions", say:"Hello. Today we add one half and one quarter. Watch the board while I write.", write:"1/2 + 1/4", id:"a", pie:[2,1], after:"smile" },
  { say:"Look at the two bottom numbers. They are different, so the pieces do not have the same size.", point:"a" },
  { say:"We cut the half into two equal pieces. One half is the same as two quarters.", write:"1/2 = 2/4", id:"b", pie:[4,2], show:"pie" },
  { say:"Now both bottom numbers are four, and we can add the top numbers.", write:"2/4 + 1/4 = ?", id:"c" },
  { say:"Your turn. Add one quarter. Touch the pieces of the circle to colour them, or choose an answer.", point:"pie", ask:true },
  { say:"To sum up: make the bottom numbers the same first, and then add the top numbers.", point:"b", sum:true, end:true },
];
const DM_ANSWERS = [
  { t:"3/4", good:true, say:"Yes, three quarters. Well done.", write:"2/4 + 1/4 = 3/4", id:"d" },
  { t:"3/8", say:"Not quite. You added the bottom numbers too. The size of the pieces stays the same, so it is three quarters.", write:"2/4 + 1/4 = 3/4", id:"d" },
];
const DM_DRAWN = { 0:"Nothing is coloured yet. We start with two pieces and add one more.", 1:"You coloured one piece. That is one quarter. We started with two quarters.", 2:"Two pieces are still the one half. Add one quarter more.", 4:"All four pieces are one whole. That is one piece too many." };
const DM_QUESTIONS = [
  { t:"Why is one half the same as two quarters?", say:"Good question. Cut a cake in two halves. Cut each half again. One half is now two pieces of four, so two quarters.", write:"1/2 = 2/4", id:"q" },
  { t:"Can you say that more slowly?", say:"Of course. The bottom number says how many pieces make a whole. It must be the same in both fractions.", slow:true },
  { t:"What if the bottom numbers are 2 and 3?", say:"Then we use sixths, because both two and three go into six.", write:"1/2 + 1/3 = 3/6 + 2/6", id:"q" },
];
// the circle on the board: equal pieces, some coloured. The student may touch the pieces; the teacher's arm goes to the piece.
function dmPie(n,f,live){ const B=dm$(".dm-board"); let s=B.querySelector('[data-id="pie"]'); if(!s){ s=document.createElement("div"); s.dataset.id="pie"; s.className="dm-pie"; B.prepend(s) } DM.pie=[n,f]; const p=i=>{ const t=2*Math.PI*i/n-Math.PI/2; return (60+54*Math.cos(t)).toFixed(1)+" "+(60+54*Math.sin(t)).toFixed(1) }, on=Array.isArray(f)?f:[...Array(n)].map((_,i)=>i<f);
  s.innerHTML=`<svg viewBox="0 0 120 120" role="group" aria-label="Circle in ${n} equal pieces, ${on.filter(Boolean).length} coloured">${on.map((c,i)=>`<path data-do="${live?"piece":""}" data-v="${i}" ${live?`role="button" tabindex="0" aria-pressed="${c}" aria-label="Piece ${i+1}"`:""} d="M60 60L${p(i)}A54 54 0 ${n<2?1:0} 1 ${p(i+1)}Z" class="${c?"on":""}"/>`).join("")}</svg>`; DM.on=on }
// what this device really did: shown to the person who tests, never sent anywhere
function dmTest(){ const T=DM.test, b=dm$('[data-x="test"]'); if(!T){ b.hidden=true; return } b.hidden=false; const f=T.fps, L=[["Device",T.dev],["Figure ready after",T.load+" seconds"],["Pictures per second while speaking",f.length<4?"start the lesson to measure":`average ${Math.round(f.reduce((x,y)=>x+y,0)/f.length)}, lowest ${Math.min(...f)} (${f.length} measurements)`],["Picture quality now",["high","middle","low"][DM.A.state().level||0]],["Voice",T.voice||"not used yet"],["Reaction to an interruption",T.stop==null?"not tried yet":T.stop+" milliseconds"],["Arm off its target, largest",T.aim==null?"not measured yet":T.aim+"°"],["Lesson finished",T.done?"yes":"not yet"]];
  b.innerHTML=`<h2>Your test result</h2><table><tbody>${L.map(x=>`<tr><td>${x[0]}</td><td><b>${esc(String(x[1]))}</b></td></tr>`).join("")}</tbody></table><p class="sub sm">Take a picture of this box after the lesson. Nothing here is saved or sent. A simulated phone on a computer does not count as a phone test.</p>` }
const dm$ = s => DM.el.querySelector(s), dmWait = (ms,run) => new Promise(r=>{ DM.timer=setTimeout(()=>r(run===DM.run),ms) });
function demo3dView(){
  Promise.resolve().then(dmMount);
  return mkPage("demo3d",`<section class="band tight"><div class="in"><h1>3D teacher demonstration</h1><p class="sub">Staff only. A movement test with a temporary figure: not the look of Echo or of any Seastack teacher. There is no AI on this page. The lesson, the questions and the replies are written in advance.</p></div></section>
  <section class="band sand tight"><div class="in" id="demo3d-host"></div></section>`);
}
function dmMount(){
  const h=document.getElementById("demo3d-host"); if(!h) return;
  if(!DM.el){ const el=DM.el=document.createElement("div"); el.className="stack"; el.innerHTML=`<style>
    .dm-wide{position:absolute;inset:0;pointer-events:none;z-index:2;overflow:hidden;border-radius:22px} .dm-wide canvas{display:block;width:100%;height:100%} .dm-wide:empty{display:none} .dm-stage{position:relative;display:grid;grid-template-columns:minmax(220px,38%) 1fr;gap:18px;align-items:stretch} .dm-fig{height:440px;border-radius:22px;background:linear-gradient(#efe9fb,#d9cef3);overflow:hidden;display:grid;place-items:center;text-align:center}
    .dm-fig canvas{display:block;width:100%;height:100%} .dm-board{border-radius:22px;background:#17342c;color:#f4fff8;padding:26px;min-height:300px;display:flex;flex-direction:column;gap:14px;font:600 clamp(22px,3.4vw,38px)/1.3 "Segoe Print","Bradley Hand",cursive}
    .dm-board span{align-self:flex-start;padding:2px 10px;border-radius:10px;min-height:1.3em} .dm-board span.on{background:#ffffff26;outline:2px solid #ffc76a} .dm-pie{align-self:flex-start;border-radius:18px;padding:6px} .dm-pie.on{outline:2px solid #ffc76a} .dm-pie svg{display:block;width:clamp(120px,17vw,170px)} .dm-pie path{fill:#ffffff14;stroke:#f4fff8;stroke-width:2.5;transition:fill .25s} .dm-pie path.on{fill:#ffc76a} .dm-pie path[role]{cursor:pointer} .dm-pie path:focus-visible{outline:none;stroke:#8fe3ff;stroke-width:5} .dm-words{min-height:3.2em;font-size:19px;margin:0} .dm-words b{background:#ffe9bd;border-radius:4px}
    .dm-btns{display:flex;flex-wrap:wrap;gap:8px} .dm-now{font-variant-numeric:tabular-nums} .dm-tab{overflow-x:auto} .dm-tab table{border-collapse:collapse;width:100%;font-size:15px} .dm-tab td,.dm-tab th{text-align:left;vertical-align:top;padding:8px 10px;border-bottom:1px solid var(--rule)}
    @media(max-width:720px){ .dm-stage{grid-template-columns:1fr} .dm-fig{height:300px} .dm-board{min-height:230px;padding:18px} }</style>
   <div class="dm-stage"><div class="dm-wide" aria-hidden="true"></div><div class="dm-fig"><button class="b" data-do="load">Load the 3D teacher (about 13 MB)</button></div><div class="dm-board" aria-label="Whiteboard"></div></div>
   <p class="note" data-x="who">AI teacher, not a person. Test figure.</p><p class="dm-words" data-x="words" aria-live="polite">Press the button to load the figure. Then press Start the lesson.</p>
   <div class="dm-btns" data-x="main"></div><div class="dm-btns" data-x="more"></div>
   <details><summary>Try one movement at a time</summary><div class="dm-btns" data-x="moves" style="margin-top:10px"></div></details>
   <p class="sub sm dm-now" data-x="now"></p><div class="dm-tab card" data-x="test" hidden></div>
   <div class="dm-tab"><table><thead><tr><th>What to look at</th><th>What it does now</th><th>What it does not do yet</th></tr></thead><tbody>
   ${[["Speaking and lips","The lips follow the letters of each word, in time with your device's voice. Some voices send no word signals; then the timing is estimated.","It does not analyse the sound. Not tried with the natural voice."],
     ["Face","Blinking, smile, a relaxed and a slightly surprised look, thinking eyes.","No fine emotions."],["Gestures","Explaining with the hands, asking, nodding.","A small set."],["Fingers","The hand opens while explaining, one finger points, and the hand closes as around a pen when writing.","No counting on the fingers. No pen in the hand."],["Learning material","A circle on the board is cut into pieces. The student can touch the pieces, the arm goes to the piece, and the reply depends on how many are coloured.","One prepared drawing only. The figure does not draw it by hand."],
     ["Whiteboard","Text appears letter by letter while the arm follows the pen position.","On a wide screen the fingertip is at the letter that appears. On a phone the arm only points. The letters are a font, not real handwriting."],["Pointing and turning","The arm aims at the real place on the board. The body turns part of the way.","No full turn with the back to the student."],["Walking","On a wide screen the teacher walks to the board and back to the place beside it.","A simple walk. Not on a phone, where there is no room."],
     ["Listening and thinking","Leans and tilts the head when you interrupt, then looks up while a reply is prepared.","The reply here is written in advance. It has not run with the real AI."],["Interruption","Stops in the middle of a word, answers, and goes back to the same sentence.","Voice questions are not part of this page."],["Changes between movements","Each joint moves smoothly to the next pose.","Checked by eye only, on one PC."]].map(r=>`<tr><td><b>${r[0]}</b></td><td>${r[1]}</td><td>${r[2]}</td></tr>`).join("")}</tbody></table></div>
   <p class="sub sm" data-x="credit"></p>`;
    el.addEventListener("keydown",e=>{ if((e.key==="Enter"||e.key===" ")&&e.target.matches('[data-do="piece"]')){ e.preventDefault(); const v=e.target.dataset.v; dmDo("piece",v).then(()=>{ const p=dm$(`.dm-pie [data-v="${v}"]`); if(p) p.focus() }) } });
    el.addEventListener("click",e=>{ const b=e.target.closest("[data-do]"); if(b) dmDo(b.dataset.do,b.dataset.v) });
    setInterval(()=>{ if(!DM.A||!document.body.contains(DM.el)) return; const s=DM.A.state(), er=s.pose==="point"?DM.A.aimError():null; dm$('[data-x="now"]').textContent=`Movement: ${s.pose}. Pictures per second: ${s.fps||"measuring"}. Picture quality: ${["high","middle","low"][s.level||0]}.${er===null?"":s.near?` Fingertip ${DM.A.tip()} pixels from the place.`:` Arm is ${Math.abs(er)}° off the target.`}`; const T=DM.test; if(T&&s.talking&&s.fps){ T.fps.push(s.fps); if(er!==null&&T.last!=null&&Math.abs(er-T.last)<1) T.aim=Math.max(T.aim||0,Math.abs(er)); T.last=er; if(T.fps.length%4===0) dmTest() } },500); }
  h.appendChild(DM.el); if(DM.A) dmPlace(); dmButtons();
}
function dmButtons(){ const b=(d,t,v="",c="g")=>`<button type="button" class="b ${c} s" data-do="${d}" data-v="${v}">${t}</button>`, m=DM.mode; if(!DM.A){ dm$('[data-x="main"]').innerHTML=""; return }
  dm$('[data-x="main"]').innerHTML = m==="talk"?b("stop","I have a question (interrupt)","","")+b("pause","Pause"):m==="pause"?b("go","Go on","","")+b("stop","I have a question"):m==="ask"?b("check","Check my drawing","","")+DM_ANSWERS.map((x,i)=>b("answer","Answer: "+x.t,i,"")).join("")+b("stop","I have a question"):m==="listen"?DM_QUESTIONS.map((x,i)=>b("question",x.t,i,"")).join("")+b("go","No question, go on"):m==="think"?`<span class="tag">Thinking. The reply is a prepared one.</span>`:b("start",DM.n<0?"Start the lesson":"Start again","","")+b("quick","Show quick changes");
  dm$('[data-x="more"]').innerHTML=b("view","Camera: "+({stage:"walks to the board",upper:"upper body",full:"full body"}[DM.view||"stage"]))+b("speed","Speed: "+DM.speed+"x")+b("mute",DM.mute?"Sound is off":"Sound is on");
  dm$('[data-x="moves"]').innerHTML=[["IDLE","Rest"],["SPEAK","Explain"],["ASK","Ask"],["LISTEN","Listen"],["ASSESS","Think"],["PRAISE","Praise"],["POINT","Point"],["DRAW","Write"],["DEMONSTRATE","Turn to board"],["SUMMARIZE","Sum up"]].map(x=>b("move",x[1],x[0])).join("") }
// on a wide screen the picture covers the board too, so the teacher can walk to it and write; on a phone the teacher stands above the board
function dmPlace(){ const wide=matchMedia("(min-width:721px)").matches&&(DM.view||"stage")==="stage", A3=DM.A; DM.wide=wide; A3.view(wide?"stage":DM.view&&DM.view!=="stage"?DM.view:"upper"); A3.place(dm$(wide?".dm-wide":".dm-fig")); A3.stage(wide,.17) }
addEventListener("resize",()=>{ if(DM.A&&document.body.contains(DM.el)){ clearTimeout(DM.rs); DM.rs=setTimeout(dmPlace,250) } });
const dmMode = m => { DM.mode=m; dmButtons() };
function dmHush(){ DM.run++; if(DM.part){ DM.part[0].textContent=DM.part[1]; DM.part=null } clearTimeout(DM.timer); clearInterval(DM.words); if(window.speechSynthesis) speechSynthesis.cancel(); if(DM.A) DM.A.act("TALK",false) }
async function dmLoad(){ const f=dm$(".dm-fig"); f.innerHTML="<p>Loading the figure…</p>"; const t0=performance.now();
  try{ let url=LV3_FILE; if(!/^(localhost|127\.0\.0\.1)$/.test(location.hostname)){ const r=await sb.storage.from("staff-files").download("teacher-test.vrm"); if(r.error||!r.data) throw new Error("Only staff can open this figure."); url=URL.createObjectURL(r.data) }
    const m=await import("./avatar.js?v=6"); if(!m.default.ready) await m.default.load(url,{hide:["robo_arm"]}); DM.A=m.default; f.innerHTML=""; dmPlace(); DM.A.act("WAIT"); dm$('[data-x="words"]').textContent=`Ready after ${((performance.now()-t0)/1000).toFixed(1)} seconds. Press Start the lesson.`; dm$('[data-x="credit"]').textContent="Test figure: Seed-san by VirtualCast, Inc., VRM Public License 1.0. Software: Three.js and three-vrm, MIT licence."; const ua=navigator.userAgent; DM.test={dev:(/iPhone|iPad/.test(ua)?"iPhone or iPad":/Android/.test(ua)?"Android":"Computer")+", screen "+screen.width+" by "+screen.height,load:((performance.now()-t0)/1000).toFixed(1),fps:[],held:0,aim:null,stop:null,voice:"",done:false}; dmTest(); dmMode("idle") }
  catch(e){ f.innerHTML=`<div class="stack" style="padding:16px"><p class="note">${esc(e.message||"The figure could not start on this device.")}</p><button class="b s" data-do="load">Try again</button></div>` } }
const dmAt = (el,end) => { const r=el.getBoundingClientRect(); return {x:end?r.right:r.left+Math.min(r.width/2,140),y:r.top+r.height/2} };
async function dmWrite(text,id,run){ const B=dm$(".dm-board"); let s=B.querySelector(`[data-id="${id}"]`); if(!s){ s=document.createElement("span"); s.dataset.id=id; B.appendChild(s) } s.textContent=""; DM.part=[s,text]; const hand=async(ms,px)=>{ for(let k=0;DM.wide&&k<ms/40;k++){ if(DM.A.state().near&&DM.A.tip()<px) return true; if(!await dmWait(40,run)) return false } return true };
  for(const c of text){ DM.A.act("DRAW"); DM.A.act("POINT",dmAt(s,true)); if(!await hand(s.textContent?600:2200,s.textContent?20:14)) return false; s.textContent+=c; if(!await dmWait((DM.wide?70:110)/DM.speed,run)) return false } DM.part=null; return true }
function dmMark(id){ DM.el.querySelectorAll(".dm-board [data-id]").forEach(s=>s.classList.toggle("on",s.dataset.id===id)); const s=id&&dm$(`.dm-board [data-id="${id}"]`); return s }
function dmSpeak(text,slow,run){ return new Promise(done=>{ const box=dm$('[data-x="words"]'), words=[...text.matchAll(/\S+/g)], rate=DM.speed*(slow?.8:1); let i=-1, sig=false, over=false;
  const show=n=>{ if(n===i||run!==DM.run) return; i=n; box.innerHTML=words.map((w,k)=>k===n?`<b>${esc(w[0])}</b>`:esc(w[0])).join(" "); DM.A.act("WORD",words[n][0]) };
  const end=()=>{ if(over) return; over=true; clearInterval(DM.words); clearTimeout(DM.timer); if(run!==DM.run) return done(false); DM.A.act("TALK",false); box.textContent=text; done(true) };
  const clock=()=>{ clearInterval(DM.words); let k=Math.max(0,i); show(k); DM.words=setInterval(()=>{ if(run!==DM.run||sig) return clearInterval(DM.words); if(++k<words.length) show(k); else if(DM.mute||DM.noVoice){ end() } },330/rate) };
  box.textContent=text; DM.A.act("TALK",true);
  if(DM.mute||DM.noVoice||!window.speechSynthesis) return clock();
  const u=new SpeechSynthesisUtterance(text), vs=speechSynthesis.getVoices(); u.lang="en"; u.voice=vs.find(v=>v.localService&&/^en/i.test(v.lang))||vs.find(v=>/^en/i.test(v.lang))||null; u.rate=rate; let began=false;
  u.onstart=()=>{ began=true; setTimeout(()=>{ if(!sig&&!over&&run===DM.run){ if(DM.test&&!DM.test.voice) DM.test.voice="no word signals: the timing is estimated"; clock() } },350) }; u.onboundary=e=>{ if(e.name&&e.name!=="word") return; if(!sig&&DM.test) DM.test.voice="sends word signals: lips follow the voice"; sig=true; show(Math.max(0,words.findLastIndex(w=>w.index<=e.charIndex))) }; u.onend=end; u.onerror=()=>{ if(run===DM.run&&!over){ DM.noVoice=true; clock() } };
  DM.say=u; speechSynthesis.speak(u); DM.timer=setTimeout(()=>{ if(!began&&!over&&run===DM.run){ DM.noVoice=true; speechSynthesis.cancel(); clock() } },2500) }) }
async function dmLine(x,run){ const A3=DM.A; dmMark(null);
  if(x.pie) dmPie(...x.pie); if(x.ask) dmPie(4,2,true);
  if(x.write){ A3.act("DRAW"); if(!await dmWrite(x.write,x.id,run)) return false } const id=x.show||x.point||x.id, s=id&&dmMark(id);
  if(x.sum) A3.act("SUMMARIZE"); else A3.act("SPEAK"); A3.act("LINE",[{act:x.sum?"SUMMARIZE":s?"POINT":"SPEAK"}]); if(s&&!x.sum) A3.act("POINT",dmAt(s)); const p=dmSpeak(x.say,x.slow,run); if(x.after==="smile"||x.good) A3.act("PRAISE"); return p }
async function dmGo(n){ dmHush(); const run=DM.run; DM.n=n; dmMode("talk"); for(;n<DM_LINES.length;n++){ DM.n=n; const x=DM_LINES[n]; if(!await dmLine(x,run)) return; if(x.ask){ DM.A.act("ASK"); return dmMode("ask") } if(!await dmWait(350,run)) return } DM.A.act("WAIT"); dmMark(null); if(DM.test){ DM.test.done=true; dmTest() } dm$('[data-x="words"]').textContent="That was the last sentence of the demonstration."; dmMode("idle") }
async function dmDo(d,v){ const A3=DM.A;
  if(d==="load") return dmLoad(); if(!A3) return;
  if(d==="start"){ dm$(".dm-board").innerHTML=""; return dmGo(0) }
  if(d==="go") return dmGo(DM.mode==="listen"&&DM_LINES[DM.n]?.ask?DM.n:Math.max(0,DM.n));
  if(d==="pause"){ dmHush(); A3.act("WAIT"); return dmMode("pause") }
  if(d==="stop"){ const t0=performance.now(); dmHush(); A3.act("LISTEN"); requestAnimationFrame(()=>{ if(DM.test){ DM.test.stop=Math.round(performance.now()-t0); dmTest() } }); dm$('[data-x="words"]').textContent="I am listening. Choose a question."; return dmMode("listen") }
  if(d==="piece"){ if(DM.mode!=="ask") return; const on=[...DM.on]; on[+v]=!on[+v]; dmPie(4,on,true); const p=dm$(`.dm-pie [data-v="${v}"]`), c=on.filter(Boolean).length; A3.act("POINT",dmAt(p)); dm$('[data-x="words"]').textContent=`${c} of 4 pieces coloured. Press Check my drawing when you are ready.`; return }
  if(d==="check"){ const c=DM.on.filter(Boolean).length; if(c===3) return dmDo("answer",0); dmHush(); const run=DM.run; dmMode("think"); A3.act("ASSESS"); if(!await dmWait(900,run)) return; dmMode("talk"); if(!await dmLine({say:DM_DRAWN[c],point:"pie"},run)) return; A3.act("ASK"); return dmMode("ask") }
  if(d==="answer"||d==="question"){ dmHush(); const run=DM.run, x=(d==="answer"?DM_ANSWERS:DM_QUESTIONS)[+v]; if(d==="answer"){ dmPie(4,3); DM.n++ } dmMode("think"); dm$('[data-x="words"]').textContent="…"; A3.act("ASSESS"); if(!await dmWait(1600,run)) return; DM.mode="talk"; dmButtons(); if(!await dmLine(x,run)||!await dmWait(500,run)) return; const q=dm$('.dm-board [data-id="q"]'); if(q) q.remove();
    if(d==="answer") return dmGo(DM.n); if(!await dmLine({say:"Back to where we were."},run)) return; return dmGo(Math.max(0,DM.n)) }
  if(d==="view"){ const o=["stage","upper","full"]; DM.view=o[(o.indexOf(DM.view||"stage")+1)%3]; dmPlace(); return dmButtons() }
  if(d==="speed"){ DM.speed=DM.speed===1?.75:DM.speed<1?1.25:1; return dmButtons() } if(d==="mute"){ DM.mute=!DM.mute; return dmButtons() }
  if(d==="move"||d==="quick"){ dmHush(); const run=DM.run, B=dm$(".dm-board"); if(!B.querySelector("span")) B.innerHTML='<span data-id="a">1/2 + 1/4</span>'; const one=m=>{ const s=B.querySelector("span"); if(m==="POINT"||m==="DRAW"){ A3.act("WAIT"); A3.act("POINT",dmAt(s)); if(m==="DRAW") A3.act("DRAW") } else A3.act(m==="IDLE"?"WAIT":m); dm$('[data-x="words"]').textContent="Movement: "+m.toLowerCase() }; dmMode("idle"); if(d==="move") return one(v);
    for(const m of ["SPEAK","POINT","LISTEN","ASSESS","DRAW","ASK","PRAISE","DEMONSTRATE","SUMMARIZE","IDLE"]){ one(m); if(!await dmWait(1300,run)) return } } }
window.addEventListener("hashchange",()=>{ if(!/^#\/demo3d/.test(location.hash)&&DM.el){ dmHush(); if(DM.A) dmMode("idle") } });
