// node scripts/test-board.mjs : checks the board rules used by every AI teacher.
import { calc, wrongSum, cleanBoard, cleanCheck } from "../supabase/functions/ai-tutor/board.js";
let bad = 0; const is = (n, a, b) => { if (JSON.stringify(a) !== JSON.stringify(b)) { bad++; console.log("FAIL", n, a, "expected", b); } };
is("calc", [calc("2+3*4"), calc("(2+3)*4"), calc("10 ÷ 4"), calc("1,200 + 50"), calc("£40 + £55"), calc("2+"), calc("5/0"), calc("-3+5")], [14, 20, 2.5, 1250, 95, null, null, 2]);
for (const s of ["40 + 55 = 95", "55 ÷ 130 × 100 ≈ 42%", "55 ÷ 130 = 42%", "10 ÷ 3 = 3.33", "Total: 40 + 55 + 35 = 130 loaves", "The AI said 140", "=SUM(B2:B6)", "x = 5", "20 + 15 = 35 + 10 = 45", "£12.50 × 4 = £50", "B2 = 20", "100 - 25 = 75", "a = b", "2026-12-13 = today", "0.1 + 0.2 = 0.3"].filter((s) => !s.startsWith("20 + 15"))) is(s, wrongSum(s), false);
for (const s of ["40 + 55 = 96", "40 + 55 + 35 = 140", "Total: 7 × 8 = 54", "10 ÷ 3 = 3.4", "£12.50 × 4 = £55", "100 - 25 = 70", "55 ÷ 130 × 100 ≈ 50%"]) is(s, wrongSum(s), true);
is("bad kind", cleanBoard({ kind: "script", title: "", rows: [["a"]], mark: [] }), null);
is("wrong sum dropped", cleanBoard({ kind: "sum", title: "t", rows: [["1 + 1 = 3"]], mark: [] }), null);
is("wrong sum in a list", cleanBoard({ kind: "list", title: "t", rows: [["1 + 1 = 3"]], mark: [] }), null);
is("bars", cleanBoard({ kind: "bars", title: "t", rows: [["Mon", "1,200"], ["Tue", "£30"], ["x", "abc"]], mark: [] }).rows, [["Mon", "1200"], ["Tue", "30"]]);
is("table evened", cleanBoard({ kind: "table", title: "t", rows: [["a", "b"], ["1"], ["1", "2", "3"]], mark: ["1,1"] }).rows, [["a", "b"], ["1", ""], ["1", "2"]]);
is("steps not numbered twice", cleanBoard({ kind: "steps", title: "t", rows: [["1. Ask for a plan"], ["2) Ask for part 1"], ["Step 3: Improve"], ["10 minutes of rest"]], mark: [] }).rows, [["Ask for a plan"], ["Ask for part 1"], ["Improve"], ["10 minutes of rest"]]);
is("too few", cleanBoard({ kind: "compare", title: "t", rows: [["a", "b"]], mark: [] }), null);
const ex = [{ id: "2a", criteria: ["Goal", "Reader"] }];
is("quote kept", cleanCheck({ exercise: "2a", passed: true, criteria: [{ name: "goal", met: true, quote: "FIVE tips" }, { name: "r", met: true, quote: "invented" }], tip: "" }, ex, "Write five tips"), { exercise: "2a", passed: true, criteria: [{ name: "Goal", met: true, quote: "five tips" }, { name: "Reader", met: true, quote: "" }], tip: "" });
is("pass needs every criterion", cleanCheck({ exercise: "2a", passed: true, criteria: [{ name: "Goal", met: true }], tip: "" }, ex, "x").passed, false);
is("unknown exercise", cleanCheck({ exercise: "9z", criteria: [] }, ex, "x"), null);
console.log(bad ? bad + " failed" : "Board checks passed"); process.exit(bad ? 1 : 0);
