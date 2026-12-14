// SeastackSchool: natural voice for the AI teacher's live lesson. TEST, staff only.
// POST, signed in as staff: {text, voice?} -> the spoken text as an MP3, or {ok:false, reason} and the classroom uses the device voice.
// The key of the voice provider stays here on the server. It is never sent to a browser and never written to a log.
// Secrets: AZURE_SPEECH_KEY and AZURE_SPEECH_REGION (for example canadacentral). Without them the function answers "voice_not_configured".
// The database counts every letter (voice_take) and refuses before the free monthly amount is used up. There is no paid tier to fall into.
// Counting follows the provider's rule: every character sent counts, spaces and punctuation included, and each Chinese, Japanese or
// Korean character counts as two. Only the <speak> and <voice> tags are free, and those are the only tags this function sends.
import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "jsr:@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });
const xml = (s: string) => s.replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&apos;" }[c]!));

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ ok: false, reason: "method_not_allowed" }, 405);
  const url = Deno.env.get("SUPABASE_URL")!;
  const asCaller = createClient(url, Deno.env.get("SUPABASE_ANON_KEY")!, { global: { headers: { Authorization: req.headers.get("Authorization") ?? "" } } });
  const { data: who } = await asCaller.auth.getUser();
  if (!who?.user) return json({ ok: false, reason: "not_signed_in" }, 401);
  const db = createClient(url, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false } });
  const { data: staff } = await db.from("admins").select("user_id").eq("user_id", who.user.id).maybeSingle();
  if (!staff) return json({ ok: false, reason: "not_open" }, 403);

  let body: { text?: string; voice?: string };
  try { body = await req.json(); } catch (_e) { return json({ ok: false, reason: "bad_request" }, 400); }
  const text = String(body.text ?? "").replace(/\s+/g, " ").trim();
  if (!text || text.length > 1200) return json({ ok: false, reason: "bad_request" }, 400);
  const voice = /^[a-z]{2}-[A-Z]{2}-[A-Za-z]{2,40}Neural$/.test(body.voice ?? "") ? body.voice! : "en-CA-ClaraNeural";

  const key = Deno.env.get("AZURE_SPEECH_KEY"), region = (Deno.env.get("AZURE_SPEECH_REGION") || "").toLowerCase();
  if (!key || !/^[a-z0-9]{3,30}$/.test(region)) return json({ ok: false, reason: "voice_not_configured" });

  // count what the provider counts, rounded up: the text as it is sent, plus one more for each two-count character
  const sent = xml(text);
  const billable = sent.length + (text.match(/[\u2E80-\u9FFF\uAC00-\uD7AF\uF900-\uFAFF]/g) || []).length;
  const take = await db.rpc("voice_take", { p_chars: billable });
  if (take.error || take.data !== true) return json({ ok: false, reason: "voice_limit" });

  let r: Response;
  try {
    r = await fetch(`https://${region}.tts.speech.microsoft.com/cognitiveservices/v1`, {
      method: "POST",
      headers: { "Ocp-Apim-Subscription-Key": key, "Content-Type": "application/ssml+xml", "X-Microsoft-OutputFormat": "audio-24khz-48kbitrate-mono-mp3", "User-Agent": "school-voice-test" },
      body: `<speak version="1.0" xml:lang="${voice.slice(0, 5)}"><voice name="${voice}">${sent}</voice></speak>`,
      signal: AbortSignal.timeout(12000),
    });
  } catch (_e) { return json({ ok: false, reason: "voice_unreachable" }); }
  if (!r.ok) { console.error("teacher-voice: provider answered", r.status); return json({ ok: false, reason: "voice_refused", status: r.status }); }
  return new Response(r.body, { headers: { ...cors, "Content-Type": "audio/mpeg", "Cache-Control": "private, max-age=3600" } });
});
