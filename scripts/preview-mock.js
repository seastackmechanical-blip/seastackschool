// Practice preview only (served by scripts/preview-school.mjs, never published). Nothing here reaches the real database or the AI.
// Choose who is looking with ?as=visitor, ?as=student or ?as=staff.
window.SC_PREVIEW = true;
(function(){
  const as = new URLSearchParams(location.search).get("as") || "student", key = as==="staff"?"staff":as==="visitor"?"visitor":"student"; const free = as==="free";
  const data = JSON.parse(JSON.stringify(window.SC_DATA[key])), tries = {}; let n = 0;
  // one of each drawing, so every kind of board can be looked at: type "draw map", "draw sum" ...
  const DRAW = {
    map:[["A cake, please"],["Flavour","Which one?"],["Who","A child or an office?"],["Size","For how many?"]], parts:[["make this note polite","What"],["to my neighbour","Who"],["in",""],["two sentences","Length"]],
    compare:[["Vague","Help with my letter."],["Clear","Make this letter polite, for my landlord, in 100 words."]], steps:[["Say what you want"],["Read the answer"],["Change one thing"]], sum:[["12 + 30 = 42"],["42 ÷ 2 = 21"]],
    bars:[["Apples","12"],["Pears","30"],["Plums","7"]], table:[["Day","Visitors"],["Saturday","120"],["Sunday","95"]], code:[["<p>Open <b>daily</b></p>"]], list:[["Check the date"],["Check the source"]]};
  if(key==="student") Object.assign(data.state,{conversations:[]}); if(free) data.state.tutors.forEach(t=>{ t.access.version=null }); if(key==="staff") Object.assign(data.state,{conversations:[],progress:[]});
  const user = key==="visitor" ? null : {id:"00000000-0000-0000-0000-000000000001",email:"practice@example.test"};
  const chain = () => new Proxy(function(){}, {get:(_,p)=>p==="then"?(r=>Promise.resolve({data:[],error:null}).then(r)):p==="maybeSingle"||p==="single"?(()=>Promise.resolve({data:null,error:null})):()=>chain()});
  const exercises = l => [...l.exercises, ...(((data.steps[l.n]||{}).improve)?[data.steps[l.n].improve]:[])];
  window.supabase = {createClient:()=>({
    auth:{onAuthStateChange:()=>({data:{subscription:{unsubscribe(){}}}}),getSession:async()=>({data:{session:user?{user}:null}}),getUser:async()=>({data:{user}}),signOut:async()=>({})},
    from:()=>chain(), channel:()=>chain(), removeChannel(){}, storage:{from:()=>chain()},
    rpc:(f)=>f==="tutor_state"?Promise.resolve({data:JSON.parse(JSON.stringify(data.state)),error:null}):f==="school_state"?Promise.resolve({data:JSON.parse(JSON.stringify(data)),error:null}):Promise.resolve({data:null,error:null}),
    functions:{invoke:async(f,{body})=>{
      await new Promise(r=>setTimeout(r,500));
      const l=data.state.lessons.find(x=>x.n===body.lesson), m=String(body.text).match(/^Exercise (\w+)\. My answer:\n([\s\S]*)/), e=m&&exercises(l).find(x=>x.id===m[1]);
      let check={step:2,board:null}, text="Practice reply, written by hand. The real AI teacher answers here.";
      const want=String(body.text).match(/^draw (\w+)/i), kind=want?want[1].toLowerCase():/example|simpler|lost|start the lesson/i.test(body.text)?"compare":"";
      if(DRAW[kind]) check.board={kind,title:"Practice drawing: "+kind,rows:DRAW[kind],mark:kind==="table"?["1,2"]:kind==="code"?["daily"]:[]};
      if(/no connection/.test(body.text)) return {data:null,error:{}};
      if(e){ const c=tries[e.id]=(tries[e.id]||0)+1, pass=c>1||e.criteria.length<2;
        check={exercise:e.id,passed:pass,criteria:e.criteria.map((name,i)=>({name,met:pass||i<e.criteria.length-1,quote:m[2].split(" ").slice(i*2,i*2+2).join(" ")})),tip:pass?"":"Read the part marked \"To improve\" and add it."};
        if(pass&&!data.state.progress.some(p=>p.lesson===l.n&&p.exercise===e.id)) data.state.progress.push({lesson:l.n,exercise:e.id}); }
      return {data:{ok:true,conversation:"c1",user_message:"u"+(++n),redacted:null,reply:{id:"a"+n,body:text,fixed:false,check}},error:null};
    }}
  })};
  window.addEventListener("load",()=>{ if(user&&typeof A!=="undefined") Object.defineProperty(A,"user",{get:()=>user,set(){}}); });
})();
