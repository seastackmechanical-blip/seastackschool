// SeastackSchool: off-site backup. The owner's computer asks once a day (scripts/backup-fetch.mjs). The answer is the whole school database and its files,
// encrypted here with a key that only the owner can open, so what leaves Supabase is unreadable to anyone else.
// A request must be signed by the owner's computer less than 5 minutes ago, and works once: a copied request is refused. The keys below are the public halves and are safe to publish.
import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "jsr:@supabase/supabase-js@2";

const SIGN = "MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAE6zaYFHdnH2USyaNF9QucH8ZWw7eSZMLpdTupV3MHNAcJDuMftzEJEkw574YMw9fj7WtFffib9nrA/WVvsWR+pA==";
// second signer: the Cloudflare copy (cloud-backup/). Empty = not set up, so nobody can use it.
const SIGN_CLOUD = "";
const OPEN = "MIICIjANBgkqhkiG9w0BAQEFAAOCAg8AMIICCgKCAgEA3N33CENldSBQhjBQf4eb4fvbWbaKMCLdC24Rni/Jyj4O65dPOeu778g6h6bWgawBY0kEzuvCkFt9cAf5ggUVULqxKIXvmWw6m4uyJqNrwvl3Gus9Z82aTR4VkrXtv4/hyNn+GDX6PVYwei3/DvOfnvKkJscouY0/8tix0ZsvoQ1wm+88G+SG2JKKuONN8hueKOCZeQ3KK3mWjeQoOk+EZ2ciutKHWcgFpC5a+5mISjYMd7+6eU2sZVSjqoTCN09Nbthpn1sj71dscIIo8kW0x1y9ZserQLStojOp6v4ZH+v+zPTPqtsmaKbgECndMPmJXdFVghvO4fNt4gPfamfwJEJjtiD5zZ1EfeY/1w1Rbc82afHGCodIASBROOrmL9iPAPalPSQz5voV1f1TeYOz0IB3EC+f028rPHO4cxicgNx/iOT521bik9m59dImITAxAAHJP3Li6WMbf8Avifxko0ydlh2eGLiSEGjT1ld3fX0BidQONo74mZv8Yt53bWblRnQWdbMysDyJo5Q3adERBoe/FKvB7TgsOGEcG7S5ZkSjl7lHN1orKDOSFbSuSC4QlR941b5igzmh0e9Fr2l2ogyQl0xqTtZ+0OLl4c/yevBATA8Ny921DX1qC5SD3NDJz1vbmDuAhpXYcVtS30OvkBh3PgwMPtnYgCJMOBzOK0MCAwEAAQ==";
const bytes = (b64: string) => Uint8Array.from(atob(b64), (c) => c.charCodeAt(0));
const b64 = (u: Uint8Array) => { let s = ""; for (let i = 0; i < u.length; i += 8192) s += String.fromCharCode(...u.subarray(i, i + 8192)); return btoa(s); };
const no = (why: string, status: number) => new Response(JSON.stringify({ ok: false, why }), { status, headers: { "Content-Type": "application/json" } });

Deno.serve(async (req: Request) => {
  if (req.method !== "POST") return no("POST only", 405);
  try {
    const { at, sig, report } = await req.json().catch(() => ({}));
    if (typeof at !== "number" || typeof sig !== "string" || sig.length > 200 || Math.abs(Date.now() - at) > 300000) return no("not allowed", 403);
    if (report !== undefined && (typeof report !== "string" || report.length > 500)) return no("not allowed", 403);
    const said = new TextEncoder().encode("seastackschool-backup:" + at + (report === undefined ? "" : ":" + report));
    const signedBy = async (k: string) => !!k && await crypto.subtle.importKey("spki", bytes(k), { name: "ECDSA", namedCurve: "P-256" }, false, ["verify"])
      .then((key) => crypto.subtle.verify({ name: "ECDSA", hash: "SHA-256" }, key, bytes(sig), said)).catch(() => false);
    const place = await signedBy(SIGN) ? "computer" : await signedBy(SIGN_CLOUD) ? "cloud" : "";
    if (!place) return no("not allowed", 403);

    const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false } });
    const used = Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(place + ":" + new TextDecoder().decode(said)))), (x) => x.toString(16).padStart(2, "0")).join("");
    const { data: first, error: again } = await db.rpc("backup_once", { p_request: used });      // counted by what was signed, not by the signature: one text can have several valid signatures
    if (again) { console.error("once", again.message); return no("the request could not be checked", 500); }
    if (first !== true) return no("not allowed", 403);
    if (report !== undefined) {   // "the copy arrived and is complete", or why not
      const x = JSON.parse(report);
      const { error } = await db.rpc("backup_report", { p_place: place, p_ok: x.ok === true, p_tables: x.tables ?? null, p_rows: x.rows ?? null, p_mb: x.mb ?? null, p_note: String(x.note ?? "") });
      return error ? no("the report was not saved", 500) : new Response(JSON.stringify({ ok: true }), { headers: { "Content-Type": "application/json" } });
    }
    const { data, error } = await db.rpc("backup_export");
    if (error || !data) { console.error("export", error?.message); return no("the export failed", 500); }
    let room = 60e6;   // files above this total are named in the backup as missing, never dropped silently
    data.missing_files = [];
    for (const f of data.files) {
      if ((f.size ?? 0) > room) { data.missing_files.push(f.bucket + "/" + f.name); continue; }
      const r = await db.storage.from(f.bucket).download(f.name);
      if (r.error) { data.missing_files.push(f.bucket + "/" + f.name); continue; }
      const u = new Uint8Array(await r.data.arrayBuffer()); room -= u.length; f.data = b64(u);
    }
    const zipped = new Uint8Array(await new Response(new Blob([JSON.stringify(data)]).stream().pipeThrough(new CompressionStream("gzip"))).arrayBuffer());
    const raw = crypto.getRandomValues(new Uint8Array(32)), iv = crypto.getRandomValues(new Uint8Array(12));
    const aes = await crypto.subtle.importKey("raw", raw, "AES-GCM", false, ["encrypt"]);
    const box = new Uint8Array(await crypto.subtle.encrypt({ name: "AES-GCM", iv }, aes, zipped));
    const pub = await crypto.subtle.importKey("spki", bytes(OPEN), { name: "RSA-OAEP", hash: "SHA-256" }, false, ["encrypt"]);
    const wrapped = new Uint8Array(await crypto.subtle.encrypt({ name: "RSA-OAEP" }, pub, raw));
    // file layout: "SSB1", wrapped key (512 bytes), iv (12 bytes), encrypted gzip of the JSON
    return new Response(new Blob([new TextEncoder().encode("SSB1"), wrapped, iv, box]), { headers: { "Content-Type": "application/octet-stream", "Cache-Control": "no-store" } });
  } catch (e) {
    console.error("backup", (e as Error).message);
    return no("the backup failed", 500);
  }
});
