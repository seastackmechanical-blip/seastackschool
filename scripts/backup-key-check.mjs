// node scripts/backup-key-check.mjs [key.pem]   proves that a recovery key file really opens the newest backup. Without a file name it looks at the top of every
// other drive (USB sticks). Reads only; nothing is copied, changed or sent, and the key is never shown.
import fs from "fs"; import path from "path"; import { HOME, open } from "./backup-lib.mjs";
const dir=path.join(HOME,"copies"), copy=fs.readdirSync(dir).filter(f=>f.endsWith(".ssb")).sort().pop(), buf=fs.readFileSync(path.join(dir,copy));
const safe=f=>{ try{ return f() }catch(e){ return [] } }, found=process.argv[2]?[process.argv[2]]:[..."ABDEFGHIJKLMNOPQRSTUVWXYZ"].flatMap(l=>safe(()=>fs.readdirSync(l+":\\").filter(f=>/\.pem$/i.test(f)).map(f=>l+":\\"+f)));
if(!found.length) console.log("\n  NO KEY FOUND. Put the USB stick in. The key file must be at the top of the stick, not in a folder.\n");
let good=0; for(const f of found){ try{ const d=open(buf,fs.readFileSync(f,"utf8")); if(!d.tables["auth.users"]) throw 0; good++; console.log(`\n  WORKS      ${f}\n             It opens the backup ${copy}.\n`) }catch(e){ console.log(`\n  DOES NOT WORK   ${f}\n`) } }
console.log(good?`  ${good} working ${good===1?"key":"keys"} found. Test every stick, one after the other.\n`:"  Do not delete the key on this computer yet.\n"); process.exitCode=good?0:1;
