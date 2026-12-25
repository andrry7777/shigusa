// shigusa: すぐ使えるキャラクターと、その標準の動き
import { add, AnimatedNumber, box, checkSpeed, checkTimes, capsule, ease, easeIn, easeInOut, Finish, Lead, Model, oval, repeat, sequence, sphere, spring, together, type Motion, type Part, type Timing } from "./core.ts";

/** 元気さ。動きの大きさと速さがまとめて変わる。 */
export type Energy = "calm" | "normal" | "lively";
/** 標準の動きに渡せるもの。どちらも省略できる。 */
export interface MoveOptions {
  /** 回数。 */ times?: number;
  /** 速さの倍率。1 が標準で、0.5 は半分の速さ。元気さと掛け合わさる。 */ speed?: number;
}
export interface CharacterOptions { color?: string; energy?: Energy }

/**
 * キャラクターの土台。形を作って body、head、arms を割り当てれば、下の動きがすべて使える。
 * 高さは約2、足元は高さ0にそろえる。
 */
export abstract class Character extends Model {
  abstract readonly body: Part;
  readonly head: Part | null = null;
  readonly arms: readonly Part[] = [];
  energy: Energy;
  constructor({ energy = "normal" }: CharacterOptions = {}) { super(); 
    if (!["calm", "normal", "lively"].includes(energy)) throw new Error(`energy は calm、normal、lively のどれかです(受け取った値: ${energy})。`);
    this.energy = energy;
  }

  /** 息による体の上下。ほかの動きと取り合わないよう、体の位置とは別に持つ。 */
  protected readonly breath = new AnimatedNumber(this.root, 0);
  /** @internal */ override solve() { this.body.put = null; this.body.put = add(this.body.place, [0, this.breath.value, 0]); super.solve(); }

  override whenShown() { return this.idle(); }

  /** 待っている間の、息をするような動き。 */
  idle(): Motion {
    return repeat(() => sequence(
      this.breath.to(0.04 * this.big, ease(1.1 * this.tempo().beat, easeInOut)),
      this.breath.to(0, ease(1.1 * this.tempo().beat, easeInOut)),
    ));
  }
  /** あいさつ。腕があれば手を振り、なければ体をゆらす。times は振る回数。 */
  greet({ times = 2, speed }: MoveOptions = {}): Motion {
    const arm = this.arms[0], { beat, bouncy } = this.tempo(speed), t = ease(0.16 * beat, easeInOut);
    if (!arm) return this.#sway(this.head ?? this.body, times, beat);
    const turn = (deg: number, how?: Timing) => arm.rotation.to({ z: this.#side(arm) * deg }, how);
    return together(
      sequence(turn(150, bouncy), ...again(times, () => sequence(turn(120, t), turn(155, t))), turn(0)),
      this.#sway(this.head, times, beat),
    );
  }
  /** うなずく。 */
  nod({ times = 2, speed }: MoveOptions = {}): Motion {
    const p = this.head ?? this.body, t = ease(0.18 * this.tempo(speed).beat, easeInOut);
    return sequence(...again(times, () => sequence(p.rotation.to({ x: 22 * this.big }, t), p.rotation.to({ x: 0 }, t))));
  }
  /** 縮んでから跳ねる。 */
  jump({ times = 1, speed }: MoveOptions = {}): Motion {
    const { position, scale } = this.root, { beat, bouncy } = this.tempo(speed), up = 0.22 * beat;
    return sequence(...again(times, () => sequence(
      scale.to({ x: 1.12, y: 0.82, z: 1.12 }, ease(0.14 * beat)),
      together(scale.to({ all: 1 }, bouncy), sequence(position.to({ y: 0.5 * this.big }, ease(up)), position.to({ y: 0 }, ease(up, easeIn)))),
    )));
  }
  /** 両手を上げて跳ねる。 */
  cheer({ times = 2, speed }: MoveOptions = {}): Motion {
    const { bouncy } = this.tempo(speed);
    const arms = (deg: number) => together(...this.arms.map((a) => a.rotation.to({ z: this.#side(a) * deg }, bouncy)));
    return sequence(together(arms(155), this.jump({ times, speed })), arms(0));
  }
  /** うつむいて、しばらくして戻る。 */
  sad({ speed }: Pick<MoveOptions, "speed"> = {}): Motion {
    const p = this.head ?? this.body, { beat } = this.tempo(speed), t = ease(0.6 * beat, easeInOut);
    return sequence(
      together(p.rotation.to({ x: 28 }, t), this.root.scale.to({ y: 0.94 }, t)),
      p.rotation.to({ x: 24 }, ease(0.9 * beat)),
      together(p.rotation.to({ x: 0 }), this.root.scale.to({ y: 1 })),
    );
  }

  /** どんな姿勢からでも、最初の姿勢に戻る。大きさは、標準の動きが変える部品だけを戻すので、隠した部品は隠れたまま。 */
  rest({ speed }: Pick<MoveOptions, "speed"> = {}): Motion {
    const t = ease(0.5 * this.tempo(speed).beat, easeInOut), back: Motion[] = [], sized = new Set<Part | null>([this.root, this.body, this.head, ...this.arms]);
    const visit = (p: Part) => { back.push(p.position.to({ all: 0 }, t), p.rotation.to({ all: 0 }, t)); if (sized.has(p)) back.push(p.scale.to({ all: 1 }, t)); p.children.forEach(visit); };
    visit(this.root);
    for (const l of this.limbs) back.push(l.reach.to({ all: 0 }, t), l.turn.to({ all: 0 }, t), l.hold.to(l.held, t));
    return new Lead(this, together(...back), false, false);
  }

  /** 元気さから決まる、動きの大きさ。 */
  protected get big() { return { calm: 0.6, normal: 1, lively: 1.4 }[this.energy]; }
  /** 元気さから決まる、弾むばね。 */
  protected get bouncy() { return this.tempo().bouncy; }
  /** 元気さと speed から決まる、1拍の長さと弾むばね。 */
  protected tempo(speed = 1) {
    const beat = { calm: 1.35, normal: 1, lively: 0.8 }[this.energy] / Math.max(0.1, checkSpeed(speed));
    return { beat, bouncy: spring({ duration: 0.45 * beat, bounce: { calm: 0.1, normal: 0.35, lively: 0.5 }[this.energy] }) };
  }
  #side(arm: Part) { return arm.home[0] < 0 ? -1 : 1; }
  #sway(p: Part | null, times: number, beat: number): Motion {
    if (!p) return sequence();
    const t = ease(0.22 * beat, easeInOut), z = 12 * this.big;
    return sequence(...again(times, (i) => p.rotation.to({ z: i % 2 ? z : -z }, t)), p.rotation.to({ z: 0 }));
  }
}

/** @internal make を times 回呼んで、動きを並べる。 */
export const again = (times: number, make: (i: number) => Motion) => Array.from({ length: checkTimes(times) }, (_, i) => make(i));

export class Robot extends Character {
  readonly body: Part; override readonly head: Part; override readonly arms: readonly Part[];
  constructor({ color = "#4f7cff", ...rest }: CharacterOptions = {}) {
    super(rest);
    const main = { color, finish: Finish.gloss }, steel = { color: "#c9d1dc", finish: Finish.metal };
    this.body = this.part(box([0.9, 0.8, 0.6], { round: 0.16, ...main }), { at: [0, 0.75, 0] });
    this.head = this.body.part(box([0.8, 0.6, 0.6], { round: 0.2, ...main }), { at: [0, 0.78, 0], pivot: [0, -0.3, 0] });
    this.head.part(box([0.6, 0.34, 0.1], { round: 0.05, color: "#1b2333", finish: Finish.gloss }), { at: [0, 0, 0.28] });
    for (const x of [-0.14, 0.14]) this.head.part(sphere(0.055, { color: "#8ff0ff", finish: Finish.gloss }), { at: [x, 0, 0.33] });
    this.head.part(capsule(0.03, 0.24, steel), { at: [0, 0.38, 0] });
    this.head.part(sphere(0.07, { color: "#ffb020", finish: Finish.gloss }), { at: [0, 0.52, 0] });
    this.arms = [1, -1].map((s) => this.body.part(capsule(0.1, 0.62, steel), { at: [s * 0.57, 0, 0], pivot: [0, 0.22, 0] }));
    for (const x of [-0.22, 0.22]) this.part(capsule(0.12, 0.44, steel), { at: [x, 0.22, 0] });
  }
}

export class Rabbit extends Character {
  readonly body: Part; override readonly head: Part; readonly ears: readonly Part[];
  constructor({ color = "#f4efe6", ...rest }: CharacterOptions = {}) {
    super(rest);
    const fur = { color, finish: Finish.soft }, pink = { color: "#f3a6b4", finish: Finish.soft }, dark = { color: "#2a2230", finish: Finish.gloss };
    this.body = this.part(oval([0.42, 0.46, 0.38], fur), { at: [0, 0.48, 0] });
    this.head = this.body.part(oval([0.42, 0.36, 0.36], fur), { at: [0, 0.68, 0.06], pivot: [0, -0.28, 0] });
    for (const x of [-0.16, 0.16]) this.head.part(sphere(0.05, dark), { at: [x, 0.05, 0.32] });
    this.head.part(oval([0.05, 0.035, 0.04], pink), { at: [0, -0.06, 0.36] });
    this.ears = [1, -1].map((s) => {
      const ear = this.head.part(oval([0.1, 0.34, 0.07], fur), { at: [s * 0.17, 0.56, 0], pivot: [0, -0.3, 0] });
      ear.part(oval([0.055, 0.25, 0.03], pink), { at: [0, 0, 0.055] });
      return ear;
    });
    for (const x of [-0.2, 0.2]) this.part(oval([0.14, 0.09, 0.24], fur), { at: [x, 0.09, 0.16] });
    this.body.part(sphere(0.13, fur), { at: [0, -0.18, -0.38] });
  }
  // 腕がないので、標準のあいさつに耳の動きを足す
  override greet({ times = 2, speed }: MoveOptions = {}) {
    const { beat, bouncy } = this.tempo(speed), t = ease(0.16 * beat, easeInOut);
    return together(
      super.greet({ times, speed }),
      ...this.ears.map((e) => sequence(...again(times, () => sequence(e.rotation.to({ x: 35 }, t), e.rotation.to({ x: 0 }, bouncy))))),
    );
  }
}
