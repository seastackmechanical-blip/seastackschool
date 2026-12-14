// SeastackSchool: internal test accounts. Only the admin boss can call this.
// action "ensure": creates the six synthetic test accounts if they do not exist (no password, no email is sent, email alerts off).
// action "signin": gives the boss's browser a session for ONE of those six accounts. It cannot open any other account.
// Every call is written to the staff audit trail. The accounts are marked TEST and listed in public.test_accounts.
import { createClient } from "jsr:@supabase/supabase-js@2";
const cors = { "Access-Control-Allow-Origin": "*", "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type", "Access-Control-Allow-Methods": "POST, OPTIONS" };
const json = (b: unknown, s = 200) => new Response(JSON.stringify(b), { status: s, headers: { ...cors, "Content-Type": "application/json" } });
const KINDS: Record<string, { label: string; meta: Record<string, string>; pilot: boolean }> = {
  teacher: { label: "TEST independent teacher", meta: { account_type: "teacher", full_name: "TEST Teacher (internal)" }, pilot: true },
  school: { label: "TEST school administrator", meta: { account_type: "school", full_name: "TEST School Admin (internal)", school_name: "TEST School (internal)" }, pilot: true },
  adult: { label: "TEST adult student", meta: { account_type: "student", full_name: "TEST Adult Student (internal)", birth_year: "1990" }, pilot: true },
  family: { label: "TEST parent or family", meta: { account_type: "parent", full_name: "TEST Parent (internal)" }, pilot: true },
  visitor: { label: "TEST unauthorized visitor", meta: { account_type: "student", full_name: "TEST Visitor (internal)", birth_year: "1990" }, pilot: false },
  // a student aged 15 on the day it is created: for the screens of a student under 18
  teen: { label: "TEST student aged 15", meta: { account_type: "student", full_name: "TEST Teen Student (internal)", birth_date: `${new Date().getUTCFullYear() - 15}-01-15` }, pilot: true },
};
const mail = (k: string) => `test-${k}@seastackschool.test`;
Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ ok: false, error: "POST only" }, 405);
  const url = Deno.env.get("SUPABASE_URL")!, anon = Deno.env.get("SUPABASE_ANON_KEY")!;
  const asCaller = createClient(url, anon, { global: { headers: { Authorization: req.headers.get("Authorization") ?? "" } } });
  const { data: who } = await asCaller.auth.getUser();
  if (!who?.user) return json({ ok: false, error: "Sign in first." }, 401);
  const db = createClient(url, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false } });
  const { data: boss } = await db.from("admins").select("user_id").eq("user_id", who.user.id).eq("role", "boss").maybeSingle();
  if (!boss) return json({ ok: false, error: "Only the admin boss can use the test accounts." }, 403);
  let body: { action?: string; kind?: string } = {}; try { body = await req.json(); } catch { /* empty */ }
  const { data: sw } = await db.from("test_switch").select("is_on").eq("id", 1).maybeSingle();
  if (!sw?.is_on) return json({ ok: false, error: "The test accounts are switched off." }, 403);
  const audit = (action: string, id: string, label: string, reason: string) => db.from("staff_audit").insert({ actor: who.user!.id, actor_role: "boss", actor_email: who.user!.email ?? "", action, target_kind: "test_account", target_id: id, target_label: label, reason });
  if (body.action === "ensure") {
    const made: string[] = [], problems: string[] = [];
    const { data: have } = await db.from("test_accounts").select("kind");
    for (const k of Object.keys(KINDS)) {
      if ((have ?? []).some((h) => h.kind === k)) continue;
      const { data: c, error } = await db.auth.admin.createUser({ email: mail(k), email_confirm: true, user_metadata: KINDS[k].meta });
      if (error || !c?.user) { problems.push(`${k}: ${error?.message ?? "not created"}`); continue; }
      const id = c.user.id;
      const steps = [
        await db.from("test_accounts").insert({ user_id: id, kind: k, label: KINDS[k].label }),
        await db.from("notification_prefs").upsert({ user_id: id, email: false }),
        KINDS[k].pilot ? await db.from("market_pilot").upsert({ user_id: id, added_by: who.user.id }) : { error: null },
        k === "teacher" ? await db.from("teachers").update({ status: "approved", approved_via: "admin", timezone: "America/Vancouver", country: "Canada", city: "Test City", headline: "TEST account, not a real teacher", subjects: ["Mathematics"], teaches: ["Adults"], languages: ["English"] }).eq("id", id) : { error: null },
        k === "school" ? await db.from("schools").update({ status: "approved", country: "Canada", city: "Test City", about: "TEST account, not a real school." }).eq("id", id) : { error: null },
      ];
      for (const s of steps) if (s.error) problems.push(`${k}: ${s.error.message}`);
      await audit("test_account_create", id, KINDS[k].label, "Internal test account created (owner approval of 14 Dec 2026)");
      made.push(k);
    }
    return json({ ok: problems.length === 0, made, problems });
  }
  if (body.action === "signin") {
    const k = String(body.kind ?? "");
    const { data: t } = await db.from("test_accounts").select("user_id, kind, label").eq("kind", k).maybeSingle();
    if (!t) return json({ ok: false, error: "There is no test account of this kind." }, 404);
    const { data: u } = await db.auth.admin.getUserById(t.user_id);
    if (!u?.user?.email || !u.user.email.endsWith("@seastackschool.test")) return json({ ok: false, error: "This is not a test account." }, 403);
    const { data: link, error } = await db.auth.admin.generateLink({ type: "magiclink", email: u.user.email });
    if (error || !link?.properties?.hashed_token) return json({ ok: false, error: "The test sign-in could not be prepared." }, 500);
    const r = await fetch(`${url}/auth/v1/verify`, { method: "POST", headers: { apikey: anon, "Content-Type": "application/json" }, body: JSON.stringify({ type: "magiclink", token_hash: link.properties.hashed_token }) });
    const s = await r.json().catch(() => null);
    if (!r.ok || !s?.access_token) return json({ ok: false, error: "The test sign-in was refused." }, 500);
    // ends after 60 minutes and cannot be renewed; earlier sessions of this account end now. If that cannot be set, no session is given.
    const { data: set, error: limit } = await db.rpc("test_session_begin", { p_user: t.user_id });
    if (limit || set !== 1) { await fetch(`${url}/auth/v1/logout?scope=global`, { method: "POST", headers: { apikey: anon, Authorization: `Bearer ${s.access_token}` } }); return json({ ok: false, error: "The time limit of the test sign-in could not be set." }, 500); }
    await audit("test_account_signin", t.user_id, t.label, "Boss signed in as an internal test account");
    return json({ ok: true, kind: t.kind, label: t.label, session: { access_token: s.access_token, refresh_token: s.refresh_token } });
  }
  return json({ ok: false, error: "Unknown action" }, 400);
});
