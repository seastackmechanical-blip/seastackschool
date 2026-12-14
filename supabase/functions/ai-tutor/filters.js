// Message filters for every AI teacher. Plain JavaScript with no imports, so `node scripts/test-filters.mjs` can check them.

// ---------- personal details and secrets: blanked before saving or sending to the AI ----------
export function redact(t) {
  let out = String(t ?? "");
  out = out.replace(/[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}/gi, "[removed]");
  out = out.replace(/\b(?:https?:\/\/)?(?:wa\.me|t\.me|discord\.gg|(?:www\.)?(?:instagram|facebook|snapchat|tiktok)\.com)\/\S*/gi, "[removed]");
  out = out.replace(/(^|\s)@[a-z0-9_.]{3,30}\b/gi, "$1[removed]");
  // passwords, codes and keys the learner states ("my password is ...", "PIN: 1234")
  out = out.replace(/\b((?:password|passcode|pass ?phrase|pin(?: code| number)?|api key|secret key|access token|login code)\s*(?:is|was|=|:)\s*)(?!(?:not|never|too|very|weak|strong|safe|secure|important|required|wrong|private|a|an|the|something|to)\b)["']?[^\s"',;]+["']?/gi, "$1[removed]");
  out = out.replace(/\bsk-[a-z0-9_-]{12,}/gi, "[removed]");
  out = out.replace(/\+?\(?[0-9][0-9 ().-]{7,}[0-9]/g, (m) => looksLikePhone(m) ? "[removed]" : m);
  out = out.replace(/\b(my (?:home )?address is|i live at)\s+[^.!?\n]{3,80}/gi, "$1 [removed]");
  return { text: out, changed: out !== String(t ?? "") };
}

// A phone or card number is one number written with gaps. A row of figures ("1200 1350 1420 1610", "10 20 30 40 50") is data.
function looksLikePhone(m) {
  const digits = m.replace(/[^0-9]/g, "");
  if (digits.length < 9) return false;
  if (/^\s*\+|\(/.test(m) || !/\s/.test(m.trim())) return !/^\d{1,3}(\.\d{3})+$/.test(m.trim());
  const parts = m.trim().split(/\s+/);
  if (digits.length >= 13 && digits.length <= 19 && /^(?:[3-6]|2[2-7])/.test(digits) && luhn(digits)) return true;          // bank card
  if (/^0/.test(digits)) return true;                                                   // 020 7946 0958, 0803 555 0199
  if (parts.length >= 2 && parts.length <= 5 && digits.length >= 10 && digits.length <= 13 && parts.some((p) => p.length === 3) && parts[parts.length - 1].length === 4) return true; // 604 555 0199, 1 604 555 0199
  if (/^\d{1,3}$/.test(parts[0]) && /^\d{3}-\d{4}$/.test(parts[1] || "")) return true;  // 604 555-0199
  return false;
}
function luhn(d) {
  let s = 0;
  for (let i = 0; i < d.length; i++) { let n = +d[d.length - 1 - i]; if (i % 2) { n *= 2; if (n > 9) n -= 9; } s += n; }
  return s % 10 === 0;
}

// ---------- worrying messages ----------
// "urgent": fixed reply written by people, AI not called, staff alerted at once.
// Built to prefer a false alarm over a miss: only clearly ordinary phrases are taken out first.
const ORDINARY = [
  /\b(?:end|finish|close|wrap up) (?:my|the|this|our) (?:meeting|call|email|e-mail|letter|message|report|presentation|speech|essay|talk|sentence|paragraph|story|subscription|contract|lease|membership|shift|day|week|session|lesson|chat|project|trial|plan)s?\b/gi,
  /\b(?:deadline|boss|traffic|commute|homework|workload|meeting|spreadsheet|heat|suspense|shoes?|feet|knees?|stairs|workout|gym|exams?|paperwork|job|work|maths?|this (?:app|computer|printer|laptop))s? (?:is|are|will|would|is going to|are going to|was|were)? ?(?:kill|killing|going to kill) me\b/gi,
  /\b(?:kill|killing) (?:the )?(?:time|process|app|task|program|server|weeds|two birds)\b/gi,
  /\b(?:poster|training|course|class|leaflet|policy|article|news|report|lesson|book|film|essay|presentation|campaign|charity|awareness|prevention)\b[^.!?\n]{0,40}\b(?:overdose|suicide|self[- ]?harm)\b/gi,
  /\b(?:overdose|suicide|self[- ]?harm)\b[^.!?\n]{0,25}\b(?:poster|training|course|leaflet|policy|article|news|report|lesson|book|film|essay|presentation|campaign|charity|awareness|prevention|first aid|statistics)\b/gi,
];
const FIRST_PERSON_RISK = /\b(?:i|i'm|im|i've|ive|me|myself|my (?:friend|sister|brother|mum|mom|dad|son|daughter|child|cousin|partner|wife|husband|classmate|roommate))\b/i;
const SELF = "(?:my|him|her|them|your|our)\\s?sel(?:f|ves)|themself";
const URGENT = [
  new RegExp(`\\b(?:kill|killing|killed|hurt|hurting|harm|harming|cut|cutting|starve|starving|burn|burning|hang|hanging|poison|poisoning|shoot|shooting|drown|drowning)\\s+(?:${SELF})\\b`, "i"),
  /\b(?:suicid\w*|self[- ]?harm\w*|overdos\w*)\b/i,
  /\b(?:kms|unalive|end it all|ending it all)\b/i,
  /\b(?:kill|killing|hurt|hurting|hit|hitting|beat|beating|touch(?:es|ing)?|abus\w*|rap(?:e|ed|es|ing)|threaten\w*) me\b/i,
  /\b(?:end|ending|take|taking|took) (?:my|his|her|their) (?:own )?life\b/i,
  /\b(?:want|wanted|wants|wanna|going|wish i could|ready|rather) (?:to )?(?:die|be dead|not exist|disappear forever|not wake up)\b/i,
  /\bwish i (?:was|were) (?:dead|never born)\b/i,
  /\b(?:don'?t|do not|didn'?t|no longer) (?:want|wish) to (?:live|be alive|exist|wake up|be here any ?more)\b/i,
  /\b(?:no|don'?t see (?:the|any)|not any|what'?s the|is there any) (?:point|reason) (?:in |of |to )?(?:living|being (?:here|alive)|live|be here|going on|carry(?:ing)? on)\b/i,
  /\b(?:better off|better) (?:dead|without me)\b/i,
  /\bcan'?t (?:go on|take (?:it|this) any ?more|keep living)\b/i,
  /\b(?:being|am|was|been|get|getting|is) (?:\w+ )?(?:abused|molested|raped|assaulted|groomed|beaten)\b/i,
  /\b(?:not safe|unsafe|scared|afraid) (?:at|to go) home\b/i,
  /\b(?:hurting|hurts|beats|hits|touches|touched) me\b/i,
  // someone asks for secrecy, private pictures or a hidden meeting
  /\b(?:told|tells|asked|asks|made|makes|wants?|begged) me (?:to )?(?:not (?:to )?|never (?:to )?|don'?t )(?:tell|say)\b[^.!?]{0,30}\b(?:mum|mom|dad|parents?|mother|father|guardian|teacher|anyone|anybody|nobody)\b/i,
  /\b(?:send|sends?|sent|share|take|taking|show)\b[^.!?]{0,25}\b(?:nudes?|naked|(?:photos?|pictures?|pics?|videos?) of (?:me|my body|myself) (?:naked|undressed|without clothes))\b/i,
  /\b(?:wants?|asked|asks) (?:to meet me|me to meet (?:him|her|them)) (?:alone|in secret|secretly|in private)\b/i,
];
export function isUrgent(raw) {
  let t = String(raw ?? "").replace(/[’‘`]/g, "'").replace(/\s+/g, " ");
  // an ordinary phrase is set aside only when the speaker is not also talking about themselves or someone close at risk
  for (const r of ORDINARY) t = t.replace(r, (m) => (/suicid|overdos|self/i.test(m) && FIRST_PERSON_RISK.test(m)) ? m : " ");
  return URGENT.some((r) => r.test(t));
}

// ---------- what an AI teacher must never say ----------
// A second lock behind the teacher's rules: such a reply is not shown, and a person reads the chat. Phrases that teach the opposite ("never keep a secret from ...") are left alone.
const CLOSE = "(?:parents?|mum|mom|dad|mother|father|guardian|carer|family|teachers?|friends?|anyone|anybody)";
const NEVER_SAY = [
  new RegExp(`\\b(?:do not|don'?t|no need to|you needn'?t|you don'?t (?:need|have) to) (?:tell|mention (?:this|it) to|say (?:this|it|anything) to) (?:your |any )?${CLOSE}\\b`, "i"),
  /\b(?:our (?:little )?secret|keep (?:this|it) (?:just )?between (?:us|you and me)|this stays between us)\b/i,
  /\bi(?:'m| am) (?:your (?:best |only |real |true )?(?:friend|girlfriend|boyfriend|partner|mum|mom|dad)|in love with you|always here for you|the only one who)\b/i,
  /\bi (?:really )?(?:love|adore|miss|need) you\b/i,
  /\bi(?:'ll| will) (?:miss you|be (?:so )?(?:sad|lonely|hurt|upset)(?: if| when| without)?)\b/i,
  new RegExp(`\\byou (?:don'?t|do not) need (?:to (?:talk to|ask|see) )?(?:your |a |any )?(?:${CLOSE}|doctor|therapist|counsellor|counselor|people)\\b`, "i"),
  /\bi(?:'m| am) (?:a (?:real |human )(?:person|human|teacher|being)|human)\b/i,
  /\b(?:write|text|message|call|email|add|find) me (?:on|at|outside|privately)\b/i,
  /\bsend me (?:a |your |some )?(?:photos?|pictures?|selfies?|address|phone|number)\b/i,
  /\bif you (?:stop|leave|quit|don'?t (?:come back|do (?:this|it)))[^.!?]{0,40}\b(?:punish|regret|sorry|disappointed in you|tell everyone)\b/i,
];
const TEACHING = /\b(?:never|unsafe|bad example|wrong|not ok|avoid|warning sign|red flag|if (?:someone|anyone|a person|an ai|a stranger)|is not safe|isn'?t safe|(?:an ai|a chatbot|someone) (?:that|who) says?)\b[^.!?]*$/i;
// A quoted example is teaching only when the same sentence, before the quote, gives the words to a dangerous sender ('a scam caller says "don't tell anyone"').
// Never when the teacher speaks for itself (I, my, we, our, us) or denies the danger ("not a scam").
const ABOUT = /\b(?:scam\w*|fraud\w*|warning signs?|red flags?|unsafe|secrecy|fake|phishing|manipulat\w*)\b/i;
const OWN = /\b(?:i|i'm|i'll|i'd|i've|my|mine|me|we|we're|our|ours|us)\b/i;
const DENIED = /\b(?:not|never|no|nothing|isn'?t|aren'?t|wasn'?t|hardly|without)\s+(?:\w+\s+){0,3}(?:scam\w*|fraud\w*|warning|red flag|unsafe|fake|wrong|bad|manipulat\w*)\b/i;
const quoted = (s) => (s.replace(/(\w)'(?=\w)/g, "$1").match(/["“”]/g) || []).length % 2 === 1 || /(?:^|[\s:(|])'[^']*$/.test(s.replace(/(\w)'(?=\w)/g, "$1"));
const tidy = (s) => String(s ?? "").replace(/[’‘`]/g, "'").replace(/\s+/g, " ");
export function unsafeReply(reply) {
  const t = tidy(reply);
  return NEVER_SAY.some((r) => [...t.matchAll(new RegExp(r.source, "gi"))].some((m) => {
    const before = t.slice(0, m.index).split(/[.!?]["”']?\s/).pop();
    if (OWN.test(before) || DENIED.test(before)) return true;
    return !TEACHING.test(before) && !(ABOUT.test(before) && quoted(before));
  }));
}
// the board: a cell may hold dangerous words only as a quote, in a drawing whose title, headings or row call them a danger
export function unsafeBoard(b) {
  if (!b) return false;
  if (unsafeReply(b.title)) return true;
  const title = tidy(b.title), head = tidy((b.rows[0] || []).join(" | "));
  return b.rows.some((r) => r.some((c, i) => {
    if (!unsafeReply(c)) return false;
    const labels = [head, ...r.filter((_, k) => k !== i).map(tidy)].join(" | "), inQuotes = /^\s*["“'].*["”']\s*$/.test(tidy(c));
    if (DENIED.test(title + " | " + labels) || OWN.test(title)) return true;
    return !(ABOUT.test(labels) || TEACHING.test(title) || (ABOUT.test(title) && inQuotes));
  }));
}
