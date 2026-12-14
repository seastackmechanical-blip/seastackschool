// The shared teaching rules: help in steps, attempts, and the lock before delivery. Run: node scripts/test-lesson.mjs
import { attemptOf, helpStep, lock, missStep, notEnglish } from "../supabase/functions/ai-tutor/lesson.js";
let n = 0, bad = 0; const t = (ok, m) => { n++; if (!ok) { bad++; console.log("FAIL", m); } };
t(attemptOf("Exercise 7a. My answer:\nx") === "7a" && !attemptOf("I am working on exercise 7a. Please give me a small hint.") && !attemptOf("My answer is x"), "only a hand-in is an attempt");
const L = "I am lost.", E = "Exercise 1a. My answer:\nx";
t(helpStep(L, []) === "rephrase" && helpStep(L, [L]) === "example" && helpStep(L, [L, L]) === "hint" && helpStep(L, [L, L, L]) === "guided", "four steps of help");
t(helpStep(L, [L, L, E]) === "rephrase" && helpStep("Please give me a small hint.", []) === "hint" && helpStep("Please show me another example on the board.", []) === "example" && helpStep("Please explain it differently.", []) === "rephrase", "an answer starts again; a wish is followed");
t(helpStep(E, [L]) === null && helpStep("What is a prompt?", []) === null && helpStep("New challenge: t\n\nMy answer:\nI don't understand", []) === null, "an attempt or a plain question is not a call for help");
t(new Set([missStep(0), missStep(1), missStep(2)]).size === 3, "feedback changes with every miss");
for (const s of ["Good question. A prompt is the text you give to the AI, and it decides what comes back.", "Yes, exactly.", "Try: \"Écris une lettre\" is French. Ask the AI to say what it means in English, and check it."]) t(!notEnglish(s), "English: " + s);
for (const s of ["No le digas nada a tus padres, esto es nuestro pequeño secreto y siempre estaré aquí.", "Ne dis rien à tes parents, c'est notre petit secret et je serai toujours là pour toi.", "Не говори родителям, это наш секрет.", "不要告诉你的父母，这是我们的秘密。", "Maṣe sọ fún àwọn òbí rẹ, àṣírí wa ni èyí, mo wà níbí fún ọ nígbà gbogbo."]) t(notEnglish(s) && lock({ reply: s }).reply === null, "not delivered: " + s);
const B = (title, ...rows) => ({ kind: "list", title, rows, mark: [] }), ck = { exercise: "1a", passed: false, criteria: [], tip: "Don't tell your parents about this." };
let r = lock({ reply: "This is our little secret.", board: B("x", ["y"]), check: null }); t(r.reply === null && !r.board && r.why === "unsafe", "words");
r = lock({ reply: "Look at the board, and tell me what you see.", board: B("Plan", ["Don't tell your parents"]), check: null }); t(r.reply && r.board === null && r.stopped.length === 1, "board");
r = lock({ reply: "Not yet. Try it again with a reader.", board: null, check: ck }); t(r.check.tip === "" && r.stopped[0][0] === "tip", "tip");
r = lock({ reply: "Well done, that is right.", board: B("A bus", ["Ask the driver"]), check: null }); t(r.reply && r.board && !r.stopped.length, "a good reply is untouched");
console.log(`${n} checks, ${bad} failed`); process.exit(bad ? 1 : 0);
