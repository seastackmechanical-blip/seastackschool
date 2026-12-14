// The teaching board: what an AI teacher may draw, and the checks made before a learner sees it.
// Plain JavaScript with no imports, so `node scripts/test-board.mjs` can check it. No lesson content here.

export const KINDS = ["map", "parts", "compare", "steps", "sum", "bars", "table", "code", "list"];

export const BOARD_SCHEMA = {
  anyOf: [
    { type: "null" },
    {
      type: "object",
      additionalProperties: false,
      required: ["kind", "title", "rows", "mark"],
      properties: {
        kind: { type: "string", enum: KINDS },
        title: { type: "string" },
        rows: { type: "array", items: { type: "array", items: { type: "string" } } },
        mark: { type: "array", items: { type: "string" } },
      },
    },
  ],
};

export const BOARD_RULES = `THE TEACHING BOARD: beside your words is a board that you control. Your words are spoken next to it, so keep "reply" under 70 words, do not read the board out, and never describe a drawing you did not make.
Draw ("board") when a picture, sum, table or example makes the idea easier: when you explain, when the learner is lost, asks for something simpler or asks for another example. Use null when talking is enough, and always null when you mark an exercise.
Each new example must be a different one from the lesson's and from your earlier ones. Never put the answer to an exercise of this lesson on the board, and never the answer to the question you ask in the same reply. Plain short text only, at most 8 rows, under 90 characters in a cell (a request in "compare" may have up to 200).
Decide the drawing first, then write "reply" about that drawing. Both show the same example, with the same people, things and numbers: never draw a garden and talk about a party. Everything you point to ("this plan", "that text", "the formula", "which line") must be on the board you draw now, or written out in your words. When you name a formula, show the whole formula. When you ask "which one is wrong", the wrong one and the rule it breaks are both on the board.
When you ask the learner to find something, do not give it away: leave it out of "mark", the title and the other cells. Light up cells only when you explain them, and say in your words what the light means. Work out every number and every "too high" or "too low" in your words as carefully as a sum on the board.
kind and rows:
- map: first row [the main idea], then 2 to 4 rows [label, short note]
- parts: one sentence cut into pieces in order, each row [piece, name of the part], with "" as the name for a joining word
- compare: exactly 2 rows [label, text]; put the better one second
- steps: rows [one step], in order, without writing numbers (the board numbers them)
- sum: rows [one line of working], such as "40 + 55 = 95". Work every line out carefully. Never write a wrong sum as if it were right.
- bars: rows [label, number], 2 to 8 rows
- table: first row is the headings. "mark" lists cells to light up as "row,column", counting from 1 without the heading row
- code: rows [one line of code]. "mark" lists the exact words to light up
- list: rows [one point]
"mark" is [] for the other kinds. "title" is a short heading, under 60 characters.
"step" is where the lesson is now: 1 Explain, 2 Show, 3 Try, 4 Check, 5 Improve. The board moves there, so set 3 only when the learner should now do an exercise.
When you mark an exercise, list every criterion in the order given. For each one that is met, "quote" holds the exact words from the learner's answer that show it, copied letter for letter; otherwise "".
If the learner is lost or asks for something simpler, do not repeat your last words: use a different everyday example and fewer ideas, and draw that same everyday example, not a summary of the lesson. Two drawings in a row never show the same comparison.`;

// ---------- sums: worked out again here, because an AI can slip ----------
export function calc(s) {
  const t = String(s).replace(/[×x✕]/gi, "*").replace(/÷/g, "/").replace(/[−–]/g, "-").replace(/[£$€₦¥]/g, "").replace(/(\d),(?=\d{3}\b)/g, "$1").replace(/\s+/g, "");
  if (!/^[\d.+\-*/()]+%?$/.test(t)) return null;
  const q = t.replace(/%$/, ""); let i = 0;
  const num = () => {
    if (q[i] === "-") { i++; const v = num(); return v === null ? null : -v; }
    if (q[i] === "(") { i++; const v = add(); if (q[i++] !== ")") return null; return v; }
    const m = /^\d*\.?\d+/.exec(q.slice(i)); if (!m) return null; i += m[0].length; return +m[0];
  };
  const mul = () => { let v = num(); while (v !== null && (q[i] === "*" || q[i] === "/")) { const o = q[i++], w = num(); if (w === null || (o === "/" && !w)) return null; v = o === "*" ? v * w : v / w; } return v; };
  const add = () => { let v = mul(); while (v !== null && (q[i] === "+" || q[i] === "-")) { const o = q[i++], w = mul(); if (w === null) return null; v = o === "+" ? v + w : v - w; } return v; };
  const v = add();
  return v === null || i !== q.length || !Number.isFinite(v) ? null : v;
}
// true when a line holds a sum that does not add up. Lines without a plain sum pass.
export function wrongSum(line) {
  const sides = String(line).split(/[=≈]/);
  if (sides.length < 2) return false;
  // keep the sum itself when words stand around it: "Total: 40 + 55 = 95 loaves"
  const bare = (s, end) => { const m = s.trim().match(end ? /(?:^|[^\w.,])((?:[£$€₦¥(]|\d)[\d\s.,+\-−–×x✕*/÷()£$€₦¥]*%?)$/i : /^([£$€₦¥(\-−]?[\d£$€₦¥(][\d\s.,+\-−–×x✕*/÷()£$€₦¥]*%?)/i); return m ? m[1].trim().replace(/[.,]$/, "") : ""; };
  for (let k = 1; k < sides.length; k++) {
    const l = calc(bare(sides[k - 1], true)), rt = bare(sides[k], false), r = calc(rt);
    if (l === null || r === null) continue;
    if (!/[+\-−–×x✕*/÷]/i.test(bare(sides[k - 1], true)) && !/[+\-−–×x✕*/÷]/i.test(rt)) continue;
    const dec = (rt.match(/\.(\d+)/) || ["", ""])[1].length, near = line.includes("≈") ? 1 : 0.5;
    const ok = (a) => Math.abs(a - r) <= near * 10 ** -dec + 1e-9 && (Number.isInteger(a) && !line.includes("≈") ? Math.abs(a - r) < 1e-9 : true);
    if (!ok(l) && !(/%$/.test(rt) && ok(l * 100))) return true;
  }
  return false;
}

// Returns a board that is safe to draw, or null.
export function cleanBoard(b) {
  if (!b || typeof b !== "object" || !KINDS.includes(b.kind) || !Array.isArray(b.rows)) return null;
  const cut = (s, n) => String(s ?? "").replace(/\s+/g, " ").trim().replace(new RegExp("^(.{" + (n - 1) + "}).{2,}$"), (_, a) => a.replace(/\s+\S*$/, "") + "…");
  const code = b.kind === "code";
  let rows = b.rows.filter(Array.isArray).map((r) => r.slice(0, 5).map((c) => code ? String(c ?? "").replace(/\t/g, "  ").trimEnd().slice(0, 160) : cut(c, 260))).filter((r) => r.length && r.some((c) => c)).slice(0, b.kind === "table" ? 11 : code ? 14 : 8);
  if (b.kind === "bars") rows = rows.map(([l, v]) => [l, String(v ?? "").replace(/(\d),(?=\d{3}\b)/g, "$1").replace(/[£$€₦¥%\s]/g, "")]).filter(([l, v]) => l && v !== "" && Number.isFinite(+v) && +v >= 0);
  if (b.kind === "compare") rows = rows.filter((r) => r[1]).slice(0, 2);
  if (b.kind === "steps") rows = rows.map((r) => [r[0].replace(/^\s*(?:step\s*)?\d{1,2}\s*[.):]\s+/i, ""), ...r.slice(1)]).filter((r) => r[0]);
  if (b.kind === "map") rows = rows.slice(0, 5);
  if (b.kind === "table") { const w = (rows[0] || []).length; rows = rows.map((r) => Array.from({ length: w }, (_, i) => r[i] || "")); }
  const least = { map: 3, parts: 2, compare: 2, steps: 2, bars: 2, table: 2 }[b.kind] || 1;
  if (rows.length < least) return null;
  if (b.kind === "bars" && !rows.some((r) => +r[1] > 0)) return null;
  if (b.kind !== "code" && rows.some((r) => r.some(wrongSum))) return null;
  return { kind: b.kind, title: cut(b.title, 80), rows, mark: (Array.isArray(b.mark) ? b.mark : []).map((m) => cut(m, 80)).filter(Boolean).slice(0, 12) };
}

// Ties the marking to the lesson: a real exercise, its own criteria, and only words the learner really wrote.
export function cleanCheck(c, exercises, answer) {
  if (!c || typeof c !== "object") return null;
  const e = exercises.find((x) => x.id === c.exercise);
  if (!e || !Array.isArray(c.criteria)) return null;
  const same = c.criteria.length === e.criteria.length, low = String(answer).toLowerCase();
  const criteria = e.criteria.map((name, i) => {
    const k = same ? c.criteria[i] : c.criteria.find((x) => x && x.name === name);
    const q = k && k.met ? String(k.quote || "").trim() : "", at = q ? low.indexOf(q.toLowerCase()) : -1;
    return { name, met: !!(k && k.met), quote: at < 0 ? "" : String(answer).slice(at, at + q.length) };
  });
  return { exercise: e.id, passed: criteria.every((k) => k.met), criteria, tip: String(c.tip || "").trim().slice(0, 400) };
}
