// Opens a backup file made by the db-backup function. Used by backup-fetch.mjs and backup-restore-test.mjs.
import fs from "fs"; import path from "path"; import { gunzipSync } from "zlib"; import { execFileSync } from "child_process"; import { privateDecrypt, createDecipheriv, constants } from "crypto";
export const HOME=process.env.SCHOOL_BACKUPS||path.join(process.env.USERPROFILE||".","SeastackSchool Backups");
// a .pem file is read as it is; a .dpapi file opens only for this Windows user on this computer
export const key=f=>f.endsWith(".pem")?fs.readFileSync(f,"utf8"):execFileSync("powershell.exe",["-NoProfile","-Command","Add-Type -AssemblyName System.Security; $b=[Security.Cryptography.ProtectedData]::Unprotect([Convert]::FromBase64String([IO.File]::ReadAllText($env:IN)),$null,'CurrentUser'); [Console]::Out.Write([Text.Encoding]::UTF8.GetString($b))"],{env:{...process.env,IN:f},encoding:"utf8"});
export function open(buf,pem){
  if(buf.subarray(0,4).toString()!=="SSB1") throw Error("This is not a school backup file");
  const aes=privateDecrypt({key:pem,padding:constants.RSA_PKCS1_OAEP_PADDING,oaepHash:"sha256"},buf.subarray(4,516)), d=createDecipheriv("aes-256-gcm",aes,buf.subarray(516,528));
  d.setAuthTag(buf.subarray(-16)); return JSON.parse(gunzipSync(Buffer.concat([d.update(buf.subarray(528,-16)),d.final()])).toString("utf8"));
}
