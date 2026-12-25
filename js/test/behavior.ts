// 利用者が画面を作るときに頼る約束を確かめる: 切り替え、一時停止、失敗した処理、時間の飛び、間違ったデータ
import assert from "node:assert/strict";
import { Vector3, type Mesh, type Object3D } from "three";
import { box, ease, engine, Model, repeat, run, sequence, sphere, together, wait } from "../src/core.ts";
import { Character } from "../src/character.ts";
import { parseExercise, type Exercise } from "../src/exercise.ts";
import type { Humanoid } from "../src/humanoid.ts";
import { Mannequin } from "../src/mannequin.ts";
import { toObject3D } from "../src/three.ts";
import data from "../../shared/exercises.json";

const all = data as unknown as Record<string, Exercise>, { squat, pushup } = all as { squat: Exercise; pushup: Exercise };
engine.requestFrame = () => {};
let t = 0;
const go = (seconds: number, dt = 1 / 60) => { for (let i = 0; i < Math.round(seconds / dt); i++) engine.frame((t += dt)); };
const snap = (p: Humanoid) => { p.solve(); return [p.body, p.chest, p.head, ...p.limbs.flatMap((l) => [l.upper, l.lower, l.end])].flatMap((x) => [...x.joint.p, ...x.joint.q]); };
const near = (a: number[], b: number[], limit: number, name: string) => { const d = Math.max(...a.map((v, i) => Math.abs(v - b[i]!))); assert.ok(d < limit, `${name}: ${d}`); };
const fresh = () => { engine.stopAll(); go(0.1); return new Mannequin(); };
const failures: unknown[] = []; engine.onError = (e) => { failures.push(e); };
const until = async (m: { finished: Promise<boolean> }) => { let done: boolean | undefined; void m.finished.then((ok) => { done = ok; }); await Promise.resolve(); await Promise.resolve(); return done; };

// 種目を切り替えると、前の種目の回数は届かない
{
  const p = fresh(), log: string[] = [];
  const first = p.play(squat, { times: 10, onRep: (n) => log.push(`old${n}`) }); go(4);
  assert.deepEqual(log, ["old1"]);
  p.play(squat, { times: 2, onRep: (n) => log.push(`new${n}`) }); go(12);
  assert.deepEqual(log, ["old1", "new1", "new2"]); assert.equal(await until(first), false);
  for (let i = 0; i < 50; i++) { p.play(squat, { times: 3, onRep: () => log.push("again") }); go(0.05); }
  go(15); assert.equal(log.filter((x) => x === "again").length, 3);
}
// 腕立ての途中のどこから切り替えても、スクワットの姿勢は崩れない
{
  const plain = fresh(); plain.play(squat); go(2.4); const want = snap(plain);
  for (const at of [0.1, 0.3, 0.8, 1.6, 2.5]) { const p = fresh(); p.play(pushup, { times: 3 }); go(at); p.play(squat); go(2.4); near(snap(p), want, 1e-6, `腕立ての ${at} 秒後`); }
}
// rest() は種目を止めて立ち姿に戻す。くり返しの中の種目も、そのあと勝手に始まらない
{
  const p = fresh(), still = snap(p); let reps = 0;
  p.play(squat, { times: 5, onRep: () => reps++ }); go(2); p.rest(); go(8); assert.equal(reps, 0); near(snap(p), still, 1e-9, "rest");
  const loop = repeat(() => p.play(squat, { onRep: () => reps++ })); go(8); assert.ok(reps >= 1); const before = reps;
  p.rest(); go(8); assert.equal(reps, before); assert.equal(await until(loop), false); near(snap(p), still, 1e-9, "repeat と rest");
}
// 種目の途中でうなずいても、首は種目の角度に戻り、最後まで進めば完了になる
{
  const a = fresh(); a.play(squat, { times: 3 }); go(1); a.nod({ times: 1 }); go(4); const got = snap(a);
  const b = fresh(); b.play(squat, { times: 3 }); go(5); near(got, snap(b), 1e-6, "うなずいたあと");
  const d = fresh(), whole = d.play(squat, { times: 2 }); go(1); d.nod(); go(10); assert.equal(await until(whole), true);
}
// 一時停止と再開。止めている間は進まず、ほかのモデルは動く
{
  const p = fresh(), other = new Mannequin(), log: number[] = [], m = p.play(squat, { times: 2, onRep: (n) => log.push(n) });
  go(1.5); m.pause(); assert.equal(m.paused, true); const held = snap(p); other.greet(); go(0.5); assert.notEqual(other.arms[0]!.rotation.z.value, 0); go(10);
  near(snap(p), held, 1e-9, "一時停止"); assert.deepEqual(log, []); m.resume(); go(10); assert.deepEqual(log, [1, 2]); assert.equal(await until(m), true);
}
// 終わりなくくり返す種目と、段階の知らせ
{
  const p = fresh(), log: string[] = []; let reps = 0;
  const m = p.play(squat, { times: Infinity, onRep: (n) => { reps = n; }, onStep: (step, rep) => log.push(`${rep}-${step}`) });
  go(30); assert.ok(reps >= 9); assert.deepEqual(log.slice(0, 4), ["1-0", "1-1", "1-2", "2-0"]); m.stop(); go(5); const n = reps; go(5); assert.equal(reps, n);
}
// 渡した処理が失敗しても、種目もほかのモデルも止まらない
{
  const p = fresh(), other = new Mannequin(); let reps = 0; failures.length = 0;
  p.play(squat, { times: 3, onRep: () => { reps++; throw new Error("アプリの失敗"); } }); go(5); other.greet(); go(0.5); assert.notEqual(other.arms[0]!.rotation.z.value, 0);
  go(8); assert.equal(reps, 3); assert.equal(failures.length, 3);
  let drawn = 0; other.onFrame(() => { throw new Error("描画の失敗"); }); p.onFrame(() => { drawn++; }); together(p.nod(), other.nod()); go(0.5); assert.ok(drawn > 10);
  failures.length = 0;
}
// 「動きを減らす」設定でも、種目は見せる。飾りの動きは一瞬で終わる
{
  const p = fresh(); engine.reducedMotion = true; let reps = 0; p.play(squat, { times: 2, onRep: () => reps++ }); go(2); assert.equal(reps, 0); assert.ok(p.feet[0]!.lower.rotation.x.value > 50);
  go(8); assert.equal(reps, 2); const g = p.greet(); go(1 / 60); assert.equal(await until(g), true); assert.equal(p.arms[0]!.rotation.z.value, 0);
  const loop = repeat(() => p.play(squat, { onRep: () => reps++ })); go(5); assert.equal(reps, 3); loop.stop(); engine.reducedMotion = false;
}
// 画面が止まって戻っても、回数がまとめて進まない
{
  const p = fresh(); let reps = 0; p.play(squat, { times: 10, onRep: () => reps++ }); go(1); t += 60; go(1 / 60); assert.equal(reps, 0); p.greet(); t += 2; go(1 / 60); go(0.2); assert.notEqual(p.arms[0]!.rotation.z.value, 0);
}
// 画面から消えたら止まる。すぐに出し直したときと、もう1か所に出ているときは続く
{
  const p = fresh(), still = snap(p), a = p.show(); let reps = 0; p.play(squat, { times: 9, onRep: () => reps++ }); go(2);
  a(); const b = p.show(); await Promise.resolve(); go(2); assert.equal(reps, 1);
  const c = p.show(); b(); await Promise.resolve(); go(3); assert.equal(reps, 2); c(); await Promise.resolve(); go(5); assert.equal(reps, 2);
  for (const n of [(p as any).breath, (p as any).neck.rotation.y]) n.set(0); go(0.1); near(snap(p), still, 1e-9, "消えたあと"); // 息と首は、止まった所のまま assert.equal(engine.active.size, 0);
}
// 自分で作ったモデル: くり返しは割り込みのあと続きに戻り、順番は早まらず、隠した部品は rest() で現れない
class Plant extends Character {
  readonly body = this.part(box([1, 1, 1]), { at: [0, 0.5, 0] });
  override readonly head = this.body.part(sphere(0.4), { at: [0, 0.9, 0] });
  readonly lid = this.head.part(sphere(0.1));
  override idle() { return repeat(() => sequence(this.head.rotation.to({ z: 8 }, ease(0.5)), this.head.rotation.to({ z: -8 }, ease(0.5)))); }
}
{
  engine.stopAll(); const p = new Plant(); p.lid.scale.set({ all: 0 }); p.idle(); go(1); p.greet(); go(4); let least = 9, most = -9; for (let i = 0; i < 90; i++) { go(1 / 60); least = Math.min(least, p.head.rotation.z.value); most = Math.max(most, p.head.rotation.z.value); }
  assert.ok(most > 7 && least < -7, "くり返しに戻る"); p.rest(); go(2); assert.equal(p.lid.scale.x.value, 0);
  engine.stopAll(); const at: number[] = [], t0 = t; sequence(p.body.position.to({ y: 1 }, ease(1)), p.body.position.to({ y: 0 }, ease(1)), run(() => at.push(t - t0))); go(0.3); p.body.position.to({ y: 0.2 }); go(3); assert.ok(Math.abs(at[0]! - 2) < 0.05, `run は ${at[0]} 秒後`);
  const count: number[] = []; repeat((i) => sequence(run(() => count.push(i)), wait(0.1)), 3); go(2); assert.deepEqual(count, [0, 1, 2]);
  const nested = p.nod(), outer = sequence(nested, wait(5)); go(3); assert.equal(await until(nested), true); assert.equal(await until(outer), undefined); outer.stop();
  const once = p.nod(); assert.throws(() => sequence(once, once), /1回しか使えません/); engine.stopAll();
}
// 上半身の関節を名前で動かす
{
  const p = fresh(); p.pose({ elbows: 90, right: { shouldersOpen: 90 } }); go(1); assert.ok(Math.abs(p.hands[0]!.lower.rotation.x.value + 90) < 1e-6); p.solve();
  const [x, y] = p.hands[1]!.lower.joint.p, [sx, sy] = p.arms[1]!.joint.p; assert.ok(x < sx - 0.3 && Math.abs(y - sy) < 0.1, "右腕が真横"); assert.throws(() => p.pose({ knees: 90 }), /play\(\)/); assert.throws(() => p.pose({ knee: 1 } as object), /という関節はありません/);
}
// 自分の画面に置いた物体の位置は、動いても消えない
{
  const p = fresh(), { object, connect, dispose } = toObject3D(p); object.position.set(3, 0, 0); object.scale.setScalar(0.5); const off = connect(); p.jump(); go(1); assert.equal(object.position.x, 3); assert.equal(object.scale.y, 0.5); off(); dispose();
}
// 見本の種目で、体が床に沈まない
{
  const v = new Vector3();
  for (const [name, ex] of Object.entries(all)) {
    const p = fresh(), { object, connect } = toObject3D(p); connect(); p.play(ex); go(ex.fix === "hands and feet" ? 1.4 : 0.8);
    for (let n = 0; n < 10; n++) {
      let low = 9; object.updateMatrixWorld(true);
      object.traverse((o: Object3D) => { const g = (o as Mesh).geometry?.attributes.position; if (g) for (let i = 0; i < g.count; i += 5) low = Math.min(low, v.fromBufferAttribute(g as never, i).applyMatrix4(o.matrixWorld).y); });
      assert.ok(low > -0.025, `${name}: 床より ${low} 下`); go(0.25);
    }
  }
}
// 間違ったデータは、場所と直し方の分かるエラーになる
const step = { seconds: 1, pose: { knees: 90 } };
for (const [bad, message] of [
  [null, /種目は/], [{}, /steps に/], [{ steps: [] }, /1つ以上/], [{ steps: [{ pose: {} }] }, /steps\[0\]\.seconds は数で/], [{ steps: [step, { seconds: -1 }] }, /steps\[1\]\.seconds は 0 以上/],
  [{ steps: [{ seconds: "1" }] }, /受け取った値: "1"/], [{ steps: [{ seconds: 1, pose: { knees: "90deg" } }] }, /steps\[0\]\.pose\.knees は数で/], [{ steps: [{ seconds: 1, pose: { knee: 90 } }] }, /「knee」という関節はありません/],
  [{ steps: [{ seconds: 1, pose: "end" }] }, /steps\[0\]\.pose は/], [{ fix: "foot", steps: [step] }, /使える値: feet, left foot/], [{ start: { left: { lean: 3 } }, steps: [step] }, /start\.left の「lean」/], [{ start: { lean: -90 }, steps: [step] }, /start\.lean は、fix が hands か hips/],
  [{ steps: [{ seconds: 1, poses: {} }] }, /「poses」は「pose」/], [{ step: [step], steps: [step] }, /「step」は「steps」/], [{ height: NaN, steps: [step] }, /height は数で/],
] as [unknown, RegExp][]) { assert.throws(() => parseExercise(bad), message, JSON.stringify(bad)); assert.throws(() => new Mannequin().play(bad as Exercise), message); }
assert.equal(parseExercise({ name: "スクワット", steps: [{ ...step, label: "下げる" }] }).steps.length, 1); // アプリの項目は足してよい
{
  const p = fresh();
  for (const times of [0, -1, 1.5, NaN]) assert.throws(() => p.play(squat, { times }), /times は/); assert.throws(() => p.greet({ times: Infinity }), /times は/);
  for (const speed of [0, -1, NaN, Infinity]) assert.throws(() => p.play(squat, { speed }), /speed は/);
  assert.throws(() => p.body.rotation.to({ x: NaN }), /数で/); assert.throws(() => wait(NaN), /wait の秒数/); assert.throws(() => ease("1" as never), /ease の秒数/);
  for (const [o, m] of [[{ build: "tall" }, /build に "tall".*man, woman/], [{ outfit: "short" }, /outfit/], [{ finish: "shiny" }, /finish/], [{ palette: "neon" }, /palette/], [{ color: "tomatoo" }, /color の "tomatoo"/], [{ color: "#111", joint: "orange" }, /joint の "orange"/], [{ energy: "high" }, /energy/]] as [object, RegExp][]) assert.throws(() => new Mannequin(o), m);
  assert.equal(new Mannequin({ color: "#fff" }).look.joint, "same");
}
class Empty extends Model {} assert.equal(new Empty().whenShown(), null);
engine.stopAll(); assert.deepEqual(failures, []);
console.log("ok, behavior");
