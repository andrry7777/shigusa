// 共通テストデータを作る: 決まった時刻列で動かし、毎フレームの部品の行列を記録する
import { writeFileSync } from "node:fs";
import assert from "node:assert/strict";
import { engine, Model, type Part, type Shape, box, spring, ease, sequence, together, repeat, run, wait } from "../src/core.ts";
import { loftMesh } from "../src/loft.ts";
import { toObject3D } from "../src/three.ts";
import type { Object3D } from "three";
import { RobotModel } from "./models/robot.ts";
import { Snowman } from "./models/snowman.ts";
import { Humanoid } from "../src/humanoid.ts";
import type { Exercise } from "../src/exercise.ts";
import { Mannequin, mannequinParts } from "../src/mannequin.ts";
import exercises from "../../shared/exercises.json";
import { Rabbit, Robot } from "../src/character.ts";

engine.requestFrame = () => {};
// 部品ごとの、世界の中での位置・向き・大きさ(4x4行列)
const matrices = (object: Object3D) => {
  object.updateMatrixWorld(true);
  const out: number[][] = [];
  const visit = (o: Object3D) => { out.push([...o.matrixWorld.elements]); for (const c of o.children) if (c.type === "Group") visit(c); };
  visit(object.children[0]!); // 外側は置き場所を決めるための入れ物
  return out;
};
let t = 0;
const scenes: { model: string; frames: unknown[] }[] = [];
const record = (name: string, model: Model, script: Record<number, string>, count: number) => {
  const { object, connect } = toObject3D(model);
  connect();
  const frames: unknown[] = [];
  for (let i = 0; i < count; i++) {
    const call = script[i];
    if (call === "slow5") (model as Robot).greet({ times: 5, speed: 0.5 });
    else if (call && call in exercises) (model as Humanoid).play((exercises as unknown as Record<string, Exercise>)[call]!, { times: 2 });
    else if (call === "hop3") (model as Robot).jump({ times: 3, speed: 1.6 });
    else if (call) (model as any)[call]();
    engine.frame(t);
    // 人型は部品が多いので、15フレームに1回だけ記録する
    const parts = model instanceof Humanoid && i % 15 ? undefined : matrices(object).map((m) => m.map((v) => +v.toFixed(9)));
    frames.push({ t, call, parts });
    t += [1 / 60, 1 / 120, 1 / 30][i % 3]!;
  }
  for (const m of [...engine.active]) m.stop();
  engine.frame(t);
  scenes.push({ model: name, frames });
};
record("RobotModel", new RobotModel(), { 0: "idle", 20: "greet", 32: "rest", 40: "greet", 150: "rest", 170: "jump", 180: "greet" }, 260);
const all = { 0: "idle", 10: "greet", 40: "jump", 90: "nod", 150: "cheer", 190: "sad", 300: "cheer", 330: "greet" };
record("Robot", new Robot(), all, 420);
record("Robot lively", new Robot({ energy: "lively" }), all, 420);
record("Snowman", new Snowman(), { ...all, 345: "bow" }, 420);
const more = { 0: "idle", 10: "slow5", 330: "hop3", 380: "slow5" };
record("Robot", new Robot(), more, 420);
record("Rabbit calm", new Rabbit({ energy: "calm" }), more, 420);
record("Rabbit calm", new Rabbit({ energy: "calm" }), all, 420);
const seeds = Array.from({ length: 24 }, (_, i) => `user-${i}`);
const train = { 0: "idle", 10: "greet", 90: "squat", 420: "pushup", 640: "pullup", 700: "situp", 930: "lunge", 1160: "jump", 1180: "cheer" };
for (const build of mannequinParts.build.slice(0, 4)) record(`Mannequin ${build}`, new Mannequin({ build }), train, 1300);
for (const seed of seeds.slice(0, 1)) record(`Mannequin ${seed}`, new Mannequin({ seed }), { ...train, 330: "pullup" }, 1300);
// 種目の途中での切り替えと、標準の動きの割り込み
record("Mannequin man", new Mannequin({ build: "man" }), { 0: "idle", 10: "pushup", 16: "squat", 90: "nod", 200: "situp", 260: "greet", 300: "lunge", 380: "cheer", 400: "pushup" }, 700);
// 部品の形。面は点が多いので、場所ごとに重みを変えて足した数で比べる
const sum = (list: readonly number[]) => list.reduce((s, v, i) => s + v * (1 + (i % 97)), 0);
const numbers = (s: Shape): number[] => {
  const tone = [parseInt(s.color.slice(1), 16), s.finish.metal, s.finish.rough];
  switch (s.kind) {
    case "loft": { const m = loftMesh(s.sections, s.square, s.bumps, s.muscles); return [...tone, m.points.length, sum(m.points), sum(m.normals), sum(m.faces)]; }
    case "capsule": return [...tone, s.radius, s.height];
    case "ring": return [...tone, s.radius, s.tube];
    case "oval": return [...tone, ...s.radii];
    default: throw new Error(s.kind);
  }
};
const shapes = (p: Part): number[][] => [...(p.shape ? [numbers(p.shape)] : []), ...p.children.flatMap(shapes)];
const bodies = Object.fromEntries(mannequinParts.build.flatMap((build) => mannequinParts.outfit.map((outfit) => [`${build} ${outfit}`, shapes(new Mannequin({ build, outfit }).root)])));
const looks = seeds.map((seed) => new Mannequin({ seed }).look), orange = seeds.map((seed) => new Mannequin({ seed, palette: "blackOrange" }).look);
writeFileSync(process.argv[2]!, JSON.stringify({ scenes, bodies, looks: Object.fromEntries(seeds.map((s, i) => [s, looks[i]])), orange: Object.fromEntries(seeds.map((s, i) => [s, orange[i]])) }));

// 標準の動きは、終わると必ず元の姿勢へ戻る
for (const c of [new Robot(), new Rabbit(), new Robot({ energy: "lively" }), new Rabbit({ energy: "calm" }), new Snowman()]) {
  const { object, connect } = toObject3D(c); connect();
  const rest = matrices(object);
  for (const verb of ["greet", "nod", "jump", "cheer", "sad"] as const) {
    c[verb]();
    for (let i = 0; i < 400; i++) engine.frame((t += 1 / 60));
    assert.deepEqual(matrices(object).flat().map((v) => +v.toFixed(9)), rest.flat().map((v) => +v.toFixed(9)), verb);
  }
}

// 仕様の要点
class M extends Model { p = this.part(box([1, 1, 1])); }
const go = (n: number, dt = 1 / 60) => { for (let i = 0; i < n; i++) engine.frame((t += dt)); };
const m = new M(); const { x, y } = m.p.position;
x.to(1); go(400); assert.equal(x.value, 1);                              // 親に渡さなければ自動で始まる
let a = sequence(x.to(2, ease(0.2)), x.to(3, ease(0.2))); go(6);
const v = x.velocity; const b = x.to(0, spring({ bounce: 0.3 }));
assert.ok(v > 1); go(1); assert.ok(x.velocity > 0.5 * v); go(300);       // 新しい動きが勝ち、勢いを引き継ぐ
assert.equal(x.value, 0); assert.equal(await a.finished, false); assert.equal(await b.finished, true);
a = together(x.to(5, ease(0.1)), y.to(5, ease(0.5))); go(2); x.to(0); go(200); // 譲るのは重なった値だけ
assert.equal(x.value, 0); assert.equal(y.value, 5);
const log: string[] = []; sequence(wait(0.5), run(() => log.push("ok"))); go(10); assert.equal(log.length, 0); go(40); assert.equal(log.length, 1);
 // 重ならない動きの残りの手順が、後から始めた動きを奪い返さない
a = sequence(y.to(1, ease(0.3)), x.to(7, ease(0.3))); go(3); x.to(-1); go(200); assert.equal(x.value, -1); assert.equal(y.value, 1);
// ばねは duration で次へ進み、揺れの残りは裏で最後まで続く
const when: number[] = []; const t0 = t; sequence(x.to(3, spring({ duration: 0.4, bounce: 0.6 })), run(() => when.push(t - t0))); go(300);
assert.ok(Math.abs(when[0]! - 0.4) < 0.05); assert.equal(x.value, 3);
x.set(0); x.by(360); go(6); x.by(360); go(300); assert.equal(x.value, 720); // 重ねた by は先の目標に足す
const r = repeat(() => m.p.rotation.by({ y: 90 }, ease(1))); go(61, 1 / 30); r.stop(); assert.ok(m.p.rotation.y.value > 170);
const held = m.p.rotation.y.value; go(30); assert.equal(m.p.rotation.y.value, held);
engine.reducedMotion = true; x.to(9); const z = repeat(() => y.by(1)); go(1); assert.equal(x.value, 9); assert.equal(y.value, 1); assert.equal(await z.finished, true);
engine.reducedMotion = false;
console.log("ok, active", engine.active.size);
