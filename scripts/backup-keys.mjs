// node scripts/backup-keys.mjs <folder>   makes the two key pairs for the school's off-site backup, once. Run by the owner's computer only.
// sign: proves to the db-backup function that this computer is asking. open: the only key that opens a backup. The private halves never leave the computer.
import fs from "fs"; import path from "path"; import { generateKeyPairSync } from "crypto"; import { execFileSync } from "child_process";
const dir=process.argv[2]; if(!dir) throw Error("Give the folder for the keys"); if(fs.existsSync(path.join(dir,"open.dpapi"))) throw Error("Keys exist already. Old backups need them, so nothing was changed.");
const pem={publicKeyEncoding:{type:"spki",format:"pem"},privateKeyEncoding:{type:"pkcs8",format:"pem"}};
const sign=generateKeyPairSync("ec",{namedCurve:"P-256",...pem}), open=generateKeyPairSync("rsa",{modulusLength:4096,...pem});
const lock=(name,text)=>execFileSync("powershell.exe",["-NoProfile","-Command","Add-Type -AssemblyName System.Security; $t=[Console]::In.ReadToEnd(); $b=[Security.Cryptography.ProtectedData]::Protect([Text.Encoding]::UTF8.GetBytes($t),$null,'CurrentUser'); [IO.File]::WriteAllText($env:OUT,[Convert]::ToBase64String($b))"],{input:text,env:{...process.env,OUT:path.join(dir,name)}});
lock("sign.dpapi",sign.privateKey); lock("open.dpapi",open.privateKey);
fs.writeFileSync(path.join(dir,"RECOVERY-KEY-move-to-a-USB-stick.pem"),open.privateKey);
fs.writeFileSync(path.join(dir,"public.json"),JSON.stringify({sign:sign.publicKey,open:open.publicKey},null,1));
console.log("Keys made. Public halves are in public.json.");
