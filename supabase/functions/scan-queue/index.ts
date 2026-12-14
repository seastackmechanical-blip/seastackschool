// SeastackSchool: the door between the virus scanner and the queue of lesson files. The scanner calls out to this address; nothing ever calls the scanner.
// POST {scanner, msg, sig}. msg is JSON text {at, nonce, action, engine, db_date, file?, result?, note?}; sig is its Ed25519 signature by the scanner's private key.
//   action "claim"  -> {ok, files:[{id, size, url}], refused?}   url works for 60 seconds
//   action "result" -> {ok, state}
// A request is refused when it is unsigned, signed by an unknown or switched-off scanner, older than 5 minutes, or sent a second time.
// The decision to release a file is made in the database (av_result), never by the scanner. No secret is stored here: only public keys.
import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "jsr:@supabase/supabase-js@2";

const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json", "Cache-Control": "no-store" } });
const no = () => json({ ok: false, why: "not allowed" }, 403);
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const bytes = (b64: string) => Uint8Array.from(atob(b64), (c) => c.charCodeAt(0));

Deno.serve(async (req: Request) => {
  if (req.method !== "POST") return json({ ok: false, why: "POST only" }, 405);
  try {
    const raw = await req.text(); if (raw.length > 4000) return no();
    let b: { scanner?: string; msg?: string; sig?: string }; try { b = JSON.parse(raw); } catch (_e) { return no(); }
    if (typeof b?.scanner !== "string" || !uuid.test(b.scanner) || typeof b.msg !== "string" || typeof b.sig !== "string" || b.sig.length > 120) return no();
    const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false } });
    const { data: s } = await db.from("av_scanners").select("id, public_key, active").eq("id", b.scanner).maybeSingle();
    if (!s?.active) return no();
    const signed = new TextEncoder().encode("seastackschool-scan:" + b.scanner + ":" + b.msg);
    const good = await crypto.subtle.importKey("spki", bytes(s.public_key), { name: "Ed25519" }, false, ["verify"]).then((k) => crypto.subtle.verify({ name: "Ed25519" }, k, bytes(b.sig!), signed)).catch(() => false);
    if (!good) return no();
    const m = JSON.parse(b.msg);
    if (typeof m.at !== "number" || Math.abs(Date.now() - m.at) > 300000 || typeof m.nonce !== "string" || m.nonce.length < 16) return no();
    const used = Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256", signed)), (x) => x.toString(16).padStart(2, "0")).join("");
    const { data: first, error: e0 } = await db.rpc("backup_once", { p_request: used });        // the same list of used requests as the backup
    if (e0) return json({ ok: false, why: "the request could not be checked" }, 500);
    if (first !== true) return no();

    const engine = String(m.engine ?? "").slice(0, 80), day = /^\d{4}-\d{2}-\d{2}$/.test(m.db_date ?? "") ? m.db_date : null;
    if (m.action === "claim") {
      const { data, error } = await db.rpc("av_claim", { p_scanner: s.id, p_engine: engine, p_db_date: day });
      if (error) { console.error("claim", error.message); return json({ ok: false, why: "the queue did not answer" }, 500); }
      const files = [];
      for (const f of data.files) {
        const l = await db.storage.from("lesson-files").createSignedUrl(f.path, 60);
        if (l.data) files.push({ id: f.id, size: f.size, url: l.data.signedUrl });        // no link: the file stays in quarantine and is offered again
      }
      return json({ ok: true, files, refused: data.refused });
    }
    if (m.action === "result") {
      if (!uuid.test(m.file ?? "") || !["clean", "infected", "error"].includes(m.result)) return json({ ok: false, why: "bad request" }, 400);
      const { data, error } = await db.rpc("av_result", { p_scanner: s.id, p_file: m.file, p_result: m.result, p_engine: engine, p_db_date: day, p_note: String(m.note ?? "").slice(0, 300) });
      if (error) return json({ ok: false, why: error.message }, 409);
      return json({ ok: true, state: data });
    }
    return json({ ok: false, why: "bad request" }, 400);
  } catch (e) {
    console.error("scan-queue", (e as Error).message);
    return json({ ok: false, why: "failed" }, 500);
  }
});
