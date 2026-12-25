// shigusa: 人型の土台。関節、種目の再生、標準の動き。見た目は Mannequin や Person が付ける
import { again, Character, type MoveOptions } from "./character.ts";
import { checkExercise, checkPose, type Exercise, type Fix, type JointName, type PlayOptions, type Pose } from "./exercise.ts";
import {
  add, AnimatedNumber, checkSpeed, checkTimes, degrees, ease, easeIn, easeInOut, Lead, repeat, run, sequence, spin, spring, together, wait,
  type Limb, type Motion, type Part, type Timing, type Vec3,
} from "./core.ts";
import type { Expression, Face } from "./face.ts";

/** 関節の名前と、動かす部品、軸、曲げる向き、左右で反転するか。角度は、立った姿勢を0度とする。 */
const joints = {
  /** 首を前に倒す。 */ neck: [(p) => [p.head], "x", 1, false],
  neckTwist: [(p) => [p.head], "y", 1, false],
  /** 腰から上を前に倒す。 */ waist: [(p) => [p.chest], "x", 1, false],
  waistTwist: [(p) => [p.chest], "y", 1, false],
  waistSide: [(p) => [p.chest], "z", 1, false],
  /** 腕を前に上げる。 */ shoulders: [(p) => p.arms, "x", -1, false],
  /** 腕を横に開く。 */ shouldersOpen: [(p) => p.arms, "z", 1, true],
  shouldersTwist: [(p) => p.arms, "y", 1, true],
  elbows: [(p) => p.hands.map((h) => h.lower), "x", -1, false],
  /** 手を、手のひらの側へ曲げる。 */ wrists: [(p) => p.hands.map((h) => h.end), "z", -1, true],
  /** ももを前に上げる。 */ hips: [(p) => p.feet.map((f) => f.upper), "x", -1, false],
  /** ももを横に開く。 */ hipsOpen: [(p) => p.feet.map((f) => f.upper), "z", 1, true],
  knees: [(p) => p.feet.map((f) => f.lower), "x", 1, false],
  /** つま先を上げる(すねを前に倒す)。 */ ankles: [(p) => p.feet.map((f) => f.end), "x", -1, false],
} satisfies Record<JointName, readonly [(p: Humanoid) => readonly Part[], "x" | "y" | "z", number, boolean]>;
/** 脚の関節。足が床に付いている間は、足の位置から角度が決まる。 */
const legs: readonly string[] = ["hips", "hipsOpen", "knees", "ankles"] satisfies JointName[];

interface Ground { feet: Vec3 | null; /** 体を支える足。0 が左、1 が右。 */ legs: readonly number[]; hands: Vec3 | null; toes: boolean; lean: number; height: number }

/** 骨組みの寸法。関節の位置はここだけで決まるので、見た目を替えても動きは変わらない。 */
export interface Frame {
  /** 足首の高さ。 */ ankle: number; thigh: number; shin: number;
  /** 上腕と前腕の長さ。 */ upper: number; fore: number;
  /** 中心から、股関節と肩までの幅。 */ hip: number; wide: number;
  /** 腰から背中の関節まで、そこから肩と首まで、首から頭の関節までの高さ。 */ waist: number; shoulder: number; neck: number; head: Vec3;
  /** つま先で立ったときの足首の高さと、手をついたときの手首の高さ。 */ toe: number; palm: number;
}

export abstract class Humanoid extends Character {
  /** 腰。 */ readonly body: Part;
  /** 頭の関節。頭の形は、この子の部品として付ける。 */ override readonly head: Part;
  /** 左腕、右腕。中心は肩の関節。 */ override readonly arms: readonly Part[];
  /** 胸。腰から上を曲げるときに回す。 */ readonly chest: Part;
  /** 左手、右手。hold を 1 にすると、置いた場所から動かなくなる。 */ readonly hands: readonly Limb[];
  /** 左足、右足。最初から床に固定されていて、腰を下げるとひざが曲がる。 */ readonly feet: readonly Limb[];
  /** 体の寸法。動きを体型に合わせるときに使う。 */ readonly size: { leg: number; ankle: number; thigh: number; shin: number; upper: number; fore: number; shoulder: number; toe: number; palm: number };
  /** 表情。顔のないモデルにはない。 */ readonly face?: Face;
  /** 待っている間の小さな動きだけに使う首。種目の neck とは混ざらない。 */ protected readonly neck: Part;

  constructor(f: Frame, options: { energy?: Humanoid["energy"] } = {}) {
    super({ energy: options.energy });
    const { ankle, thigh, shin, upper, fore, toe, palm } = f;
    // 立ったときにひざが伸びきらないよう、腰は脚の長さより少し低く置く
    const leg = ankle + (thigh + shin) / 1.004;
    this.size = { leg, ankle, thigh, shin, upper, fore, shoulder: f.waist + f.shoulder, toe, palm };
    // どの部品も、関節の位置が中心になる
    const body = (this.body = this.part(null, { at: [0, leg, 0] })), chest = (this.chest = body.part(null, { at: [0, f.waist, 0] }));
    this.neck = chest.part(null, { at: [0, f.neck, 0] });
    this.head = this.neck.part(null, { at: f.head });
    this.arms = [1, -1].map((s) => chest.part(null, { at: [s * f.wide, f.shoulder, 0], turn: [0, 0, s * 7] }));
    this.hands = this.arms.map((arm, i) => {
      const s = i ? -1 : 1, elbow = arm.part(null, { at: [0, -upper, 0] });
      return this.limb(arm, elbow, elbow.part(null, { at: [0, -fore, 0] }), { bend: [s * 0.4, -0.6, -0.6] });
    });
    this.feet = [1, -1].map((s) => {
      const hip = body.part(null, { at: [s * f.hip, 0, 0] }), knee = hip.part(null, { at: [0, -thigh, 0] });
      // ひざは、つま先と同じ少し外側へ向ける。まっすぐ前だと、体を倒してしゃがんだときに内側へ入る
      return this.limb(hip, knee, knee.part(null, { at: [0, -shin, 0] }), { bend: [s * 0.42, 0, 1], home: [s * (f.hip + 0.045), ankle, 0], hold: 1 });
    });
  }

  /**
   * 種目を動かす。構え、くり返し、元の姿勢に戻る、まで続ける。
   * 動いている種目があれば、その種目は止まり、新しい種目に滑らかに移る。
   */
  play(exercise: Exercise, { times = 1, speed = 1, onRep, onStep }: PlayOptions = {}): Motion {
    checkExercise(exercise);
    checkTimes(times, true);
    const { steps } = exercise, fix = exercise.fix ?? "feet", start = exercise.start ?? {}, height = exercise.height ?? 1, turn = exercise.turn ?? 0;
    const k = 1 / Math.max(0.1, checkSpeed(speed)), t = ease(0.8, easeInOut), ground = this.#plan(fix, start, height);
    // 手とつま先をつく種目は、しゃがんで手をついてから足を引く。終わりは逆にたどる
    const low = ground.toes ? ease(0.6, easeInOut) : null;
    return new Lead(this, sequence(
      ...(low && !(this.#ground?.toes && this.#grounded.value > 0.5) ? [this.#crouch(ground, low)] : []),
      run(() => this.#change(ground)),
      together(
        this.#bend(start, start, t), this.#show("calm"), this.body.position.to({ all: 0 }, t), this.#grounded.to(1, t), this.root.rotation.to({ y: turn }, t),
        ...this.feet.flatMap((f, i) => [f.hold.to(ground.feet && ground.legs.includes(i) ? 1 : 0, t), f.reach.to(ground.feet ? { x: Math.sign(f.home[0]) * Math.sin(((start.hipsOpen ?? 0) * Math.PI) / 180) * (this.size.leg - this.size.ankle), y: ground.feet[1] - f.home[1], z: ground.feet[2] - f.home[2] } : {}, t), f.turn.to({ x: ground.toes ? 65 : 0 }, t)]),
        ...this.hands.flatMap((h) => [h.hold.to(ground.hands ? 1 : 0, t), h.reach.to(ground.hands ? { x: this.#shoulderX(h) - h.home[0], y: ground.hands[1] - h.home[1], z: ground.hands[2] - h.home[2] } : {}, t), this.#palm(h, !ground.hands ? "free" : ground.toes ? "floor" : "bar", t)]),
      ),
      repeat((i) => sequence(
        ...steps.flatMap(({ seconds, pose }, n) => [
          run(() => onStep?.(n, i + 1)),
          pose ? this.#bend(pose === "start" ? start : pose, start, ease(seconds * k, easeInOut)) : wait(seconds * k),
        ]),
        run(() => onRep?.(i + 1)),
      ), times),
      ...(low ? [this.#crouch(ground, low)] : []),
      this.#home(),
    ), true, true);
  }

  /**
   * 上半身の関節を、名前と角度で動かす。書いた関節だけが動き、その姿勢で止まる。戻すときは rest()。
   * 角度の向きは種目と同じ。脚は床に付いているので、動かすときは play() を使う。
   */
  pose(angles: Pose, timing: Timing = ease(0.5, easeInOut)): Motion {
    checkPose(angles, "pose");
    for (const part of [angles, angles.left, angles.right]) for (const key of Object.keys(part ?? {})) {
      if (key === "lean" || legs.includes(key)) throw new Error(`pose() で動かせるのは上半身の関節だけです。「${key}」は play() で動かしてください。`);
    }
    return this.#bend(angles, null, timing);
  }

  /** どんな姿勢からでも、立った姿勢に戻る。動いている種目は止まる。髪や服には触れない。 */
  override rest({ speed }: { speed?: number } = {}): Motion { return new Lead(this, this.#home(speed), false, false); }

  /** 画面から消えたら、種目を止めて立った姿勢に戻す。 */
  protected override whenHidden(): void { if (this.#grounded.value > 0 || this.lead?.essential) this.rest(); }

  #home(speed?: number): Motion {
    const t = ease(0.5 * this.tempo(speed).beat, easeInOut);
    return together(
      this.#grounded.to(0, t), this.#show("calm"),
      ...[this.root, this.body, this.chest, this.head, ...this.limbs.flatMap((l) => [l.upper, l.lower, l.end])].flatMap((p) => [p.position.to({ all: 0 }, t), p.rotation.to({ all: 0 }, t)]),
      ...this.limbs.flatMap((l) => [l.reach.to({ all: 0 }, t), l.turn.to({ all: 0 }, t), l.hold.to(l.held, t)]),
    );
  }

  /** 手のひらの向き。床につくときは手のひらを下に、つかまるときは指を上にする。 */
  #palm(h: Limb, where: "free" | "floor" | "bar", t: Timing): Motion {
    return h.turn.to(where === "floor" ? { x: -90, y: -90 * Math.sign(h.home[0]), z: 0 } : { x: where === "bar" ? 180 : 0, y: 0, z: 0 }, t);
  }
  /** しゃがんで、手を床につく。 */
  #crouch(ground: Ground, t: Timing): Motion {
    const { thigh, shin } = this.size, long = thigh + shin;
    return together(
      this.#grounded.to(0, t), this.body.position.to({ x: 0, y: -0.62 * long, z: -0.22 * long }, t), this.body.rotation.to({ x: 66, y: 0, z: 0 }, t),
      this.chest.rotation.to({ all: 0 }, t), this.head.rotation.to({ x: -20, y: 0, z: 0 }, t),
      ...this.feet.flatMap((f) => [f.hold.to(1, t), f.reach.to({ all: 0 }, t), f.turn.to({ x: 20 }, t)]),
      ...this.hands.flatMap((h) => [h.hold.to(1, t), this.#palm(h, "floor", t), h.reach.to({ x: this.#shoulderX(h) - h.home[0], y: this.size.palm - h.home[1], z: ground.hands![2] * 0.75 - h.home[2] }, t)]),
    );
  }

  /** 関節を、書かれた角度へ動かす。書かれていない関節は base の角度になる。base が null なら動かさない。 */
  #bend(pose: Pose, base: Pose | null, t: Timing): Motion {
    return together(...(Object.keys(joints) as JointName[]).flatMap((name) => {
      const [parts, axis, sign, mirror] = joints[name];
      return parts(this).flatMap((part, i) => {
        const side = i ? "right" : "left", angle = pose[side]?.[name] ?? pose[name] ?? (base ? base[side]?.[name] ?? base[name] ?? 0 : undefined);
        return angle === undefined ? [] : [part.rotation[axis].to(angle * sign * (mirror && i ? -1 : 1), t)];
      });
    }), ...(base ? [this.#leaning.to(pose.lean ?? base.lean ?? 0, t)] : []));
  }

  // ---- 固定した場所から、体の位置と傾きを決める ----
  readonly #grounded = new AnimatedNumber(this.root, 0);
  /** 足を固定しない種目での、体の傾き。 */ readonly #leaning = new AnimatedNumber(this.root, 0);
  #ground: Ground | null = null;
  #shoulderX(h: Limb) { return Math.sign(h.home[0]) * Math.abs(h.upper.home[0]); }

  /** 別の種目に変わるとき、今の姿勢から続ける。 */
  #change(next: Ground) {
    this.solve();
    const { p, pitch } = this.#standing(this.#grounded.value), { position, rotation } = this.body;
    [position.x, position.y, position.z].forEach((n, i) => n.write(p[i]! - this.body.home[i]! - (i === 1 ? this.breath.value : 0), 0));
    rotation.x.write(pitch, 0);
    this.#grounded.write(0, 0);
    this.#leaning.write(next.lean, 0);
    this.#ground = next;
  }

  /** 腰の位置と前後の傾き。k は、固定した場所から決めた姿勢をどれだけ使うか。 */
  #standing(k: number): { p: Vec3; pitch: number } {
    const { body } = this, g = this.#ground;
    body.aim = body.put = null;
    const own = body.place, lean = body.rotation.x.value;
    if (!g || k <= 0) return { p: add(own, [0, this.breath.value, 0]), pitch: lean };
    // 腰を原点に置いたときの、足、手、肩の位置
    for (const l of this.limbs) l.upper.aim = l.lower.aim = l.end.aim = null;
    body.aim = [0, 0, 0, 1]; body.put = [0, 0, 0];
    const middle = (parts: readonly Part[]) => { const [a, b = a] = parts.map((x) => x.joint.p); return [0, (a![1] + b![1]) / 2, (a![2] + b![2]) / 2] as Vec3; };
    const target = (limbs: readonly Limb[]): Vec3 => [0, limbs[0]!.home[1] + limbs[0]!.reach.y.value, limbs[0]!.home[2] + limbs[0]!.reach.z.value];
    // 足を横に開いて立つと、その分だけ腰が下がる
    const legs = g.legs.map((i) => this.feet[i]!), [f] = legs;
    const hip = middle(legs.map((f) => f.upper)), step = add(middle(legs.map((f) => f.end)), hip, -1);
    const side = f!.home[0] + f!.reach.x.value - f!.upper.joint.p[0], far = Math.hypot(...add(f!.end.joint.p, f!.upper.joint.p, -1));
    const foot = add(hip, step, Math.sqrt(Math.max(0, far * far - side * side)) / Math.hypot(step[1], step[2])), angle = (name: "hips" | "knees" | "ankles") => { const [parts, axis, sign] = joints[name], all = parts(this); return (g.legs.reduce((sum, i) => sum + all[i]!.rotation[axis].value, 0) / g.legs.length) * sign; };
    let pitch = this.#leaning.value, p: Vec3 = [0, g.height, 0];
    if (g.feet && g.hands) {
      // 足と手の両方: 肩が、足から long、手から reach の距離になる傾きを求める
      const shoulder = middle(this.arms), hand = middle(this.hands.map((h) => h.end)), T = target(this.feet), H = target(this.hands);
      const line = add(shoulder, foot, -1), base = add(H, T, -1);
      const long = Math.hypot(line[1], line[2]), reach = Math.hypot(hand[1] - shoulder[1], hand[2] - shoulder[2]), wide = Math.hypot(base[1], base[2]);
      const open = Math.acos(Math.min(1, Math.max(-1, (long * long + wide * wide - reach * reach) / (2 * long * wide))));
      pitch = ((Math.atan2(line[1], line[2]) - Math.atan2(base[1], base[2]) - open) * 180) / Math.PI;
      p = add(T, spin(degrees(pitch, 0, 0), foot), -1);
    } else if (g.feet) {
      pitch = angle("hips") + angle("ankles") - angle("knees");
      p = add(target(this.feet), spin(degrees(pitch, 0, 0), foot), -1);
    } else if (g.hands) p = add(target(this.hands), spin(degrees(pitch, 0, 0), middle(this.hands.map((h) => h.end))), -1);
    body.aim = body.put = null;
    const from = add(own, [0, this.breath.value, 0]);
    return { p: add(from, add(p, from, -1), k), pitch: lean + (pitch - lean) * k };
  }
  /** @internal */ override solve() {
    const { p, pitch } = this.#standing(this.#grounded.value), r = this.body.rotation;
    this.body.put = p;
    this.body.aim = degrees(pitch, r.y.value, r.z.value);
    for (const l of this.limbs) l.solve();
  }

  /** 固定する場所を、体型と構えの姿勢に合わせて決める。 */
  #plan(fix: Fix, start: Pose, height: number): Ground {
    const lean = start.lean ?? 0, legs = fix === "left foot" ? [0] : fix === "right foot" ? [1] : [0, 1];
    if (fix === "feet" || legs.length === 1) return { feet: [0, this.size.ankle, 0], legs, hands: null, toes: false, lean, height };
    if (fix === "hips") return { feet: null, legs, hands: null, toes: false, lean, height };
    if (fix === "hands") return { feet: null, legs, hands: [0, height, 0], toes: false, lean, height };
    // 手とつま先: 構えの姿勢で、手が肩の真下に来るように置く
    const { thigh, shin, upper, fore, shoulder, toe, palm } = this.size, long = thigh + shin + shoulder;
    const reach = Math.sqrt(upper * upper + fore * fore + 2 * upper * fore * Math.cos(((start.elbows ?? 0) * Math.PI) / 180)), half = Math.sqrt(long * long - (palm + reach - toe) ** 2) / 2;
    return { feet: [0, toe, -half], legs, hands: [0, palm, half], toes: true, lean, height };
  }

  // ---- 標準の動きを、関節のある体に合わせて書き直したもの ----

  /** 息をして、少し首を動かし、ときどきまばたきする。 */
  override idle(): Motion {
    const { beat } = this.tempo(), t = ease(1.5 * beat, easeInOut), slow = ease(2.6 * beat, easeInOut), { face, neck } = this;
    return together(
      // 足が床に付いているので、上ではなく下へ沈む
      repeat(() => sequence(this.breath.to(-0.012 * this.big, t), this.breath.to(0, t))),
      repeat(() => sequence(neck.rotation.y.to(3, slow), wait(0.6), neck.rotation.y.to(-3, slow), wait(0.4), neck.rotation.y.to(0, slow))),
      ...(face ? [repeat(() => sequence(
        wait(1.6), face.blink(), wait(2.3), face.look(0.2, 0.05), wait(0.8), face.look(0, 0),
        face.blink(), wait(0.09), face.blink(), wait(2.9), face.look(-0.2, 0), wait(0.7), face.look(0, 0),
      ))] : []),
    );
  }
  /** ひじから先を振る。 */
  override greet({ times = 2, speed }: MoveOptions = {}): Motion {
    const { quick, soft } = this.#pace(speed), b = this.big, arm = this.arms[0]!.rotation, fore = this.hands[0]!.lower.rotation, { body, head } = this;
    return this.#acting("happy", sequence(
      together(arm.to({ z: 74, x: -14 }, soft), fore.to({ z: 92 }, soft), head.rotation.to({ z: -9 * b }, soft), body.rotation.to({ z: 3 * b }, soft), body.position.to({ x: -0.022 * b }, soft)),
      ...again(times, () => sequence(fore.to({ z: 58 }, quick(1.1)), fore.to({ z: 100 }, quick(1.1)))),
      together(arm.to({ z: 0, x: 0 }, soft), fore.to({ z: 0 }, soft), head.rotation.to({ z: 0 }, soft), body.rotation.to({ z: 0 }, soft), body.position.to({ x: 0 }, soft)),
    ));
  }
  override nod({ times = 2, speed }: MoveOptions = {}): Motion {
    const { quick, soft } = this.#pace(speed), b = this.big, { body, head } = this;
    const tip = (x: number) => together(head.rotation.to({ x: x * b }, quick(1.1)), body.rotation.to({ x: Math.max(0, x) * 0.2 * b }, quick(1.1)));
    return this.#acting("gentle", sequence(...again(times, () => sequence(tip(20), tip(-4))), together(head.rotation.to({ x: 0 }, soft), body.rotation.to({ x: 0 }, soft))));
  }
  /** おじぎ。 */
  bow({ times = 1, speed }: MoveOptions = {}): Motion {
    const { quick } = this.#pace(speed), b = Math.min(this.big, 1.15), { beat } = this.tempo(speed);
    const bend = (k: number, n: number) => together(
      this.body.rotation.to({ x: 34 * b * k }, quick(n)), this.body.position.to({ z: -0.05 * b * k }, quick(n)), this.head.rotation.to({ x: 14 * b * k }, quick(n * 1.15)),
      ...this.arms.map((a) => a.rotation.to({ x: -18 * b * k }, quick(n))),
    );
    return this.#acting("closed", sequence(...again(times, () => sequence(bend(1, 2.6), wait(0.35 * beat), bend(0, 3)))));
  }
  /** いやいや、と首を振る。 */
  refuse({ times = 2, speed }: MoveOptions = {}): Motion {
    const { quick } = this.#pace(speed), b = this.big;
    const turn = (y: number) => together(this.head.rotation.to({ y: y * b }, quick(1.1)), this.chest.rotation.to({ y: -y * 0.25 * b }, quick(1.1)));
    return this.#acting("closed", sequence(...again(times, () => sequence(turn(28), turn(-28))), turn(0)));
  }
  override jump({ times = 1, speed }: MoveOptions = {}): Motion {
    return this.#acting("happy", sequence(...again(times, () => this.#hop(speed, 70))));
  }
  override cheer({ times = 2, speed }: MoveOptions = {}): Motion {
    const { soft } = this.#pace(speed), { head } = this;
    return this.#acting("happy", sequence(
      ...again(times, (i) => together(this.#hop(speed, 158), head.rotation.to({ z: (i % 2 ? 9 : -9) * this.big }, soft))), head.rotation.to({ z: 0 }, soft),
    ));
  }
  override sad({ speed }: Pick<MoveOptions, "speed"> = {}): Motion {
    const { quick, soft } = this.#pace(speed), b = Math.min(this.big, 1.2), { beat } = this.tempo(speed);
    const slump = (k: number, t: Timing) => together(
      this.head.rotation.to({ x: 24 * b * k }, t), this.body.rotation.to({ x: 9 * b * k }, t), this.#sit(0.1 * k, t), ...this.arms.map((a) => a.rotation.to({ x: -14 * b * k }, t)),
    );
    return this.#acting("sad", sequence(slump(1, quick(4.5)), wait(1.2 * beat), slump(0, soft)));
  }

  /** 1回跳ねる。arms は腕を上げる角度。 */
  #hop(speed: number | undefined, arms: number): Motion {
    const { quick, soft, beat } = this.#pace(speed), b = this.big, { root, body, feet } = this;
    const out = (n: number) => ease(0.14 * n * beat), fall = (n: number) => ease(0.14 * n * beat, easeIn);
    const swing = (z: number, x: number, t: Timing) => together(...this.arms.map((a, i) => a.rotation.to({ z: i ? -z : z, x }, t)));
    const toes = (x: number, t: Timing) => together(...feet.map((f) => f.turn.x.to(x, t)));
    return sequence(
      together(this.#sit(0.42 * b, quick(1.9)), body.rotation.to({ x: 18 * b }, quick(1.9)), swing(4, 34 * b, quick(1.9))),
      together(this.#sit(0, out(1)), body.rotation.to({ x: -3 }, out(1.2)), swing(arms, 0, out(1.7))),
      together(sequence(root.position.y.to(0.36 * b, out(1.6)), root.position.y.to(0, fall(1.5))), sequence(toes(36, out(1.6)), toes(0, fall(1.5)))),
      together(this.#sit(0.32 * b, out(1.1)), body.rotation.to({ x: 13 * b }, out(1.1))),
      together(this.#sit(0, soft), body.rotation.to({ x: 0 }, soft), swing(0, 0, soft)),
    );
  }
  /** 腰を下ろす。1 で、ももが床と平行になる。 */
  #sit(depth: number, t: Timing): Motion {
    const long = this.size.thigh + this.size.shin;
    return this.body.position.to({ y: -0.57 * long * depth, z: -0.28 * long * depth }, t);
  }
  /** 表情を付けて演じ、終わったらふつうの顔に戻る。 */
  #acting(expression: Expression, motion: Motion): Motion {
    return sequence(together(this.#show(expression), motion), this.#show("calm"));
  }
  #show(expression: Expression): Motion { return this.face?.show(expression) ?? sequence(); }
  #pace(speed?: number) {
    const { beat } = this.tempo(speed);
    return { beat, quick: (n = 1) => ease(0.14 * n * beat, easeInOut), soft: spring({ duration: 0.45 * beat, bounce: { calm: 0.1, normal: 0.2, lively: 0.3 }[this.energy] }) };
  }
}
