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
  const copy = x => JSON.parse(JSON.stringify(x)), base = f => ({data:f==="tutor_state"?copy(data.state):f==="school_state"?copy(data):null,error:null});
  // the practice "account": kept in this browser, so a second copy with other device storage can read it
  const work = () => JSON.parse(localStorage.getItem("mock-account")||"{}");
  const ctx = {course:"AI conversation",teacher:"Echo",slug:"echo",lesson:2,pos:2,title:"Practice lesson",version:"abc123",teacher_version:"t1 / engine e1 / practice",step:2,model:"x",asked:"Show me another example",board:{kind:"compare",title:"Practice drawing",rows:DRAW.compare,mark:[]}};
  const REC = {course:"Practice course",skills:[{title:"Start well",lessons:5,completed:3,shown:2},{title:"Use it safely",lessons:3,completed:3,shown:3}],strengths:["Use it safely"],improve:[{lesson:4,title:"Practice lesson",points:["Gives a length"]}],lessons:[],history:[{lesson:4,exercise:"4a",extra:false,passed:false,met:2,points:3,at:"2026-12-13T10:00:00Z"}]};
  const MOCK = {
    tutor_work_get:a=>({work:work()[a.p_lesson]||null,level:{level:"partly",weak:[]}}),
    tutor_work_save:a=>{ const w=work(), o=w[a.p_lesson]||{step:0,drafts:{},note:""}; w[a.p_lesson]={...o,...a.p,drafts:{...o.drafts,...a.p.drafts}}; localStorage.setItem("mock-account",JSON.stringify(w)); return null },
    tutor_my_record:()=>REC, staff_student_record:()=>REC,
    staff_school_office:()=>({mine:["student_records"],staff:[{email:"boss@example.test",role:"boss",departments:[]},{email:"registrar@example.test",role:"admin",departments:["student_records"]}],lessons:24,approved:0,open_reports:1,students:0,enrolled:0,certificates:0,spent:{},teachers:[{slug:"echo",name:"Echo",subject:"AI conversation",budget:null,spent:1.4}]}),
    staff_tutor_list:()=>[], staff_tutor_cost_report:()=>({from:"2026-12-01",to:"2026-12-13",rows:[],invoices:[],cohorts:[]}),
    staff_tutor_overview:()=>({settings:{model:"x",daily_cap:300,monthly_cap:1500,monthly_budget_usd:100,max_output_tokens:700},spent_month:1,spent_today:1,messages_month:1,learners_month:1,top:[],testers:[],
      reports:[{id:"r1",kind:"report",reason:"wrong",details:"The sum looks wrong",answer_copy:"Practice answer",context:ctx,status:"open",created_at:"2026-12-13T10:00:00Z",reporter:"Practice student"}]}),
    staff_lesson_reviews:()=>[1,2,3].map(n=>({n,pos:n,tutor:"echo",course:"AI conversation",teacher:"Echo",title:"Practice lesson "+n,version:"v"+n,reviews:n===1?[{version:"v1",reviewer:"Sample reviewer",qualification:"Sample only",decision:"approved",notes:"",on:"2026-12-13"}]:n===2?[{version:"old",reviewer:"Sample reviewer",qualification:"Sample only",decision:"approved",notes:"",on:"2026-12-01"}]:[]}))
  };
  window.supabase = {createClient:()=>({
    auth:{onAuthStateChange:()=>({data:{subscription:{unsubscribe(){}}}}),getSession:async()=>({data:{session:user?{user}:null}}),getUser:async()=>({data:{user}}),signOut:async()=>({})},
    from:()=>chain(), channel:()=>chain(), removeChannel(){}, storage:{from:()=>chain()},
    rpc:async(f,a)=>{ if(/^(tutor_work|staff_|boss_)/.test(f)&&window.SC_OFFLINE) return {data:null,error:{message:"offline"}}; return MOCK[f]?{data:MOCK[f](a||{}),error:null}:base(f) },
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
