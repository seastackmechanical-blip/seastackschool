// SeastackSchool: safety check of one lesson file, before its teacher may share it.
// POST, signed in as the teacher who owns the file: {file} -> {ok, result: "checked" | "blocked", note}
// What it does: confirms the stored bytes are really a PDF, JPG, PNG or WEBP of the recorded size, and refuses a PDF
// that is encrypted or holds active content (scripts, program launches, embedded files, forms that send data).
// What it is not: a virus scanner. A file that passes is "checked", not "guaranteed clean".
// The file is read as data only. Nothing in it is run, shown or passed to any other system.
import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "jsr:@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });

const latin = (b: Uint8Array) => { let s = ""; for (let i = 0; i < b.length; i += 8192) s += String.fromCharCode(...b.subarray(i, i + 8192)); return s; };
// PDF names can hide letters as #xx. Undo that before looking for the names below.
const plain = (s: string) => s.replace(/#([0-9A-Fa-f]{2})/g, (_m, h) => String.fromCharCode(parseInt(h, 16)));
const ACTIVE: [RegExp, string][] = [
  [/\/(JavaScript|JS)(?![A-Za-z0-9])/, "it contains a script"],
  [/\/Launch(?![A-Za-z0-9])/, "it can start a program"],
  [/\/(EmbeddedFile|EmbeddedFiles|Filespec)(?![A-Za-z0-9])/, "it has another file inside it"],
  [/\/(RichMedia|Movie|Sound|3D)(?![A-Za-z0-9])/, "it contains media that can run code"],
  [/\/(XFA|SubmitForm|ImportData)(?![A-Za-z0-9])/, "it has a form that can send data"],
  [/\/(GoToR|GoToE)(?![A-Za-z0-9])/, "it opens another file"],
];
const findActive = (s: string) => { const t = plain(s); for (const [re, why] of ACTIVE) if (re.test(t)) return why; return ""; };

async function inflate(part: Uint8Array, cap: number): Promise<Uint8Array | null> {
  const out: Uint8Array[] = []; let n = 0;
  try {
    const rd = new Blob([part]).stream().pipeThrough(new DecompressionStream("deflate")).getReader();
    for (;;) { const { done, value } = await rd.read(); if (done) break; n += value.length; if (n > cap) { await rd.cancel(); return null; } out.push(value); }
  } catch (_e) { /* bytes after the end of the packed data, or not packed data at all: keep what was read */ }
  const all = new Uint8Array(n); let at = 0; for (const c of out) { all.set(c, at); at += c.length; } return all;
}

async function checkPdf(b: Uint8Array): Promise<string> {
  const s = latin(b);
  if (!s.startsWith("%PDF-")) return "it is not a real PDF";
  if (!/%%EOF\s*$/.test(s.slice(-2048)) && !s.includes("%%EOF")) return "the PDF is damaged";
  if (/\/Encrypt(?![A-Za-z0-9])/.test(plain(s))) return "it is locked with a password, so it cannot be checked";
  let why = findActive(s); if (why) return why;
  // look inside the compressed parts too, where such names can hide
  const re = /stream\r?\n/g; let m: RegExpExecArray | null, total = 0, parts = 0; const t0 = Date.now();
  while ((m = re.exec(s))) {
    const from = m.index + m[0].length, to = s.indexOf("endstream", from); if (to < 0) break;
    const head = s.slice(Math.max(0, m.index - 600), m.index);
    re.lastIndex = to + 9;
    if (!/\/FlateDecode/.test(head.slice(head.lastIndexOf("obj")))) continue;
    if (/\/Subtype\s*\/Image/.test(head.slice(head.lastIndexOf("obj")))) continue;
    if (++parts > 4000 || Date.now() - t0 > 6000) return "it is too complex to check";
    let end = to; while (end > from && (b[end - 1] === 10 || b[end - 1] === 13)) end--;
    const got = await inflate(b.subarray(from, end), 8_000_000);
    if (got === null) return "it has a part that unpacks to an unusual size";
    total += got.length; if (total > 60_000_000) return "it is too complex to check";
    if (got.length) { why = findActive(latin(got)); if (why) return why; }
  }
  return "";
}
function checkImage(b: Uint8Array, mime: string): string {
  const head = latin(b.subarray(0, 16));
  const real = mime === "image/jpeg" ? b[0] === 0xFF && b[1] === 0xD8 && b[2] === 0xFF
    : mime === "image/png" ? head.startsWith("\x89PNG\r\n\x1a\n")
    : mime === "image/webp" ? head.startsWith("RIFF") && head.slice(8, 12) === "WEBP" : false;
  if (!real) return "it is not a real picture of that type";
  const s = latin(b);
  if (/<script[\s>]|<\?php|<html[\s>]|<svg[\s>]/i.test(s)) return "it has web page code inside it";
  if (s.includes("%PDF-") && /\/(JavaScript|JS|Launch)(?![A-Za-z0-9])/.test(s)) return "it has a second file hidden inside it";
  return "";
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ ok: false, reason: "method_not_allowed" }, 405);
  const url = Deno.env.get("SUPABASE_URL")!;
  const asCaller = createClient(url, Deno.env.get("SUPABASE_ANON_KEY")!, { global: { headers: { Authorization: req.headers.get("Authorization") ?? "" } } });
  const { data: who } = await asCaller.auth.getUser();
  if (!who?.user) return json({ ok: false, reason: "not_signed_in" }, 401);
  let body: { file?: string };
  try { body = await req.json(); } catch (_e) { return json({ ok: false, reason: "bad_request" }, 400); }
  if (!/^[0-9a-f-]{36}$/i.test(body.file ?? "")) return json({ ok: false, reason: "bad_request" }, 400);

  const db = createClient(url, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false } });
  const { data: f } = await db.rpc("lesson_file_scan_get", { p_file: body.file, p_owner: who.user.id });
  if (!f) return json({ ok: false, reason: "not_your_file" }, 404);
  if (f.scan !== "waiting") return json({ ok: true, result: f.scan, note: "" });

  const got = await db.storage.from("lesson-files").download(f.path);
  if (got.error || !got.data) return json({ ok: false, reason: "file_missing" }, 404);
  const bytes = new Uint8Array(await got.data.arrayBuffer());
  let why = "";
  if (bytes.length !== f.size) why = "its size changed after it was added";
  else if (f.mime === "application/pdf") why = await checkPdf(bytes);
  else why = checkImage(bytes, f.mime);
  const result = why ? "blocked" : "checked";
  const note = why ? "Not accepted: " + why + "." : "";
  const { error } = await db.rpc("lesson_file_scan_set", { p_file: body.file, p_result: result, p_note: note });
  if (error) { console.error("file-check: could not save the result"); return json({ ok: false, reason: "try_again" }, 500); }
  return json({ ok: true, result, note });
});
