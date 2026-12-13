// The school's second, independent backup. Runs in the owner's Cloudflare account once a day, with no computer involved.
// It fetches the already encrypted copy, checks it arrived whole, keeps it in a private R2 bucket and tells the school how it went.
// It cannot open a copy: the key that opens copies is never here. Set-up: README.md in this folder. Not deployed yet.
const b64 = (s) => Uint8Array.from(atob(s.replace(/-----[^-]+-----|\s/g, "")), (c) => c.charCodeAt(0));
async function post(env, report) {
  const at = Date.now(), said = "seastackschool-backup:" + at + (report ? ":" + report : "");
  const key = await crypto.subtle.importKey("pkcs8", b64(env.SIGN_KEY), { name: "ECDSA", namedCurve: "P-256" }, false, ["sign"]);
  const sig = btoa(String.fromCharCode(...new Uint8Array(await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, key, new TextEncoder().encode(said)))));
  return fetch(env.SCHOOL_URL, { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(report ? { at, sig, report } : { at, sig }) });
}
export async function run(env, now = new Date()) {
  const day = now.toISOString().slice(0, 10);
  try {
    const r = await post(env); if (!r.ok) throw Error("the school answered " + r.status);
    const file = await r.arrayBuffer(), head = new TextDecoder().decode(file.slice(0, 4));
    if (head !== "SSB1" || file.byteLength < 20000) throw Error("what arrived is not a whole copy");
    const last = (await env.BUCKET.list({ prefix: "daily/" })).objects.sort((a, b) => a.key < b.key ? 1 : -1)[0];
    const small = last && file.byteLength < last.size / 2;      // keep it, but say so: a sudden drop can mean lost data
    const places = ["daily/", ...(now.getUTCDay() === 0 ? ["weekly/"] : []), ...(now.getUTCDate() === 1 ? ["monthly/"] : [])];
    for (const p of places) {
      const key = p + "school-" + day + ".ssb";
      if (!await env.BUCKET.head(key)) await env.BUCKET.put(key, file);
      const kept = await env.BUCKET.head(key); if (!kept || kept.size < 20000) throw Error("the copy was not saved in " + p);
    }
    await post(env, JSON.stringify({ ok: !small, mb: +(file.byteLength / 1e6).toFixed(2), note: small ? "The copy is less than half the size of the last one. Check the school's data." : "" }));
    return !small;
  } catch (e) {
    await post(env, JSON.stringify({ ok: false, note: String(e.message).slice(0, 160) })).catch(() => {});
    return false;
  }
}
export default { async scheduled(_, env, ctx) { ctx.waitUntil(run(env)); } };   // no fetch handler: nobody can open it from the web
