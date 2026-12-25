// shigusa: コア(フレームワークに依存しない部分)。

/** 位置 x、速度 v、次へ進んでよければ余った秒数(まだなら -1)、完全に止まったか。 */
export interface Sample { x: number; v: number; left: number; still: boolean }

/** 時間 t 秒の時点での位置と速度を答える「動き方」。 */
export interface Timing {
  at(t: number, from: number, to: number, v0: number): Sample;
}

/** ばね。duration 秒たつと次の動きへ進み、残りの小さな揺れは裏で続く。bounce は跳ね具合(0〜0.95)。 */
export function spring({ duration = 0.5, bounce = 0 } = {}): Timing {
  const w = (2 * Math.PI) / duration;
  const z = 1 - Math.min(Math.max(bounce, 0), 0.95);
  return {
    at(t, from, to, v0) {
      if (t === Infinity) return { x: to, v: 0, left: t, still: true };
      const d = from - to;
      const e = Math.exp(-z * w * t);
      let x: number, v: number;
      if (z === 1) {
        const b = v0 + w * d;
        x = (d + b * t) * e;
        v = b * e - w * x;
      } else {
        const wd = w * Math.sqrt(1 - z * z);
        const b = (v0 + z * w * d) / wd;
        const c = Math.cos(wd * t), s = Math.sin(wd * t);
        x = e * (d * c + b * s);
        v = e * wd * (b * c - d * s) - z * w * x;
      }
      const rest = 0.0005 * Math.max(Math.abs(d), Math.abs(v0) / w);
      const left = t >= duration ? t - duration : -1;
      return left >= 0 && Math.abs(x) <= rest && Math.abs(v) <= rest * w
        ? { x: to, v: 0, left, still: true }
        : { x: to + x, v, left, still: false };
    },
  };
}

export type Easing = (p: number) => number;
export const linear: Easing = (p) => p;
export const easeIn: Easing = (p) => p ** 3;
export const easeOut: Easing = (p) => 1 - (1 - p) ** 3;
export const easeInOut: Easing = (p) => (p < 0.5 ? 4 * p ** 3 : 1 - (2 - 2 * p) ** 3 / 2);

/** 決まった秒数で終わる動き方。 */
export function ease(duration: number, curve: Easing = easeOut): Timing {
  return {
    at(t, from, to) {
      if (t >= duration) return { x: to, v: 0, left: t - duration, still: true };
      const p = t / duration, h = 1e-4;
      const slope = (curve(p + h) - curve(p - h)) / (2 * h);
      return { x: from + (to - from) * curve(p), v: ((to - from) * slope) / duration, left: -1, still: false };
    },
  };
}

/** 動きそのものを表すオブジェクト。親に渡されなければ、次のフレームで自動的に始まる。 */
export abstract class Motion {
  /** @internal */ order = 0;
  /** @internal */ complete = true;
  private result?: boolean;
  private waiting: ((ok: boolean) => void)[] = [];

  constructor(children: Motion[] = []) {
    for (const c of children) engine.pending.delete(c);
    engine.pending.add(this);
    engine.wake();
  }

  /** 最後まで動けば true、途中で止まるか別の動きに譲れば false。 */
  get finished(): Promise<boolean> {
    return new Promise((r) => (this.result === undefined ? this.waiting.push(r) : r(this.result)));
  }
  stop(): void {
    this.release();
    this.settle(false);
  }
  /** @internal */ settle(ok: boolean): void {
    if (this.result !== undefined) return;
    this.result = ok;
    engine.pending.delete(this);
    engine.active.delete(this);
    for (const r of this.waiting) r(ok);
  }
  /** @internal */ abstract begin(order: number): void;
  /** @internal 続くなら -1、終わったら余った秒数。 */ abstract advance(dt: number): number;
  /** @internal */ abstract release(): void;
}

class To extends Motion {
  private t = 0; private from = 0; private v0 = 0; private lost = false;
  constructor(private n: AnimatedNumber, private to: number, private timing: Timing, private relative = false) { super(); }
  begin(order: number) {
    this.order = order;
    if (this.n.order > order) { this.lost = true; return; }
    this.n.order = order;
    this.n.driver = this;
    this.from = this.n.value;
    this.v0 = this.n.velocity;
    if (this.relative) this.to += this.n.goal;
    this.n.goal = this.to;
  }
  advance(dt: number): number {
    // 同じ動きの中の別の手順に譲ったときは、中断とは数えない
    if (this.lost || this.n.driver !== this) { this.complete = this.n.order === this.order; return dt; }
    const s = this.timing.at((this.t += dt), this.from, this.to, this.v0);
    this.n.write(s.x, s.v);
    if (s.still) this.n.driver = null;
    else if (s.left >= 0) engine.tails.add(this);
    return s.left;
  }
  /** 次へ進んだあとの小さな揺れを続ける。止まるか、譲ったら true。 */
  tail(dt: number): boolean { return this.n.driver !== this || (this.advance(dt), this.n.driver !== this); }
  release() {
    if (this.n.driver !== this) return;
    this.n.driver = null;
    this.n.velocity = 0;
    this.n.goal = this.n.value;
  }
}

class Sequence extends Motion {
  private i = 0;
  constructor(private steps: Motion[]) { super(steps); }
  begin(order: number) { this.order = order; this.steps[0]?.begin(order); }
  advance(dt: number): number {
    while (this.i < this.steps.length) {
      const step = this.steps[this.i]!;
      const left = step.advance(dt);
      if (left < 0) return -1;
      this.complete &&= step.complete;
      dt = left;
      this.steps[++this.i]?.begin(this.order);
    }
    return dt;
  }
  release() { this.steps[this.i]?.release(); }
}

class Together extends Motion {
  private done = new Set<Motion>();
  constructor(private parts: Motion[]) { super(parts); }
  begin(order: number) { for (const m of this.parts) m.begin(order); }
  advance(dt: number): number {
    let left = this.parts.length ? Infinity : dt;
    for (const m of this.parts) {
      if (this.done.has(m)) continue;
      const l = m.advance(dt);
      if (l >= 0) { this.done.add(m); this.complete &&= m.complete; }
      left = Math.min(left, l);
    }
    return left;
  }
  release() { for (const m of this.parts) if (!this.done.has(m)) m.release(); }
}

class Wait extends Motion {
  private t = 0;
  constructor(private seconds: number) { super(); }
  begin() {}
  advance(dt: number): number { this.t += dt; return this.t >= this.seconds ? this.t - this.seconds : -1; }
  release() {}
}

class Run extends Motion {
  constructor(private fn: () => void) { super(); }
  begin() {}
  advance(dt: number): number { this.fn(); return dt; }
  release() {}
}

class Repeat extends Motion {
  private now: Motion | null = null;
  constructor(private make: () => Motion) { super(); }
  begin(order: number) { this.order = order; }
  advance(dt: number): number {
    if (dt === Infinity) return dt; // 動きを減らす設定では繰り返さない
    for (;;) {
      if (!this.now) {
        this.now = this.make();
        engine.pending.delete(this.now);
        this.now.begin(this.order);
      }
      const left = this.now.advance(dt);
      if (left < 0) return -1;
      const stuck = left === dt && dt > 0; // 時間を使わない動きの無限ループを防ぐ
      this.complete &&= this.now.complete;
      this.now = null;
      if (stuck) return left;
      if (left === 0) return -1;
      dt = left;
    }
  }
  release() { this.now?.release(); }
}

/** 順番に動かす。 */ export const sequence = (...steps: Motion[]): Motion => new Sequence(steps);
/** 同時に動かす。 */ export const together = (...parts: Motion[]): Motion => new Together(parts);
/** 何もせず待つ。 */ export const wait = (seconds: number): Motion => new Wait(seconds);
/** stop() するまで繰り返す。1回ごとに動きを作り直すので、関数で渡す。 */ export const repeat = (make: () => Motion): Motion => new Repeat(make);
/** 動きの途中で処理を1つ挟む。 */ export const run = (fn: () => void): Motion => new Run(fn);

/** 毎フレーム変わる数値。 */
export class AnimatedNumber {
  velocity = 0;
  /** @internal 向かっている先。 */ goal: number;
  /** @internal */ order = 0;
  /** @internal */ driver: Motion | null = null;
  constructor(private owner: Part, private current: number) { this.goal = current; }
  get value() { return this.current; }
  to(target: number, timing: Timing = spring()): Motion { return new To(this, target, timing); }
  /** 向かっている先から、さらに amount だけ動かす(止まっていれば今の値から)。 */
  by(amount: number, timing: Timing = spring()): Motion { return new To(this, amount, timing, true); }
  /** 動かさずに今すぐ変える(ドラッグなど)。velocity を渡すと次の動きに勢いが乗る。 */
  set(value: number, velocity = 0): void {
    this.driver = null;
    this.order = ++engine.order;
    this.goal = value;
    this.write(value, velocity);
    engine.wake();
  }
  /** @internal */ write(value: number, velocity: number) {
    this.current = value;
    this.velocity = velocity;
    engine.dirty.add(this.owner.model);
  }
}

/** たまにしか変わらない状態(いいね済みか、など)。 */
export class ModelState<T> {
  private listeners = new Set<() => void>();
  constructor(private current: T) {}
  get value() { return this.current; }
  set(next: T): void {
    if (Object.is(next, this.current)) return;
    this.current = next;
    for (const l of [...this.listeners]) l();
  }
  readonly subscribe = (l: () => void) => { this.listeners.add(l); return () => { this.listeners.delete(l); }; };
}

export type Axes = { x?: number; y?: number; z?: number; all?: number };

/** x, y, z の3つの数値をまとめたもの。軸ごとにも動かせる。 */
export class AnimatedVector {
  readonly x: AnimatedNumber; readonly y: AnimatedNumber; readonly z: AnimatedNumber;
  constructor(owner: Part, initial: number) {
    this.x = new AnimatedNumber(owner, initial);
    this.y = new AnimatedNumber(owner, initial);
    this.z = new AnimatedNumber(owner, initial);
  }
  to(axes: Axes, timing: Timing = spring()): Motion { return this.each(axes, (n, v) => n.to(v, timing)); }
  /** 向かっている先から、さらに動かす。 */
  by(axes: Axes, timing: Timing = spring()): Motion { return this.each(axes, (n, v) => n.by(v, timing)); }
  private each({ all, x = all, y = all, z = all }: Axes, move: (n: AnimatedNumber, v: number) => Motion): Motion {
    const moves: Motion[] = [];
    if (x !== undefined) moves.push(move(this.x, x));
    if (y !== undefined) moves.push(move(this.y, y));
    if (z !== undefined) moves.push(move(this.z, z));
    return together(...moves);
  }
}

export type Vec3 = readonly [number, number, number];
/** 向き(四元数)。x, y, z, w の順。 */
export type Quat = readonly [number, number, number, number];
export const mul = ([a, b, c, d]: Quat, [x, y, z, w]: Quat): Quat =>
  [d * x + a * w + b * z - c * y, d * y - a * z + b * w + c * x, d * z + a * y - b * x + c * w, d * w - a * x - b * y - c * z];
const inverse = ([x, y, z, w]: Quat): Quat => [-x, -y, -z, w];
const cross = (a: Vec3, b: Vec3): Vec3 => [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]];
const dot = (a: Vec3, b: Vec3) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
/** a + b × k */
export const add = (a: Vec3, b: Vec3, k = 1): Vec3 => [a[0] + b[0] * k, a[1] + b[1] * k, a[2] + b[2] * k];
const unit = (a: Vec3): Vec3 => add([0, 0, 0], a, 1 / (Math.hypot(...a) || 1));
export const spin = (q: Quat, v: Vec3): Vec3 => { const u: Vec3 = [q[0], q[1], q[2]], t = cross(u, v); return add(add(v, t, 2 * q[3]), cross(u, t), 2); };
/** 度で書いた回転。X、Y、Z の順にかける。 */
export const degrees = (x: number, y: number, z: number): Quat => {
  const k = Math.PI / 360;
  return mul(mul([Math.sin(x * k), 0, 0, Math.cos(x * k)], [0, Math.sin(y * k), 0, Math.cos(y * k)]), [0, 0, Math.sin(z * k), Math.cos(z * k)]);
};
/** 3本の軸から向きを作る。 */
const facing = (x: Vec3, y: Vec3, z: Vec3): Quat => {
  const w = 1 + x[0] + y[1] + z[2];
  const q: Quat = w > 0.01 ? [y[2] - z[1], z[0] - x[2], x[1] - y[0], w]
    : x[0] > y[1] && x[0] > z[2] ? [1 + x[0] - y[1] - z[2], y[0] + x[1], z[0] + x[2], y[2] - z[1]]
    : y[1] > z[2] ? [y[0] + x[1], 1 + y[1] - x[0] - z[2], z[1] + y[2], z[0] - x[2]]
    : [z[0] + x[2], z[1] + y[2], 1 + z[2] - x[0] - y[1], x[1] - y[0]];
  return blend(q, q, 0);
};
export const blend = (a: Quat, b: Quat, k: number): Quat => {
  const m = a[0] * b[0] + a[1] * b[1] + a[2] * b[2] + a[3] * b[3] < 0 ? -k : k;
  const q = a.map((v, i) => v * (1 - k) + b[i]! * m), n = Math.hypot(...q);
  return [q[0]! / n, q[1]! / n, q[2]! / n, q[3]! / n];
};

/** 表面の仕上げ。metal は金属らしさ、rough はざらつき(どちらも 0〜1)。glow は自分で光る強さ。 */
export interface Finish { metal: number; rough: number; glow?: number }
export const Finish = {
  soft: { metal: 0, rough: 0.8 },
  gloss: { metal: 0, rough: 0.25 },
  metal: { metal: 1, rough: 0.25 },
  glow: { metal: 0, rough: 0.4, glow: 1.2 },
} as const satisfies Record<string, Finish>;
export interface Surface { color?: string; finish?: Finish }

/** 形。描画ライブラリに依存しない、ただのデータ。 */
export type Shape = Required<Surface> & (
  | { kind: "box"; size: Vec3; round: number }
  | { kind: "oval"; radii: Vec3 }
  | { kind: "cylinder"; radius: number; top: number; height: number }
  | { kind: "capsule"; radius: number; height: number }
  | { kind: "ring"; radius: number; tube: number; arc: number }
  | { kind: "loft"; sections: readonly Section[]; square: number; bumps: readonly Bump[] });
/** loft の断面。[高さ, 横の半径, 前後の半径, 前へのずれ, 横へのずれ]。 */
export type Section = readonly [y: number, x: number, z: number, shift?: number, side?: number];
/** loft のなだらかなふくらみ。[横の位置, 高さ, 横の広がり, 縦の広がり, 押し出す量]。量が負なら後ろへふくらむ。 */
export type Bump = readonly [x: number, y: number, wide: number, tall: number, push: number];

const surface = ({ color = "#cccccc", finish = Finish.soft }: Surface) => ({ color, finish });
/** 箱。round は角の丸み。 */
export const box = (size: Vec3, { round = 0, ...s }: Surface & { round?: number } = {}): Shape => ({ kind: "box", size, round, ...surface(s) });
/** 球。 */
export const sphere = (radius: number, s: Surface = {}): Shape => oval([radius, radius, radius], s);
/** つぶした球。x, y, z それぞれの半径を渡す。 */
export const oval = (radii: Vec3, s: Surface = {}): Shape => ({ kind: "oval", radii, ...surface(s) });
/** 円柱。top は上の半径で、0 にすると円すいになる。 */
export const cylinder = (radius: number, height: number, { top = radius, ...s }: Surface & { top?: number } = {}): Shape => ({ kind: "cylinder", radius, top, height, ...surface(s) });
/** 両端の丸い棒。height は丸みを含む全長。 */
export const capsule = (radius: number, height: number, s: Surface = {}): Shape => ({ kind: "capsule", radius, height, ...surface(s) });
/** 高さごとのだ円を、なめらかにつないだ形。体や手足の輪郭に使う。square を 2 より大きくすると角ばる。 */
export const loft = (sections: readonly Section[], { square = 2, bumps = [], ...s }: Surface & { square?: number; bumps?: readonly Bump[] } = {}): Shape => ({ kind: "loft", sections, square, bumps, ...surface(s) });
/** 輪。床に平らに置いた向き。tube は輪の太さ(半径)。arc を 180 にすると半分の弧になる。 */
export const ring = (radius: number, tube: number, { arc = 360, ...s }: Surface & { arc?: number } = {}): Shape => ({ kind: "ring", radius, tube, arc, ...surface(s) });

export interface Place {
  /** 親の中心から見た位置。 */ at?: Vec3;
  /** 回転と拡大の中心(この部品の中心から見た位置)。腕なら肩。 */ pivot?: Vec3;
  /** 最初の傾き(度)。pivot を中心に傾け、子の部品もいっしょに傾く。 */ turn?: Vec3;
}

/** 3Dモデルの部品。値はどれも「最初に置いた姿勢からの差」。 */
export class Part {
  readonly position = new AnimatedVector(this, 0);
  /** 度数法。 */ readonly rotation = new AnimatedVector(this, 0);
  readonly scale = new AnimatedVector(this, 1);
  readonly children: Part[] = [];
  /** @internal */ readonly home: Vec3;
  /** @internal */ readonly pivot: Vec3;
  /** @internal */ readonly tilt: Quat;
  /** @internal solve() が決めた向きと位置。 */ aim: Quat | null = null;
  /** @internal */ put: Vec3 | null = null;

  /** @internal */
  constructor(readonly model: Model, readonly shape: Shape | null, { at = [0, 0, 0], pivot = [0, 0, 0], turn = [0, 0, 0] }: Place = {}, readonly parent: Part | null = null) {
    const p = parent?.pivot ?? [0, 0, 0];
    this.pivot = pivot;
    this.tilt = degrees(...turn);
    this.home = [at[0] + pivot[0] - p[0], at[1] + pivot[1] - p[1], at[2] + pivot[2] - p[2]];
  }
  /** @internal 今の向き。親から見た値。 */
  get facing(): Quat { const r = this.rotation; return this.aim ?? mul(this.tilt, degrees(r.x.value, r.y.value, r.z.value)); }
  /** @internal root から見た関節の位置と向き。途中の部品の拡大は考えない。 */
  get joint(): { p: Vec3; q: Quat } {
    if (!this.parent) return { p: [0, 0, 0], q: [0, 0, 0, 1] };
    const { p, q } = this.parent.joint;
    return { p: add(p, spin(q, this.place)), q: mul(q, this.facing) };
  }
  /** @internal 今の関節の位置。親から見た値。 */
  get place(): Vec3 { const m = this.position; return this.put ?? add(this.home, [m.x.value, m.y.value, m.z.value]); }
  /** この部品にくっついて動く子の部品を作る。 */
  part(shape: Shape | null, place?: Place): Part {
    const child = new Part(this.model, shape, place, this);
    this.children.push(child);
    return child;
  }
}

/**
 * 2本の骨(ももとすね、上腕と前腕)と先端(足、手)。
 * 先端の置き場所を決めると、ひざやひじの角度は自動で決まる。
 */
export class Limb {
  /** 先端の置き場所。home からの差。 */ readonly reach: AnimatedVector;
  /** 先端の向き(度)。 */ readonly turn: AnimatedVector;
  /** 1 なら置き場所に固定する。0 なら固定せず、部品の回転どおりに動く。 */ readonly hold: AnimatedNumber;
  /** つかんでいる部品。決めると、置き場所はその部品の中心になり、部品についていく。 */ grip: Part | null = null;
  /** @internal */
  constructor(readonly upper: Part, readonly lower: Part, readonly end: Part, /** 先端の最初の置き場所。 */ readonly home: Vec3, private bend: Vec3, /** @internal */ readonly held: number) {
    this.reach = new AnimatedVector(upper, 0);
    this.turn = new AnimatedVector(upper, 0);
    this.hold = new AnimatedNumber(upper, held);
  }
  /** @internal */ solve(): void {
    const { upper, lower, end, reach, turn } = this, k = this.hold.value;
    upper.aim = lower.aim = end.aim = null;
    if (k <= 0) return;
    const a = Math.hypot(...lower.home), b = Math.hypot(...end.home), from = upper.joint.p, base = upper.parent!.joint.q;
    const to = add(this.grip ? this.grip.joint.p : this.home, [reach.x.value, reach.y.value, reach.z.value]);
    const gap = add(to, from, -1), far = Math.min(Math.max(Math.hypot(...gap), Math.abs(a - b) + 1e-4), (a + b) * 0.9999), u = unit(gap);
    const side = this.bend[2] < 0 ? -1 : 1, pole = spin(base, this.bend), w = unit(add(pole, u, -dot(pole, u)));
    const cos = (a * a + far * far - b * b) / (2 * a * far), sin = Math.sqrt(Math.max(0, 1 - cos * cos));
    const first = add(add([0, 0, 0], u, cos), w, sin), second = unit(add(add([0, 0, 0], u, far), first, -a));
    const hinge = unit(cross(u, w)), x = add([0, 0, 0], hinge, -side); // 曲げ伸ばしの軸
    const aimed = (d: Vec3) => { const y = add([0, 0, 0], d, -1); return facing(x, y, cross(x, y)); };
    const q1 = aimed(first), q2 = aimed(second), q3 = degrees(turn.x.value, turn.y.value, turn.z.value);
    const free = [upper.facing, lower.facing, end.facing] as const;
    upper.aim = blend(free[0], mul(inverse(base), q1), k);
    lower.aim = blend(free[1], mul(inverse(q1), q2), k);
    end.aim = blend(free[2], mul(inverse(q2), q3), k);
  }
}

/** デザインモデルの土台。継承して、部品・状態・動きを書く。 */
export abstract class Model {
  private listeners = new Set<() => void>();
  /** モデル全体。これを動かすと全部の部品がついてくる。 */
  readonly root = new Part(this, null);
  protected part(shape: Shape | null, place?: Place): Part { return this.root.part(shape, place); }
  /** @internal */ readonly limbs: Limb[] = [];
  /** 関節が2つある腕や足を作る。bend はひざやひじが向く方向、hold は最初から先端を固定するなら 1。 */
  protected limb(upper: Part, lower: Part, end: Part, { bend, home = end.joint.p, hold = 0 }: { bend: Vec3; home?: Vec3; hold?: number }): Limb {
    const l = new Limb(upper, lower, end, home, bend, hold);
    this.limbs.push(l);
    return l;
  }
  protected state<T>(initial: T): ModelState<T> { return new ModelState<T>(initial); }
  /** @internal 描く直前に、固定した手足の関節の角度を決める。 */ solve(): void { for (const l of this.limbs) l.solve(); }
  /** 画面に出ている間の動き。ModelView が始めて、消えるときに止める。 */
  whenShown(): Motion | null { return null; }
  /** 見た目が変わったフレームごとに1回だけ呼ばれる。 */
  onFrame(l: () => void): () => void { this.listeners.add(l); return () => { this.listeners.delete(l); }; }
  /** @internal */ emit() { for (const l of [...this.listeners]) l(); }
}

/** 全モデル共通の時計。フレームの知らせ方だけを外から差し替える。 */
export class Engine {
  reducedMotion = false;
  /** @internal */ order = 0;
  /** @internal */ pending = new Set<Motion>();
  /** @internal */ active = new Set<Motion>();
  /** @internal */ tails = new Set<To>();
  /** @internal */ dirty = new Set<Model>();
  private last: number | null = null;
  private asked = false;
  requestFrame = (cb: (seconds: number) => void): void => {
    if (typeof requestAnimationFrame !== "undefined") requestAnimationFrame((ms) => cb(ms / 1000));
  };
  /** @internal */ wake() {
    if (this.asked) return;
    this.asked = true;
    this.requestFrame((s) => this.frame(s));
  }
  frame(now: number): void {
    this.asked = false;
    const dt = this.last === null ? 0 : now - this.last;
    for (const m of [...this.tails]) if (m.tail(dt)) this.tails.delete(m);
    for (const m of [...this.active]) this.step(m, dt);
    for (const m of [...this.pending]) {
      this.pending.delete(m);
      this.active.add(m);
      m.begin(++this.order);
      this.step(m, this.reducedMotion ? Infinity : 0);
    }
    const dirty = [...this.dirty];
    this.dirty.clear();
    for (const model of dirty) model.emit();
    const busy = this.active.size + this.pending.size + this.tails.size > 0;
    this.last = busy ? now : null;
    if (busy) this.wake();
  }
  private step(m: Motion, dt: number) {
    if (this.active.has(m) && m.advance(dt) >= 0) m.settle(m.complete);
  }
}
export const engine: Engine = new Engine();
