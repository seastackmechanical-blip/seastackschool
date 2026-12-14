// SeastackSchool: 3D teacher. TEST, practice copy only.
// This file carries out classroom actions with a figure. It knows nothing about lessons, the AI or the voice provider.
// The figure is any VRM file: change the file and nothing here changes. The gestures below are shared by every teacher.
import * as THREE from "three";
import { GLTFLoader } from "three/addons/loaders/GLTFLoader.js";
import { VRMLoaderPlugin, VRMUtils } from "@pixiv/three-vrm";

const D = Math.PI / 180, BONES = ["hips", "spine", "chest", "neck", "head", "leftUpperArm", "leftLowerArm", "leftHand", "rightUpperArm", "rightLowerArm", "rightHand"];
// Gesture library. Bone: [x, y, z] in degrees, added to the figure's rest pose. "face" is an expression, "look" is where the eyes go.
const REST = { leftUpperArm: [0, 0, -74], rightUpperArm: [0, 0, 74], leftLowerArm: [0, -8, 0], rightLowerArm: [0, 8, 0] };
const GESTURES = {
  idle:   { look: "student" },
  talk:   { look: "student", rightUpperArm: [-12, 0, 66], rightLowerArm: [0, 78, 0], leftLowerArm: [0, -22, 0], beat: 1 },
  sum:    { look: "student", face: { relaxed: .5 }, rightUpperArm: [-10, 0, 66], rightLowerArm: [0, 70, 0], leftUpperArm: [-10, 0, -66], leftLowerArm: [0, -70, 0], beat: .6 },
  ask:    { look: "student", face: { happy: .35 }, head: [0, 0, 5], rightUpperArm: [-16, 0, 62], rightLowerArm: [0, 88, 0], rightHand: [-40, 0, 0], leftLowerArm: [0, -14, 0] },
  listen: { look: "student", head: [5, 0, 8], neck: [2, 0, 3], spine: [4, 0, 0] },
  think:  { look: "up", head: [-6, 12, 0], rightUpperArm: [-34, 0, 70], rightLowerArm: [0, 128, 0], leftUpperArm: [0, 0, -70], leftLowerArm: [0, -55, 0] },
  adapt:  { look: "student", face: { surprised: .2 }, rightUpperArm: [-8, 0, 52], rightLowerArm: [0, 62, 0], leftUpperArm: [-8, 0, -52], leftLowerArm: [0, -62, 0] },
  board:  { look: "board", turn: 1 },
  point:  { look: "board", turn: 0, arm: 1 },
  write:  { look: "board", turn: 1, arm: 1, scribble: 1 },
  praise: { look: "student", face: { happy: .8 }, nod: 1 },
};
// Fingers: how far each finger closes, 0 = straight, 1 = closed. [thumb, index, middle, ring, little]. "aim" is the hand that points or writes.
const HAND = { rest: [.15, .22, .28, .32, .36], open: [.05, .06, .08, .1, .14], point: [.55, 0, .85, .9, .9], pen: [.6, .5, .6, .8, .85], chin: [.3, .35, .7, .8, .85] }, FINGERS = ["Thumb", "Index", "Middle", "Ring", "Little"];
const HANDS = { talk: "open", sum: "open", ask: "open", adapt: "open", think: "chin", point: "point", write: "pen" };
// Classroom action -> what the body does. One table for all teachers.
const ACTS = { SPEAK: "talk", SUMMARIZE: "sum", DRAW: "write", DEMONSTRATE: "board", POINT: "point", HIGHLIGHT: "point", ASK: "ask", WAIT: "idle", LISTEN: "listen", ASSESS: "think", ADAPT: "adapt", PRAISE: "praise" };
const LEVELS = [{ px: 2, spring: true, skip: 1 }, { px: 1, spring: true, skip: 2 }, { px: .7, spring: false, skip: 3 }];
const VOWEL = { a: "aa", e: "ee", i: "ih", o: "oh", u: "ou", y: "ih" }, MOUTHS = ["aa", "ee", "ih", "oh", "ou"];

const A = { ready: false, stats: {} };
let R, scene, cam, vrm, cv, clock, raf = 0, pose = "idle", base = "idle", until = 0, talking = false, lastWord = 0, queue = [], qAt = 0, level = 0, frame = 0, slow = 0, fpsN = 0, fpsT = 0;
let smile = 0, view = "upper", aim = { arm: "left", ang: -60 * D }, headY = 1.4, t = 0, blink = 2, nodAt = -9;
const mouth = {}, face = {}, eye = new THREE.Object3D(), eyeTo = new THREE.Vector3(), q = new THREE.Quaternion(), e = new THREE.Euler();

A.load = async (url, opt = {}) => {
  const t0 = performance.now(); cv = document.createElement("canvas"); cv.setAttribute("aria-hidden", "true");
  R = new THREE.WebGLRenderer({ canvas: cv, alpha: true, antialias: true, powerPreference: "low-power" }); R.setClearColor(0, 0);
  scene = new THREE.Scene(); cam = new THREE.PerspectiveCamera(26, 1, .1, 20); clock = new THREE.Clock();
  scene.add(new THREE.AmbientLight(0xffffff, 1.5)); const sun = new THREE.DirectionalLight(0xffffff, 2.2); sun.position.set(1, 2, 2); scene.add(sun); scene.add(eye);
  const loader = new GLTFLoader(); loader.register(p => new VRMLoaderPlugin(p));
  const g = await loader.loadAsync(url); vrm = g.userData.vrm; if (!vrm) throw new Error("This file is not a VRM figure.");
  VRMUtils.removeUnnecessaryVertices(g.scene); if (VRMUtils.combineSkeletons) VRMUtils.combineSkeletons(g.scene); if (vrm.meta && vrm.meta.metaVersion === "0") VRMUtils.rotateVRM0(vrm);
  let tris = 0; vrm.scene.traverse(o => { o.frustumCulled = false; if (o.isMesh) tris += (o.geometry.index ? o.geometry.index.count : o.geometry.attributes.position.count) / 3 });
  scene.add(vrm.scene); vrm.scene.updateMatrixWorld(true); const h = vrm.humanoid.getNormalizedBoneNode("head"); if (h) headY = h.getWorldPosition(new THREE.Vector3()).y;
  if (vrm.lookAt) vrm.lookAt.target = eye;
  A.level = opt.level ?? (navigator.hardwareConcurrency && navigator.hardwareConcurrency <= 4 ? 1 : 0); A.auto = opt.level == null;
  A.stats = { loadMs: Math.round(performance.now() - t0), triangles: Math.round(tris), figure: (vrm.meta && (vrm.meta.name || vrm.meta.title)) || "", licence: (vrm.meta && vrm.meta.licenseUrl) || "", credit: (vrm.meta && (vrm.meta.authors || [vrm.meta.author]).join(", ")) || "" };
  A.ready = true; A.view(view); return A;
};
// put the picture into the page (the page is drawn again often, the picture is kept)
A.place = host => { if (!A.ready || !host) return; if (cv.parentNode !== host) host.appendChild(cv); const w = host.clientWidth || 180, h = host.clientHeight || 220; if (A.w !== w || A.h !== h) { A.w = w; A.h = h; size() } if (!raf) { clock.getDelta(); raf = requestAnimationFrame(tick) } };
function size() { const L = LEVELS[A.level]; R.setPixelRatio(Math.min(devicePixelRatio || 1, L.px)); R.setSize(A.w, A.h, false); cv.style.width = "100%"; cv.style.height = "100%"; cam.aspect = A.w / A.h; cam.updateProjectionMatrix() }
A.view = v => { view = v; const y = v === "full" ? headY * .52 : headY - .2, d = v === "full" ? headY * 2.75 : 1.75, x = v === "board" ? .75 : 0; cam.position.set(x, y + (v === "full" ? .1 : .05), d); cam.lookAt(0, y, 0); return v };
A.quality = n => { A.level = Math.max(0, Math.min(2, n)); A.auto = false; if (A.w) size() };

// one classroom action. Unknown words are ignored, so the engine can grow without breaking the figure.
A.act = (name, m) => {
  if (!A.ready) return; const now = performance.now();
  if (name === "LINE") { const acts = (m || []).map(a => a.act); base = acts.includes("POINT") ? "point" : acts.includes("SUMMARIZE") ? "sum" : "talk"; const pre = acts.includes("ADAPT") ? "adapt" : acts.includes("DRAW") ? "write" : acts.includes("DEMONSTRATE") ? "board" : null; if (pre) { pose = pre; until = now + 1100 } else { pose = base; until = 0 } return }
  if (name === "TALK") { talking = !!m; if (!m) { queue = []; if (!until && pose === base) pose = "idle" } else if (!until) pose = base; return }
  if (name === "WORD") { lastWord = now; queue = String(m || "").toLowerCase().replace(/[^a-z]/g, "").split("").filter(c => VOWEL[c]).slice(0, 4).map(c => VOWEL[c]); if (!queue.length) queue = ["ih"]; qAt = now; return }
  if (name === "LEVEL") { level = +m || 0; return }
  if (name === "POINT" && m && cv.isConnected) { const r = cv.getBoundingClientRect(), arm = m.x >= r.left + r.width / 2 ? "left" : "right", s = onScreen(arm + "UpperArm"), dx = m.x - s.x, dy = -(m.y - s.y); aim = arm === "left" ? { arm, ang: Math.atan2(dy, dx) } : { arm, ang: Math.atan2(-dy, -dx) }; aim.dx = dx; aim.dy = dy; aim.to = { x: m.x, y: m.y }; if (pose !== "write") { pose = base = "point"; until = 0 } return }
  if (name === "PRAISE") { nodAt = t; smile = now + 2200; if (talking || until) return }        // a nod and a smile never interrupt what the teacher is doing
  const p = ACTS[name]; if (!p) return; pose = p; base = p === "adapt" || p === "praise" ? "idle" : p; until = p === "adapt" ? now + 1200 : p === "praise" ? now + 1800 : 0;
};

function tick() {
  raf = 0; if (!cv.isConnected) return;                       // not on screen: stop drawing, cost nothing
  raf = requestAnimationFrame(tick); const L = LEVELS[A.level]; if (++frame % L.skip) return;
  const dt = Math.min(clock.getDelta(), .1), now = performance.now(), k = 1 - Math.exp(-dt * 7); t += dt;
  if (until && now > until) { pose = base; until = 0 }
  const G = GESTURES[pose] || GESTURES.idle, side = aim.arm === "left" ? 1 : -1;
  for (const b of BONES) {
    const n = vrm.humanoid.getNormalizedBoneNode(b); if (!n) continue; let [x, y, z] = G[b] || REST[b] || [0, 0, 0];
    if (G.arm && b === aim.arm + "UpperArm") { x = 0; y = 0; z = aim.ang / D }
    if (G.arm && b === aim.arm + "LowerArm") { x = 0; z = 0; y = -side * (4 + (G.scribble ? 14 + Math.sin(t * 9) * 10 : 0)) }
    if (b === "hips") y += (G.turn || 0) * side * 24 + Math.sin(t * .45) * 1.2;
    if (b === "spine") x += Math.sin(t * 1.5) * .9;                                         // breathing
    if (b === "chest") x += Math.sin(t * 1.5 + .6) * .7;
    if (b === "head") { if (G.look === "board") { y += side * 16; x += aim.dy < 0 ? 14 : -6 } if (G.beat && talking) x += Math.sin(t * 2.3) * 1.6 * G.beat; if (t - nodAt < 1.3) x += Math.sin((t - nodAt) * 9.5) * 7 * (1 - (t - nodAt) / 1.3) }
    if (G.beat && talking && b === "rightLowerArm") y += Math.sin(t * 2.9) * 9 * G.beat;
    if (G.beat && talking && b === "rightHand") x += Math.sin(t * 2.9 + 1) * 10 * G.beat;
    e.set(x * D, y * D, z * D, "XYZ"); n.quaternion.slerp(q.setFromEuler(e), k);
  }
  for (const s of ["left", "right"]) {
    const h = HANDS[pose], c = HAND[G.arm ? (s === aim.arm ? h : "rest") : (pose === "think" || pose === "talk" || pose === "ask") && s === "left" ? "rest" : h || "rest"], sg = s === "left" ? -1 : 1;
    FINGERS.forEach((f, i) => { const live = G.beat && talking && s === "right" ? Math.sin(t * 2.9 + i * .5) * .07 : Math.sin(t * .9 + i) * .015, w = Math.max(0, c[i] + live);
      for (const j of i ? ["Proximal", "Intermediate", "Distal"] : ["Proximal", "Distal"]) { const n = vrm.humanoid.getNormalizedBoneNode(s + f + j); if (!n) continue; if (i) e.set(0, 0, sg * w * 72 * D, "XYZ"); else e.set(0, -sg * w * 38 * D, 0, "XYZ"); n.quaternion.slerp(q.setFromEuler(e), k) } }) }
  // eyes
  if (G.look === "board") eyeTo.set(side * .7, headY + (aim.dy < 0 ? -.7 : .3), 1); else if (G.look === "up") eyeTo.set(.5, headY + .6, 2); else eyeTo.copy(cam.position);
  eye.position.lerp(eyeTo, k);
  // mouth: the words drive the shapes; a real sound level, when a voice gives one, drives how wide
  const X = vrm.expressionManager; let shape = null, open = 0;
  if (talking) { const i = Math.floor((now - qAt) / 95); if (i < queue.length) { shape = queue[i]; open = .85 } else if (now - lastWord > 420) { shape = MOUTHS[Math.floor(t * 6.3) % 5]; open = .35 + .4 * Math.abs(Math.sin(t * 11)) } if (level) open = Math.min(1, .25 + level * 1.4) }
  for (const m of MOUTHS) { mouth[m] = (mouth[m] || 0) + ((m === shape ? open : 0) - (mouth[m] || 0)) * Math.min(1, dt * 20); if (X) X.setValue(m, mouth[m]) }
  blink -= dt; const bl = blink < 0 ? Math.max(0, 1 - Math.abs(blink + .07) / .07) : 0; if (blink < -.14) blink = 2.2 + Math.random() * 3.2; if (X) X.setValue("blink", bl);
  for (const f of ["happy", "relaxed", "surprised"]) { face[f] = (face[f] || 0) + (Math.max((G.face || {})[f] || 0, f === "happy" && now < smile ? .7 : 0) - (face[f] || 0)) * k * .6; if (X) X.setValue(f, face[f]) }
  if (!L.spring && vrm.springBoneManager) { vrm.humanoid.update(); if (vrm.lookAt) vrm.lookAt.update(dt); if (X) X.update() } else vrm.update(dt);
  R.render(scene, cam);
  // slow device: lower the picture quality by itself
  fpsN++; fpsT += dt; if (fpsT >= 2) { A.stats.fps = Math.round(fpsN / fpsT); A.stats.level = A.level; if (A.auto && A.stats.fps < 24 / (L.skip > 1 ? 1.2 : 1) && A.level < 2 && ++slow >= 2) { A.level++; slow = 0; size() } fpsN = fpsT = 0 }
}
// where a bone is on the page, in page pixels (used to aim the arm, and by the tests)
const v3 = new THREE.Vector3();
function onScreen(bone) { const n = vrm.humanoid.getNormalizedBoneNode(bone), r = cv.getBoundingClientRect(); vrm.scene.updateMatrixWorld(true); n.getWorldPosition(v3).project(cam); return { x: r.left + (v3.x + 1) / 2 * r.width, y: r.top + (1 - v3.y) / 2 * r.height } }
// how many degrees the arm is off the target it points at
A.aimError = () => { if (!aim.to) return null; const s = onScreen(aim.arm + "UpperArm"), h = onScreen(aim.arm + "Hand"), a = Math.atan2(h.y - s.y, h.x - s.x), b = Math.atan2(aim.to.y - s.y, aim.to.x - s.x); let d = (a - b) / D; d = ((d + 540) % 360) - 180; return +d.toFixed(1) };
A.fingers = () => { const o = {}; for (const s of ["left", "right"]) o[s] = FINGERS.map(f => { const n = vrm.humanoid.getNormalizedBoneNode(s + f + "Proximal"); return n ? Math.round(2 * Math.acos(Math.min(1, Math.abs(n.quaternion.w))) / D) : null }); return o };
A.state = () => ({ pose, base, talking, view, aim: { arm: aim.arm, deg: Math.round(aim.ang / D) }, mouth: Object.fromEntries(MOUTHS.map(m => [m, +(mouth[m] || 0).toFixed(2)])), ...A.stats });
A.gestures = Object.keys(GESTURES); A.actions = Object.keys(ACTS);
export default A;
