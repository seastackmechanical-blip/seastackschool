// SeastackSchool: 3D teacher. TEST, practice copy only.
// This file carries out classroom actions with a figure. It knows nothing about lessons, the AI or the voice provider.
// The figure is any VRM file: change the file and nothing here changes. The gestures below are shared by every teacher.
import * as THREE from "three";
import { GLTFLoader } from "three/addons/loaders/GLTFLoader.js";
import { VRMLoaderPlugin, VRMUtils } from "@pixiv/three-vrm";

const D = Math.PI / 180, BONES = ["hips", "spine", "chest", "neck", "head", "leftUpperArm", "leftLowerArm", "leftHand", "rightUpperArm", "rightLowerArm", "rightHand", "leftUpperLeg", "leftLowerLeg", "rightUpperLeg", "rightLowerLeg"];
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
  care:   { look: "student", face: { relaxed: .6 }, head: [4, 0, 6], rightUpperArm: [-10, 0, 68], rightLowerArm: [0, 60, 0] },
  praise: { look: "student", face: { happy: .8 }, nod: 1 },
};
// Fingers: how far each finger closes, 0 = straight, 1 = closed. [thumb, index, middle, ring, little]. "aim" is the hand that points or writes.
const HAND = { rest: [.15, .22, .28, .32, .36], open: [.05, .06, .08, .1, .14], point: [.55, 0, .85, .9, .9], pen: [.6, .5, .6, .8, .85], chin: [.3, .35, .7, .8, .85] }, FINGERS = ["Thumb", "Index", "Middle", "Ring", "Little"];
const HANDS = { talk: "open", sum: "open", ask: "open", adapt: "open", think: "chin", point: "point", write: "pen" };
// Classroom action -> what the body does. One table for all teachers.
const ACTS = { SPEAK: "talk", SUMMARIZE: "sum", DRAW: "write", DEMONSTRATE: "board", POINT: "point", HIGHLIGHT: "point", ASK: "ask", WAIT: "idle", LISTEN: "listen", ASSESS: "think", ADAPT: "adapt", PRAISE: "praise", CARE: "care" };
const LEVELS = [{ px: 2, spring: true, skip: 1 }, { px: 1, spring: true, skip: 2 }, { px: .7, spring: false, skip: 3 }];
const VOWEL = { a: "aa", e: "ee", i: "ih", o: "oh", u: "ou", y: "ih" }, MOUTHS = ["aa", "ee", "ih", "oh", "ou"];

const A = { ready: false, stats: {}, onfail: null };
let calm = false, broken = 0, turn = 0, cpu = 0, cpuN = 0;                     // calm: no walking, no swaying; broken: pictures in a row that failed
let R, scene, cam, vrm, cv, clock, raf = 0, pose = "idle", base = "idle", until = 0, talking = false, lastWord = 0, queue = [], qAt = 0, level = 0, frame = 0, slow = 0, fpsN = 0, fpsT = 0;
let offAt = 0, again = false, maxX = 99, lean = 0, px = 0, goX = 0, homeX = 0, step = 0, facing = 0, stage = false, energy = 1;           // walking, and how lively this teacher is
let smile = 0, view = "upper", aim = { arm: "left", ang: -60 * D }, headY = 1.4, t = 0, blink = 2, nodAt = -9;
const mouth = {}, face = {}, eye = new THREE.Object3D(), eyeTo = new THREE.Vector3(), q = new THREE.Quaternion(), e = new THREE.Euler();

A.load = async (url, opt = {}) => {
  const t0 = performance.now(); A.free(); const mine = turn; cv = document.createElement("canvas"); cv.setAttribute("aria-hidden", "true"); cv.addEventListener("webglcontextlost", lost);
  R = new THREE.WebGLRenderer({ canvas: cv, alpha: true, antialias: true, powerPreference: "low-power" }); R.setClearColor(0, 0);
  scene = new THREE.Scene(); cam = new THREE.PerspectiveCamera(26, 1, .1, 20); clock = new THREE.Clock();
  scene.add(new THREE.AmbientLight(0xffffff, 1.5)); const sun = new THREE.DirectionalLight(0xffffff, 2.2); sun.position.set(1, 2, 2); scene.add(sun); scene.add(eye);
  const loader = new GLTFLoader(); loader.register(p => new VRMLoaderPlugin(p));
  const g = await loader.loadAsync(url); if (mine !== turn) { if (g.userData.vrm) VRMUtils.deepDispose(g.userData.vrm.scene); throw new Error("stopped") } vrm = g.userData.vrm; if (!vrm) throw new Error("This file is not a VRM figure.");
  VRMUtils.removeUnnecessaryVertices(g.scene); if (VRMUtils.combineSkeletons) VRMUtils.combineSkeletons(g.scene); if (vrm.meta && vrm.meta.metaVersion === "0") VRMUtils.rotateVRM0(vrm);
  for (const n of opt.hide || []) { const o = vrm.scene.getObjectByName(n); if (o) o.visible = false }          // parts of a figure that stand in front of the board
  let tris = 0, bytes = 0; const seen = new Set(), tex = new Set(); vrm.scene.traverse(o => { o.frustumCulled = false; if (o.geometry && !seen.has(o.geometry)) { seen.add(o.geometry); for (const a of [...Object.values(o.geometry.attributes), o.geometry.index, ...Object.values(o.geometry.morphAttributes).flat()]) if (a && a.array) bytes += a.array.byteLength } if (o.material) for (const m of [o.material].flat()) for (const v of [...Object.values(m), ...Object.values(m.uniforms || {}).map(u => u && u.value)]) if (v && v.isTexture && v.image && !tex.has(v.source)) { tex.add(v.source); bytes += (v.image.width || 0) * (v.image.height || 0) * 4 * 1.33 } if (o.isMesh) tris += (o.geometry.index ? o.geometry.index.count : o.geometry.attributes.position.count) / 3 });
  scene.add(vrm.scene); vrm.scene.updateMatrixWorld(true); const h = vrm.humanoid.getNormalizedBoneNode("head"); if (h) headY = h.getWorldPosition(new THREE.Vector3()).y;
  if (vrm.lookAt) vrm.lookAt.target = eye;
  A.level = opt.level ?? (navigator.hardwareConcurrency && navigator.hardwareConcurrency <= 4 ? 1 : 0); A.auto = opt.level == null;
  A.stats = { loadMs: Math.round(performance.now() - t0), triangles: Math.round(tris), graphicsMB: Math.round(bytes / 1048576), figure: (vrm.meta && (vrm.meta.name || vrm.meta.title)) || "", licence: (vrm.meta && vrm.meta.licenseUrl) || "", credit: (vrm.meta && (vrm.meta.authors || [vrm.meta.author]).join(", ")) || "" };
  A.ready = true; broken = 0; A.view(view); return A;
};
// the figure failed (the graphics card stopped, or the same picture failed three times): tell the classroom, which goes on with the drawn teacher
function lost(ev) { ev.preventDefault(); fail("graphics") }
function fail(why) { if (!A.ready) return; const f = A.onfail; A.free(); A.stats.failed = why; if (f) f(why) }
// give the memory back. The figure can be loaded again afterwards.
A.free = () => { turn++; A.ready = false;          // a figure that is still loading is dropped when it arrives
  cancelAnimationFrame(raf); raf = 0; if (cv) { cv.removeEventListener("webglcontextlost", lost); cv.remove() } if (vrm) VRMUtils.deepDispose(vrm.scene); if (R) { R.dispose(); R.forceContextLoss() } R = vrm = scene = cv = null; A.w = A.h = 0; px = goX = homeX = facing = 0; aim = { arm: "left", ang: -60 * D }; pose = base = "idle"; until = 0; talking = false; queue = []; for (const o of [mouth, face]) for (const k in o) o[k] = 0 };
A.calm = on => { calm = !!on; if (calm) goX = px };
// put the picture into the page (the page is drawn again often, the picture is kept)
A.place = host => { if (!A.ready || !host) return; if (cv.parentNode !== host) host.appendChild(cv); const w = host.clientWidth || 180, h = host.clientHeight || 220; if (A.w !== w || A.h !== h) { A.w = w; A.h = h; size() } if (!raf) { clock.getDelta(); raf = requestAnimationFrame(tick) } };
function size() { const L = LEVELS[A.level]; R.setPixelRatio(Math.min(devicePixelRatio || 1, L.px)); R.setSize(A.w, A.h, false); cv.style.width = "100%"; cv.style.height = "100%"; cam.aspect = A.w / A.h; cam.updateProjectionMatrix() }
A.view = v => { view = v; const y = v === "full" ? headY * .52 : v === "stage" ? headY - .37 : headY - .2, d = v === "full" ? headY * 2.75 : v === "stage" ? 2.75 : 1.75, x = v === "board" ? .75 : 0; cam.position.set(x, y + (v === "full" ? .1 : .05), d); cam.lookAt(0, y, 0); return v };
// a wide picture that also covers the board: the teacher has a place (0 = left edge, 1 = right edge) and walks to the board
// "limit": how far (0-1) the teacher may walk, so that the body never hides what the student has to read
A.stage = (on, at = .18, limit = 1) => { stage = !!on; maxX = 99; if (!cv) return; if (!on) { px = goX = homeX = 0; return } homeX = goX = px = worldAt((cv.getBoundingClientRect().left + A.w * at), 0).x; if (limit < 1) maxX = worldAt((cv.getBoundingClientRect().left + A.w * limit), 0).x };
A.persona = p => { energy = Math.max(.3, Math.min(1.6, +(p && p.energy) || 1)) };
const ray = new THREE.Vector3();
function worldAt(x, y, z = 0) { const r = cv.getBoundingClientRect(); cam.updateMatrixWorld(); ray.set((x - r.left) / r.width * 2 - 1, 1 - (y - r.top) / r.height * 2, .5).unproject(cam).sub(cam.position); return ray.multiplyScalar((z - cam.position.z) / ray.z).add(cam.position) }
// the real reach: shoulder, elbow and fingertip are worked out so that the finger is at the place, or the arm points at it when it is too far
const S = new THREE.Vector3(), P = new THREE.Vector3(), U = new THREE.Vector3(), F = new THREE.Vector3(), E = new THREE.Vector3(), rest1 = new THREE.Vector3(), rest2 = new THREE.Vector3(), qp = new THREE.Quaternion(), qu = new THREE.Quaternion(), ql = new THREE.Quaternion(), TIP = .15, DEEP = .16;
function reach(arm, write) {
  const H = vrm.humanoid, up = H.getNormalizedBoneNode(arm + "UpperArm"), lo = H.getNormalizedBoneNode(arm + "LowerArm"), ha = H.getNormalizedBoneNode(arm + "Hand"); if (!up || !lo || !ha) return null;
  up.getWorldPosition(S); P.copy(worldAt(aim.to.x, aim.to.y, S.z + DEEP)); if (write) { P.x += Math.sin(t * 9) * .006; P.y += Math.cos(t * 13) * .006 }
  const a1 = lo.position.length(), a2 = ha.position.length() + TIP, v = U.copy(P).sub(S), far = v.length(), dist = Math.min(far, (a1 + a2) * .995); v.normalize();
  const c1 = (a1 * a1 + dist * dist - a2 * a2) / (2 * a1 * dist), along = Math.max(-1, Math.min(1, c1)) * a1, off = Math.sqrt(Math.max(0, a1 * a1 - along * along));
  E.set(arm === "left" ? .35 : -.35, -1, -.2); E.addScaledVector(v, -E.dot(v)).normalize(); E.multiplyScalar(off).addScaledVector(v, along);                          // the elbow hangs down
  F.copy(v).multiplyScalar(dist).sub(E).normalize(); E.normalize(); rest1.copy(lo.position).normalize(); rest2.copy(ha.position).normalize();
  up.parent.getWorldQuaternion(qp).invert(); qu.setFromUnitVectors(rest1, E.applyQuaternion(qp)); qp.invert().multiply(qu).invert(); ql.setFromUnitVectors(rest2, F.applyQuaternion(qp));
  return { up, lo, ha, near: far <= a1 + a2 };
}
A.quality = n => { A.level = Math.max(0, Math.min(2, n)); A.auto = false; if (A.w) size() };

// one classroom action. Unknown words are ignored, so the engine can grow without breaking the figure.
A.act = (name, m) => {
  if (!A.ready) return; const now = performance.now(); if (name === "LINE" && !Array.isArray(m)) m = []; if (name === "POINT" && !(m && Number.isFinite(m.x) && Number.isFinite(m.y))) return;      // an incomplete instruction is left out; the last good one stays
  if (name === "LINE") { const acts = m.filter(Boolean).map(a => a.act); base = acts.includes("POINT") ? "point" : acts.includes("SUMMARIZE") ? "sum" : "talk"; const pre = acts.includes("ADAPT") ? "adapt" : acts.includes("DRAW") ? "write" : acts.includes("DEMONSTRATE") ? "board" : null; if (pre) { pose = pre; until = now + 1100 } else { pose = base; until = 0 } return }
  if (name === "TALK") { talking = !!m; if (!m) { queue = []; if (!until && pose === base) pose = "idle" } else if (!until) pose = base; return }
  if (name === "WORD") { lastWord = now; queue = String(m || "").toLowerCase().replace(/[^a-z]/g, "").split("").filter(c => VOWEL[c]).slice(0, 4).map(c => VOWEL[c]); if (!queue.length) queue = ["ih"]; qAt = now; return }
  if (name === "LEVEL") { level = Math.max(0, Math.min(1, +m || 0)); return }
  if (name === "POINT" && m && cv.isConnected) { A.far = false; const r = cv.getBoundingClientRect(), arm = m.x >= r.left + r.width / 2 ? "left" : "right", s = onScreen(arm + "UpperArm"), dx = m.x - s.x, dy = -(m.y - s.y); aim = arm === "left" ? { arm, ang: Math.atan2(dy, dx) } : { arm, ang: Math.atan2(-dy, -dx) }; aim.dx = dx; aim.dy = dy; { const ox = m.x + scrollX, oy = m.y + scrollY; aim.to = { get x() { return ox - scrollX }, get y() { return oy - scrollY } } }          // kept as a place on the page, so scrolling does not move the arm off it
    if (stage) { const w = worldAt(m.x, m.y, DEEP), up = vrm.humanoid.getNormalizedBoneNode("leftUpperArm"); up.getWorldPosition(S); const low = Math.max(0, S.y - w.y); lean = Math.max(0, Math.min(1, (low - .3) / .3)); const len = n => vrm.humanoid.getNormalizedBoneNode(n).position.length(), r = (len("leftLowerArm") + len("leftHand") + TIP) * .93, side = Math.sqrt(Math.max(.012, r * r - DEEP * DEEP - Math.min(low - lean * .12, r * .9) ** 2)); const want = w.x + (pose === "write" ? .07 : 0) - side - (S.x - px), can = calm ? px : Math.max(homeX, Math.min(maxX, want));
      // too far to stand beside it: no stretched arm over the text. The teacher stays, opens a hand towards the board, and the frame on the board shows the place.
      if (want - can > .08 || low - lean * .12 > r * 1.02) { A.far = true; aim.to = null; if (!calm) goX = homeX; pose = base = "board"; until = 0; return }
      goX = can; aim.arm = "left" }                    // walk to the place and stand beside it
    if (pose !== "write") { pose = base = "point"; until = 0 } return }
  if (name === "PRAISE") { nodAt = t; smile = now + 2200; if (talking || until) return }        // a nod and a smile never interrupt what the teacher is doing
  if (name === "HOME") { goX = homeX; return }
  const p = ACTS[name]; if (!p) return; if (stage && !["write", "point", "board", "adapt", "praise"].includes(p)) goX = homeX; pose = p; base = p === "adapt" || p === "praise" ? "idle" : p; until = p === "adapt" ? now + 1200 : p === "praise" ? now + 1800 : 0;
};

function tick() {
  raf = 0; if (!cv || !cv.isConnected) return;                       // not on screen: stop drawing, cost nothing
  raf = requestAnimationFrame(tick); const L = LEVELS[A.level], quiet = calm || (!talking && pose === "idle" && !A.walking && performance.now() > smile); if (++frame % (quiet ? Math.max(2, L.skip) : L.skip)) return;          // nothing to show: half the pictures, half the power
  const c0 = performance.now(); try { draw(L, quiet); broken = 0 } catch (err) { A.stats.error = String(err && err.message || err); if (++broken >= 3) return fail("picture") }
  cpu += performance.now() - c0; if (++cpuN >= 60) { A.stats.msPerPicture = +(cpu / cpuN).toFixed(1); cpu = cpuN = 0 }
}
function draw(L, quiet) {
  const raw = clock.getDelta(), dt = Math.min(raw, .1), now = performance.now(), k = 1 - Math.exp(-dt * 7), alive = calm ? 0 : 1; t += dt; if (!Number.isFinite(px + goX + facing)) px = goX = facing = Number.isFinite(homeX) ? homeX : 0;
  if (until && now > until) { pose = base; until = 0 }
  const G = GESTURES[pose] || GESTURES.idle, side = aim.arm === "left" ? 1 : -1;
  // walking: the body turns to where it goes, the legs and arms swing, and it stops softly
  const gap = goX - px, walk = Math.abs(gap) > .012; if (walk) { const v = Math.sign(gap) * Math.min(Math.abs(gap) * 3.2, .75); px += v * dt; step += Math.abs(v) * dt * 8.5 }
  facing += ((walk ? Math.sign(gap) * Math.min(1, Math.abs(gap) * 5) * 48 : 0) - facing) * k; const sw = walk ? Math.min(1, Math.abs(gap) * 6) : 0; vrm.scene.position.x = px; A.walking = walk;
  const R1 = G.arm && aim.to ? (vrm.scene.updateMatrixWorld(true), reach(aim.arm, !!G.scribble)) : null; A.near = !!(R1 && R1.near && !walk);
  // the page moved while the teacher walked: one new try from here, then the open hand instead of a long arm over the text
  if (stage && pose === "point" && R1 && !R1.near && !walk) { if (!offAt) offAt = now; else if (now - offAt > 350) { offAt = 0; const to = { x: aim.to.x, y: aim.to.y }; if (!again) { again = true; A.act("POINT", to); again = !A.far } else { again = false; A.far = true; aim.to = null; pose = base = "board"; until = 0 } } } else if (A.near || pose !== "point") { offAt = 0; again = false }
  for (const b of BONES) {
    const n = vrm.humanoid.getNormalizedBoneNode(b); if (!n) continue; let [x, y, z] = G[b] || REST[b] || [0, 0, 0];
    if (R1 && (n === R1.up || n === R1.lo)) { n.quaternion.slerp(n === R1.up ? qu : ql, Math.min(1, k * 1.5)); continue }
    if (b === "leftUpperLeg" || b === "rightUpperLeg") { const g = b[0] === "l" ? 1 : -1; x += Math.sin(step) * g * 24 * sw }
    if (b === "leftLowerLeg" || b === "rightLowerLeg") { const g = b[0] === "l" ? 1 : -1; x -= Math.max(0, Math.sin(step - 1.1) * g) * -38 * sw }
    if (R1 && stage && (b === "spine" || b === "chest")) z -= lean * 13;                                        // bends to the lower lines
    if (b === "hips") y += facing; if (b === "head" && facing) y -= facing * .5;
    if (sw && !G.beat && (b === "leftUpperArm" || b === "rightUpperArm")) x += Math.sin(step) * (b[0] === "l" ? -1 : 1) * 14 * sw;
    if (G.arm && b === aim.arm + "UpperArm") { x = 0; y = 0; z = aim.ang / D }
    if (G.arm && b === aim.arm + "LowerArm") { x = 0; z = 0; y = -side * (4 + (G.scribble ? 14 + Math.sin(t * 9) * 10 : 0)) }
    if (b === "hips") y += (G.turn || 0) * side * 24 + Math.sin(t * .45) * 1.2 * alive;
    if (b === "spine") x += Math.sin(t * 1.5) * .9 * alive;                                         // breathing
    if (b === "chest") x += Math.sin(t * 1.5 + .6) * .7 * alive;
    if (b === "head") { if (G.look === "board") { y += side * 16; x += aim.dy < 0 ? 14 : -6 } if (G.beat && talking) x += Math.sin(t * 2.3) * 1.6 * G.beat * energy * alive; if (t - nodAt < 1.3) x += Math.sin((t - nodAt) * 9.5) * 7 * (1 - (t - nodAt) / 1.3) }
    if (G.beat && talking && b === "rightLowerArm") y += Math.sin(t * 2.9) * 9 * G.beat * energy * alive;
    if (G.beat && talking && b === "rightHand") x += Math.sin(t * 2.9 + 1) * 10 * G.beat * energy * alive;
    e.set(x * D, y * D, z * D, "XYZ"); n.quaternion.slerp(q.setFromEuler(e), k);
  }
  for (const s of ["left", "right"]) {
    const h = HANDS[pose], c = HAND[G.arm ? (s === aim.arm ? h : "rest") : (pose === "think" || pose === "talk" || pose === "ask") && s === "left" ? "rest" : h || "rest"], sg = s === "left" ? -1 : 1;
    FINGERS.forEach((f, i) => { const live = calm ? 0 : G.beat && talking && s === "right" ? Math.sin(t * 2.9 + i * .5) * .07 : Math.sin(t * .9 + i) * .015, w = Math.max(0, c[i] + live);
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
  if (quiet || raw > .5) return; fpsN++;         // a covered window draws about once a second: that says nothing about the device
   fpsT += raw; if (fpsT >= 2) { A.stats.fps = Math.round(fpsN / fpsT); A.stats.level = A.level; if (A.auto && A.stats.fps < 24 / (L.skip > 1 ? 1.2 : 1) && A.level < 2 && ++slow >= 2) { A.level++; slow = 0; size() } fpsN = fpsT = 0 }
}
// where a bone is on the page, in page pixels (used to aim the arm, and by the tests)
const v3 = new THREE.Vector3();
function onScreen(bone) { const n = vrm.humanoid.getNormalizedBoneNode(bone), r = cv.getBoundingClientRect(); vrm.scene.updateMatrixWorld(true); n.getWorldPosition(v3).project(cam); return { x: r.left + (v3.x + 1) / 2 * r.width, y: r.top + (1 - v3.y) / 2 * r.height } }
// how many degrees the arm is off the target it points at
A.aimError = () => { if (!aim.to) return null; const s = onScreen(aim.arm + "UpperArm"), h = onScreen(aim.arm + "Hand"), a = Math.atan2(h.y - s.y, h.x - s.x), b = Math.atan2(aim.to.y - s.y, aim.to.x - s.x); let d = (a - b) / D; d = ((d + 540) % 360) - 180; return +d.toFixed(1) };
A.fingers = () => { const o = {}; for (const s of ["left", "right"]) o[s] = FINGERS.map(f => { const n = vrm.humanoid.getNormalizedBoneNode(s + f + "Proximal"); return n ? Math.round(2 * Math.acos(Math.min(1, Math.abs(n.quaternion.w))) / D) : null }); return o };
A.tip = () => { if (!aim.to) return null; const h = onScreen(aim.arm + "Hand"), e1 = onScreen(aim.arm + "LowerArm"), n = vrm.humanoid.getNormalizedBoneNode(aim.arm + "Hand"), l1 = n.position.length(), x = h.x + (h.x - e1.x) * TIP / l1, y = h.y + (h.y - e1.y) * TIP / l1; return Math.round(Math.hypot(x - aim.to.x, y - aim.to.y)) };
A.state = () => ({ ready: A.ready, calm, x: +px.toFixed(2), walking: !!A.walking, near: !!A.near, far: !!A.far, pose, base, talking, view, aim: { arm: aim.arm, deg: Math.round(aim.ang / D) }, mouth: Object.fromEntries(MOUTHS.map(m => [m, +(mouth[m] || 0).toFixed(2)])), ...A.stats });
A.gestures = Object.keys(GESTURES); A.actions = Object.keys(ACTS);
export default A;
