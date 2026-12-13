// node cloud-backup/make-key.mjs   makes the cloud copy's own signing key. It can ask for an encrypted copy, never open one.
import fs from "fs"; import path from "path"; import { generateKeyPairSync } from "crypto"; import { HOME } from "../scripts/backup-lib.mjs";
const f = path.join(HOME, "keys", "cloud-sign-PASTE-INTO-CLOUDFLARE-THEN-DELETE.pem"); if (fs.existsSync(f)) throw Error("The key exists already: " + f);
const k = generateKeyPairSync("ec", { namedCurve: "P-256", publicKeyEncoding: { type: "spki", format: "der" }, privateKeyEncoding: { type: "pkcs8", format: "pem" } });
fs.writeFileSync(f, k.privateKey); console.log("Private half saved: " + f + "\nPublic half for SIGN_CLOUD: " + k.publicKey.toString("base64"));
