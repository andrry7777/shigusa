// 例の種目をすべての体型で動かし、固定した場所のずれと、元の姿勢への戻りを確かめる。着せ替えの全組み合わせで標準の動きが戻ることも調べる
import assert from "node:assert/strict";
import { engine } from "../src/core.ts";
import type { Exercise } from "../src/exercise.ts";
import type { Humanoid } from "../src/humanoid.ts";
import { Mannequin, mannequinParts } from "../src/mannequin.ts";
import { Person, personParts } from "../src/person.ts";
import data from "../../shared/exercises.json";
const all = data as unknown as Record<string, Exercise>;
const snap = (p: Humanoid) => [p.body, p.chest, p.head, ...p.arms, ...p.limbs.flatMap((l) => [l.lower, l.end])].flatMap((x) => [...x.joint.p, ...x.joint.q]);
let t = 0; const step = (p: Humanoid) => { engine.frame((t += 1 / 60)); p.solve(); };
const between = (a: readonly number[], b: readonly number[], c: readonly number[]) => { const u = a.map((x, i) => x - b[i]!), v = c.map((x, i) => x - b[i]!); return 180 - Math.acos(Math.max(-1, Math.min(1, u.reduce((s, x, i) => s + x * v[i]!, 0) / Math.hypot(...u) / Math.hypot(...v)))) * 180 / Math.PI; };
const people: [string, () => Humanoid][] = process.argv[2] === "person" ? personParts.build.map((build) => [build, () => new Person({ build })]) : mannequinParts.build.map((build) => [build, () => new Mannequin({ build })]);
for (const [build, make] of people) for (const [name, ex] of Object.entries(all)) {
  const p = make(); step(p); const first = snap(p); let reps = 0;
  p.play(ex, { times: 2, onRep: (n) => { reps = n; } });
  const ends = [...p.feet, ...p.hands], from: (number[] | null)[] = ends.map(() => null), drift = ends.map(() => 0); let knee = 0, elbow = 0, jump = 0, before = snap(p), low = 9, back: number[] = [];
  const lead = ex.fix === "hands and feet" ? 1.4 : 0.8, total = lead + 2 * ex.steps.reduce((s, x) => s + x.seconds, 0);
  for (let i = 0; i < 1100; i++) {
    step(p); const now = snap(p); jump = Math.max(jump, ...now.map((v, k) => Math.abs(v - before[k]!))); before = now;
    const time = (i + 1) / 60; if (time < lead + 0.1 || time > total - 0.05) continue;
    ends.forEach((l, k) => { const q = [...l.end.joint.p]; from[k] ??= q; drift[k] = Math.max(drift[k]!, Math.hypot(...q.map((v, j) => v - from[k]![j]!))); });
    const [f] = p.feet, [h] = p.hands; knee = Math.max(knee, between(f!.upper.joint.p, f!.lower.joint.p, f!.end.joint.p)); elbow = Math.max(elbow, between(h!.upper.joint.p, h!.lower.joint.p, h!.end.joint.p));
    if (name === "lunge") { back.push(p.feet[1]!.end.joint.p[2]); low = Math.min(low, p.feet[1]!.lower.joint.p[1]); }
  }
  const end = Math.max(...snap(p).map((v, k) => Math.abs(v - first[k]!)));
  // 固定する場所: 0 左足、1 右足、2 左手、3 右手
  const fixed = { feet: [0, 1], "left foot": [0], "right foot": [1], hands: [2, 3], "hands and feet": [0, 1, 2, 3], hips: [] }[ex.fix ?? "feet"];
  for (const k of fixed) assert.ok(drift[k]! < 0.001, `${build} ${name}: 固定した場所が ${drift[k]} ずれた`);
  assert.equal(reps, 2); assert.ok(end < 1e-6, `${build} ${name}: 元の姿勢に戻らない ${end}`);
  if (process.argv.includes("--verbose")) console.log(build, name, "reps", reps, "knee", knee.toFixed(1), "elbow", elbow.toFixed(1), "drift LF RF LH RH", drift.map((d) => d.toFixed(4)).join(" "), "step", jump.toFixed(3), "end", end.toExponential(1), name === "lunge" ? `backknee ${low.toFixed(2)}` : "");
}
let bad = 0, n = 0;
const check = (p: Humanoid) => {
  step(p); const first = snap(p);
  for (const m of ["greet", "nod", "bow", "refuse", "jump", "cheer", "sad"] as const) { p[m](); for (let i = 0; i < 420; i++) step(p); n++; if (Math.max(...snap(p).map((v, k) => Math.abs(v - first[k]!))) > 1e-6) bad++; }
};
if (process.argv[2] === "person") for (const build of personParts.build) for (const hair of personParts.hair) for (const outfit of personParts.outfit) for (const extra of personParts.extra) check(new Person({ build, hair, outfit, extra }));
else for (const build of mannequinParts.build) for (const outfit of mannequinParts.outfit) for (const energy of ["calm", "normal", "lively"] as const) check(new Mannequin({ build, outfit, energy }));
assert.equal(bad, 0);
console.log("ok, combinations x motions", n, "not back at rest", bad, "active", engine.active.size);
