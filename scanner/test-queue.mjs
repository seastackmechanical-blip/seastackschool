import crypto from "crypto"; import {sign,post} from "./worker.mjs";
const day=n=>new Date(Date.now()-n*864e5).toISOString().slice(0,10), C={action:"claim",engine:"test",db_date:day(40)}, show=(t,r)=>console.log(t.padEnd(44),r.status,r.why||r.refused||JSON.stringify(r).slice(0,90));
const other=crypto.generateKeyPairSync("ed25519").privateKey, id="f04c14ec-2593-43c9-bd60-d0734c244b55";
show("no body",await post({})); show("no signature",await post({...sign(C),sig:""})); show("signed by another key",await post(sign(C,other))); show("unknown scanner",await post(sign(C,undefined,crypto.randomUUID())));
show("message changed after signing",await (async()=>{const b=sign(C);b.msg=b.msg.replace("test","tesT");return post(b)})()); show("10 minutes old",await post(sign({...C,at:Date.now()-6e5})));
const b=sign(C); show("definitions 40 days old",await post(b)); show("the same request again",await post(b)); show("wrong action",await post(sign({...C,action:"delete"})));
show("clean answer for a file it does not hold",await post(sign({action:"result",file:process.argv[2],result:"clean",engine:"test",db_date:day(0)})));
