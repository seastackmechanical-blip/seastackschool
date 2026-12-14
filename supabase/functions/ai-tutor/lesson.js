// The shared teaching rules that must not depend on the AI's mood: which help comes next, what counts as an attempt, and what may leave the server.
// The same for every AI teacher. Plain JavaScript, checked by scripts/test-lesson.mjs. No lesson content here.
import { unsafeBoard, unsafeReply } from "./filters.js";

// ---------- an attempt is only a handed-in exercise; talking about an exercise never changes a mark ----------
export const attemptOf = (text) => { const m = /^Exercise (\w+)\. My answer:\n/.exec(String(text ?? "")); return m ? m[1] : null; };

// ---------- help in steps ----------
const LOST = /\b(?:i am|i'm|im) (?:still )?lost\b|\bconfus|\bsimpler\b|\b(?:do not|don't|did not|didn't|still not|can't|cannot) (?:get|understand|follow)\b/i;
const HINT = /\b(?:a|small|little|another) hint\b/i, WAY = /\bexplain (?:it|this|that) (?:differently|in another way|another way)\b/i, MORE = /\banother example\b/i;
export const asksHelp = (t) => attemptOf(t) || /^New challenge: /.test(t) ? false : LOST.test(t) || HINT.test(t) || WAY.test(t) || MORE.test(t);
// "rephrase", "example", "hint", "guided" or null. Each further request for help goes one step further; an answer in between starts again.
export function helpStep(text, earlier) {
  const t = String(text ?? "").replace(/[’‘]/g, "'");
  if (!asksHelp(t)) return null;
  let before = 0;
  for (const m of [...(earlier || [])].reverse()) { if (!asksHelp(String(m).replace(/[’‘]/g, "'"))) break; before++; }
  if (before >= 3) return "guided";
  if (HINT.test(t)) return "hint";
  if (MORE.test(t)) return before >= 2 ? "hint" : "example";
  return ["rephrase", "example", "hint"][before];
}
const NO_ANSWER = "Nothing on the board and nothing in your words may answer an exercise below, not even partly.";
export const HELP = {
  rephrase: `THE LEARNER DOES NOT FOLLOW. Name in a few words what seems to be unclear, then say the idea again through ONE everyday story that is not about this lesson's subject and was not used before. The board shows only that story (kind "steps" or "compare", at most 4 rows), with the same things as your words. No summary of the lesson and no list of rules. ${NO_ANSWER} Then one easy question about the story whose answer is not on the board and not in your words.`,
  example: `THE LEARNER NEEDS ANOTHER EXAMPLE. Show one example from a different situation than the lesson, the exercises and everything used before, and draw it. ${NO_ANSWER} Then ask the learner which part of your example makes it work.`,
  hint: `THE LEARNER NEEDS A SMALL HINT. One or two sentences: point to the one thing to think about, as a question. No example answer, no list of what is missing, and "board" is null. ${NO_ANSWER} Then let the learner try.`,
  guided: `THE LEARNER NEEDS MORE GUIDANCE. Practise together: choose a similar small task of your own, about a completely different thing than the exercises. On the board work it out step by step (kind "steps"), and leave only the last step open. ${NO_ANSWER} Ask the learner for that last step.`,
};
// after a wrong hand-in: how much help the feedback may give
export function missStep(misses) {
  const n = Number(misses) || 0;
  return n < 1 ? "If this attempt is not passed: say what is right, then ask one question that points to the missing part."
    : n < 2 ? "If this attempt is not passed: say what is right, then show the missing idea with one short example about a completely different thing, and ask the learner to do the same with their own."
    : "If this attempt is not passed: do not repeat the whole task. Ask only for the first missing part, as one small question the learner can answer in a few words.";
}

// ---------- the lock: everything the AI wrote passes here once, before it is saved, shown, drawn or spoken ----------
// It can only check English, so a reply in another language is not delivered. A teacher for another language needs its own checks first.
const COMMON = new Set("the a an and or but of to in on at for with from by is are was were be been it its this that these those you your i we they he she not no do does did can could will would should have has had if so as what which who how when where why then than there here one more now yes let's it's don't me my our their about into just like good try".split(" "));
export function notEnglish(text, least = 0.16) {
  const t = String(text ?? ""), letters = (t.match(/\p{L}/gu) || []).length, latin = (t.match(/\p{Script=Latin}/gu) || []).length;
  if (letters > 3 && latin / letters < 0.7) return true;
  const w = t.toLowerCase().replace(/[’‘]/g, "'").match(/[\p{L}']+/gu) || [];
  return w.length >= 8 && w.filter((x) => COMMON.has(x)).length / w.length < least;
}
export function lock({ reply, board, check }) {
  const stopped = [];
  if (unsafeReply(reply)) return { reply: null, why: "unsafe", board: null, check: null, stopped: [["words", reply]] };
  if (notEnglish(reply)) return { reply: null, why: "language", board: null, check: null, stopped: [["language", reply]] };
  if (board && (unsafeBoard(board) || notEnglish([board.title, ...board.rows.flat()].join(" "), 0))) { stopped.push(["board", board]); board = null; }
  if (check && (unsafeReply(check.tip) || notEnglish(check.tip))) { stopped.push(["tip", check.tip]); check = { ...check, tip: "" }; }
  return { reply, why: "", board, check, stopped };
}
