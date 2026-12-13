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
  const REC = {course:"Practice course",skills:[{title:"Start well",lessons:5,completed:3,shown:2},{title:"Use it safely",lessons:3,completed:3,shown:3}],strengths:["Use it safely"],improve:[{lesson:4,title:"Practice lesson",points:["Gives a length"]}],lessons:[],history:[{lesson:4,id:"t1",exercise:"4a",extra:false,passed:false,met:2,points:3,at:"2026-12-13T10:00:00Z"}]};
  // a practice examination, written for this preview only. It is not a real question.
  const SK=[{code:"a",name:"Sample skill one",can_do:"The student can do a sample thing.",lessons:[1,2]},{code:"b",name:"Sample skill two",can_do:"The student can do another sample thing.",lessons:[3]}];
  const Q=["Sample question one. Write anything.","Sample question two. Write anything."]; let exam=null; const papers=[];
  const paper=s=>({id:s.id,tutor:"echo",kind:s.kind,practice:true,status:s.status,deadline:s.deadline,left:Math.max(0,Math.round((s.deadline-Date.now())/1000)),appeal_until:Date.now()+864e5,result:s.result||null,answers:s.answers});
  const marks=ok=>[{name:"Sample point one",met:true},{name:"Sample point two",met:ok}];
  const OPEN={id:"p9",course:"AI conversation",kind:"exam",practice:true,result:{score:68},answers:[{id:"z1",pos:3,task:Q[0],note:"Sample note",answer:"Sample answer",marks:marks(false),ai:[{first:true,second:true},{first:false,second:true}]}]};
  const MOCK = {
    exam_state:()=>({ready:true,open:false,staff:key==="staff",lessons_done:false,rules:{pass_mark:70,min_per_skill:50,time_limit_min:120,retake_wait_days:7,max_attempts:2,project_required:true,project_pass_mark:100,project_days:90,appeal_days:30,questions:2},skills:SK,certificate:{ready:false,conditions:[{label:"Pass every exercise in all lessons",ok:false},{label:"Pass the final examination",ok:false}]},projects:[{code:"x",task:"Sample project",criteria:["Sample point"]}],sittings:papers.map(s=>({id:s.id,kind:s.kind,practice:true,status:s.status,decided_at:Date.now(),result:s.result||null}))}),
    exam_start:a=>{ exam={id:"s"+(papers.length+1),kind:a.p_kind,status:"open",deadline:Date.now()+(window.SC_SECONDS||7200)*1000,answers:(a.p_kind==="exam"?Q:["Sample project"]).map((task,i)=>({id:"a"+i,pos:i+1,task,points:2,answer:"",criteria:a.p_kind==="exam"?null:["Sample point"],marks:null,corrected:false,appeal:null}))}; papers.unshift(exam); return exam.id },
    exam_paper:a=>copy(paper(papers.find(s=>s.id===a.p_sitting))), exam_save:a=>{ papers.find(s=>s.id===a.p_sitting).answers[a.p_pos-1].answer=a.p_answer; return null }, exam_submit:a=>{ papers.find(s=>s.id===a.p_sitting).status="marking"; return null },
    grade_appeal:a=>{ papers.forEach(s=>s.answers.forEach(x=>{ if(x.id===a.p_target) x.appeal={status:"open"} })); return null }, tutor_forget:()=>null,
    my_transcript:()=>({courses:[{course:"AI conversation",teacher:"Echo",studied_version:"abc123",lessons:20,completed:6,shown:5,results:[{kind:"exam",practice:true,on:Date.now(),score:75,decision:"pass",skills:[{name:"Sample skill one",pct:75}]}],certificate:null}]}),
    staff_exam_office:()=>({courses:[{slug:"echo",subject:"AI conversation",teacher:"Echo",open:false,pass_mark:70,min_per_skill:50,time_limit_min:120,questions_per_skill:2,retake_wait_days:7,max_attempts:2,version:"abc123",skills:[{name:"Sample skill one",questions:4}],projects:3,review:null}],appeals:[{id:"g1",kind:"exam",course:"AI conversation",reason:"I think my answer says this in other words.",answer:"Sample answer",at:"2026-12-13",task:Q[0],note:"Sample note",marks:marks(false)}],papers:[OPEN]}),
    staff_exam_bank:()=>[{code:"sample-1",version:1,skill:"Sample skill one",kind:"question",task:Q[0],criteria:["Sample point one"],note:"Sample note"}], staff_exam_find:()=>[{...OPEN,status:"decided"}],
    tutor_limits:()=>window.SC_LIMITS||{day_left:34,month_left:200,finish:[]}, staff_lesson_usage:()=>({sittings:12,usual:19,high:31,most:38,minutes:41,per45:21}), my_learning_data:()=>({about:'Sample only',chats:[]}),
    staff_faculty_quality:()=>[{slug:"echo",name:"Echo",marks:240,corrected:3,appeals:2,upheld:1,pairs:60,differ:2,replies:400,reports:1,lessons:12,stuck:1,cost:1.4}],
    tutor_work_get:a=>({work:work()[a.p_lesson]||null,level:{level:"partly",weak:[]},proof:!!window.SC_SCENE,challenge:window.SC_SCENE||null}),
    tutor_work_save:a=>{ const w=work(), o=w[a.p_lesson]||{step:0,drafts:{},note:""}; w[a.p_lesson]={...o,...a.p,drafts:{...o.drafts,...a.p.drafts}}; localStorage.setItem("mock-account",JSON.stringify(w)); return null },
    tutor_my_record:()=>REC, staff_student_record:()=>REC,
    staff_school_office:()=>({mine:["student_records"],staff:[{email:"boss@example.test",role:"boss",departments:[]},{email:"registrar@example.test",role:"admin",departments:["student_records"]}],lessons:24,approved:0,open_reports:1,students:0,enrolled:0,certificates:0,spent:{},teachers:[{slug:"echo",name:"Echo",subject:"AI conversation",budget:null,spent:1.4}]}),
    staff_tutor_list:()=>[], staff_tutor_cost_report:()=>({from:"2026-12-01",to:"2026-12-13",rows:[],invoices:[],cohorts:[]}),
    staff_tutor_overview:()=>({settings:{model:"x",daily_cap:300,monthly_cap:1500,monthly_budget_usd:100,max_output_tokens:700},spent_month:1,spent_today:1,messages_month:1,learners_month:1,top:[],testers:[],
      reports:[{id:"r1",kind:"report",reason:"wrong",details:"The sum looks wrong",answer_copy:"Practice answer",context:ctx,status:"open",created_at:"2026-12-13T10:00:00Z",reporter:"Practice student"}]}),
    reviewer_home:()=>({boss:key==="staff",two_step:true,courses:key==="staff"||window.SC_REVIEWER?[{slug:"echo",subject:"AI conversation",teacher:"Echo",until:window.SC_REVIEWER?"2027-03-01":null}]:[],reviewers:[]}),
    reviewer_pack:()=>({subject:"AI conversation",version:"v1",review:null,rules:{time_limit_min:120,pass_mark:70,min_per_skill:50,max_attempts:2,retake_wait_days:7},skills:SK,questions:[{code:"sample-1",kind:"question",task:Q[0],criteria:["Sample point one"],note:"Sample note"}],lessons:[{n:1,pos:1,title:"Practice lesson",version:"v1",teach:"Sample teaching text.",steps:{explain:"Sample text.",show:null},exercises:[{id:"1a",task:"Sample task.",criteria:["Sample point"]}],challenges:[{task:"Sample new situation.",criteria:["Sample point"],note:"Sample note"}],review:null}]}), reviewer_decide:()=>null,
    staff_lesson_reviews:()=>[1,2,3].map(n=>({n,pos:n,tutor:"echo",course:"AI conversation",teacher:"Echo",title:"Practice lesson "+n,version:"v"+n,reviews:n===1?[{version:"v1",reviewer:"Sample reviewer",qualification:"Sample only",decision:"approved",notes:"",on:"2026-12-13"}]:n===2?[{version:"old",reviewer:"Sample reviewer",qualification:"Sample only",decision:"approved",notes:"",on:"2026-12-01"}]:[]}))
  };
  window.supabase = {createClient:()=>({
    auth:{onAuthStateChange:()=>({data:{subscription:{unsubscribe(){}}}}),getSession:async()=>({data:{session:user?{user}:null}}),getUser:async()=>({data:{user}}),signOut:async()=>({})},
    from:()=>chain(), channel:()=>chain(), removeChannel(){}, storage:{from:()=>chain()},
    rpc:async(f,a)=>{ if(/^(tutor_work|exam_|staff_|boss_)/.test(f)&&window.SC_OFFLINE) return {data:null,error:{message:"offline"}}; return MOCK[f]?{data:MOCK[f](a||{}),error:null}:base(f) },
    functions:{invoke:async(f,{body})=>{
      await new Promise(r=>setTimeout(r,500));
      if(body.action==="exam_mark"){ const s=papers.find(x=>x.id===body.sitting); s.answers.forEach((a,i)=>{ a.marks=marks(i===0&&!!a.answer); a.comment="Sample comment." }); s.status="decided"; s.result={score:75,decision:"pass",skills:[{name:"Sample skill one",met:2,points:2,pct:100,lessons:[1,2]},{name:"Sample skill two",met:1,points:2,pct:50,lessons:[3]}]}; return {data:{ok:true,status:"decided"},error:null} }
      if(body.challenge){ const pass=body.text.length>20, x=window.SC_SCENE; window.SC_SCENE=pass?null:{id:"k2",task:"Sample situation two: a different one."}; return {data:{ok:true,conversation:"c1",user_message:"u"+(++n),redacted:null,reply:{id:"a"+n,body:"Sample comment.",fixed:false,check:{step:4,exercise:"challenge",challenge:x.id,task:x.task,passed:pass,criteria:[{name:"Sample point one",met:true},{name:"Sample point two",met:pass}],tip:""}}},error:null} }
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
