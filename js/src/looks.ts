// 人型の見た目: 体型、髪型、服、小物、色。
// どれも、名前ごとに「渡された関節へ部品を付ける関数」1つで書く。関節を足したり動かしたりはしない。
// 種類を増やすときは、関数を1つ足すだけでよい。
import { Finish, box, capsule, cylinder, oval, ring, sphere, type Part, type Surface, type Vec3 } from "./core.ts";
import type { CharacterOptions } from "./character.ts";
import { pair } from "./face.ts";
import { hash } from "./hash.ts";

const { soft, gloss, metal } = Finish;

// ---------------------------------------------------------------- 体型

export interface Build {
  /** もも、すねの長さ */ thigh: number; shin: number;
  /** 肩と股関節の、中心からの幅 */ shoulder: number; hip: number;
  /** 手足の太さの倍率 */ arm: number; leg: number;
  /** 胸、腰まわりの半径 [横, 奥行き] */ chest: [number, number]; waist: [number, number]; pelvis: [number, number];
}
export const builds = {
  slim: { thigh: 0.43, shin: 0.41, shoulder: 0.205, hip: 0.088, arm: 0.88, leg: 0.88, chest: [0.185, 0.122], waist: [0.142, 0.105], pelvis: [0.168, 0.128] },
  regular: { thigh: 0.42, shin: 0.4, shoulder: 0.225, hip: 0.095, arm: 1, leg: 1, chest: [0.205, 0.138], waist: [0.162, 0.12], pelvis: [0.182, 0.138] },
  strong: { thigh: 0.42, shin: 0.4, shoulder: 0.27, hip: 0.1, arm: 1.32, leg: 1.18, chest: [0.25, 0.165], waist: [0.178, 0.128], pelvis: [0.19, 0.145] },
  round: { thigh: 0.4, shin: 0.38, shoulder: 0.245, hip: 0.108, arm: 1.2, leg: 1.24, chest: [0.228, 0.168], waist: [0.232, 0.198], pelvis: [0.222, 0.182] },
} satisfies Record<string, Build>;

// ---------------------------------------------------------------- 見た目の選択肢

/** 髪、服、小物を付けるときに使える部品 */
export interface Body {
  build: Build;
  torso: Part; chest: Part; head: Part;
  arms: readonly Part[]; elbows: readonly Part[];
  thighs: readonly Part[]; shins: readonly Part[];
  hips: Part;
}
type Dress = (body: Body, color: string) => void;
/** 頭の大きさ（半径）。髪と小物はこれに合わせて作る */
export const skull: Vec3 = [0.205, 0.225, 0.205];

/** 両端が丸く、太さの変わる棒。上の端が部品の中心になる */
export function limb(parent: Part, length: number, top: number, bottom: number, look: Surface, from = 0) {
  parent.part(sphere(top, look), { at: [0, -from, 0] });
  parent.part(cylinder(bottom, length, { ...look, top }), { at: [0, -from - length / 2, 0] });
  parent.part(sphere(bottom, look), { at: [0, -from - length, 0] });
}
/** 奥行きをつぶした円柱 */
function barrel(parent: Part, bottom: [number, number], top: [number, number], height: number, look: Surface, at: Vec3) {
  parent.part(cylinder(bottom[0], height, { ...look, top: top[0] }), { at }).scale.z.write((bottom[1] / bottom[0] + top[1] / top[0]) / 2, 0);
}

/** 肌の見える体。服はこの上に重ねる */
export function figure({ build, torso, chest, head, arms, elbows, thighs, shins }: Body, skin: Surface) {
  const k = build.arm, l = build.leg;
  torso.part(oval([build.pelvis[0], 0.12, build.pelvis[1]], skin), { at: [0, 0.005, 0] });
  torso.part(oval([build.waist[0], 0.17, build.waist[1]], skin), { at: [0, 0.16, 0.004] });
  chest.part(oval([build.chest[0], 0.18, build.chest[1]], skin), { at: [0, 0.13, 0] });
  chest.part(capsule(0.066, build.shoulder * 2, skin), { at: [0, 0.232, -0.008], turn: [0, 0, 90] });
  chest.part(cylinder(0.068 * Math.sqrt(k), 0.12, { ...skin, top: 0.058 }), { at: [0, 0.315, 0] });
  for (const arm of arms) {
    limb(arm, 0.27, 0.068 * k, 0.049 * k, skin);
    if (k > 1.25) arm.part(oval([0.064 * k, 0.1, 0.066 * k], skin), { at: [0, -0.12, 0.008] });
  }
  for (const elbow of elbows) {
    limb(elbow, 0.235, 0.049 * k, 0.034 * k, skin);
    elbow.part(oval([0.046 * k, 0.08, 0.046 * k], skin), { at: [0, -0.07, 0] });
  }
  for (const thigh of thighs) limb(thigh, build.thigh, 0.1 * l, 0.064 * l, skin);
  for (const shin of shins) {
    limb(shin, build.shin, 0.064 * l, 0.04 * l, skin);
    shin.part(oval([0.053 * l, 0.12, 0.056 * l], skin), { at: [0, -0.13, -0.02] });
  }
  pair((side) => head.part(oval([0.026, 0.045, 0.034], skin), { at: [side * 0.2, -0.015, -0.005], turn: [0, side * 18, 0] }));
  head.part(oval([0.019, 0.022, 0.024], skin), { at: [0, -0.045, 0.205] });
}
/** 手。手首に付ける。side は 1 が左手 */
export function hand(wrist: Part, side: number, skin: Surface) {
  const palm = wrist.part(oval([0.034, 0.056, 0.046], skin), { at: [0, -0.045, 0.004] });
  palm.part(capsule(0.0155, 0.07, skin), { at: [0, 0.012, 0.045], turn: [-28, 0, 0] });
  palm.part(oval([0.027, 0.036, 0.041], skin), { at: [side * -0.008, -0.045, 0.004], turn: [0, 0, side * -14] });
}
/** くつ。足首に付ける。つま先を少し外に向ける */
export function shoe(foot: Part, side: number, color: string) {
  const white = { color: "#ffffff", finish: soft }, sole = { color, finish: gloss };
  const ball = foot.part(null, { at: [side * 0.014, -0.09, 0.1], turn: [0, side * 8, 0] });
  ball.part(oval([0.06, 0.022, 0.1], sole), { at: [0, 0.022, 0.014] });
  ball.part(oval([0.053, 0.022, 0.09], sole), { at: [0, 0.022, -0.09] });
  ball.part(box([0.098, 0.034, 0.16], { ...sole, round: 0.016 }), { at: [0, 0.019, -0.04] });
  ball.part(oval([0.054, 0.05, 0.085], white), { at: [0, 0.05, 0.015] });
  ball.part(oval([0.05, 0.056, 0.095], white), { at: [0, 0.055, -0.07] });
  ball.part(cylinder(0.05, 0.07, { ...white, top: 0.047 }), { at: [0, 0.085, -0.1] });
  ball.part(ring(0.043, 0.012, white), { at: [0, 0.12, -0.1] });
}

/** 頭のうしろ半分をおおう、髪の土台 */
const cover = ({ head }: Body, color: string, size = 1) =>
  head.part(oval([skull[0] * 1.075 * size, skull[1] * 0.97 * size, skull[2] * 1.06 * size], { color, finish: soft }), { at: [0, 0.045, -0.034] });
/** 前髪。x の並びに、丸いふさを置く */
const bangs = ({ head }: Body, color: string, locks: [x: number, y: number, tilt: number][], size = 1) => {
  for (const [x, y, tilt] of locks) head.part(oval([0.062 * size, 0.082 * size, 0.045], { color, finish: soft }), { at: [x, y, 0.165 - Math.abs(x) * 0.5], turn: [-24, x * 190, tilt] });
};

export const hairs = {
  /** 短く整えた髪 */
  short(b, color) { cover(b, color); bangs(b, color, [[-0.1, 0.155, 30], [-0.035, 0.17, 24], [0.035, 0.172, 18], [0.1, 0.155, -20]]); },
  /** 坊主 */
  buzz(b, color) { b.head.part(oval([0.203, 0.226, 0.208], { color, finish: soft }), { at: [0, 0.024, -0.014] }); },
  /** ボブ */
  bob(b, color) {
    cover(b, color, 1.05);
    pair((side) => b.head.part(oval([0.07, 0.19, 0.13], { color, finish: soft }), { at: [side * 0.175, -0.045, -0.015] }));
    b.head.part(oval([0.2, 0.2, 0.11], { color, finish: soft }), { at: [0, -0.05, -0.13] });
    bangs(b, color, [[-0.12, 0.13, 8], [-0.06, 0.14, 4], [0, 0.143, 0], [0.06, 0.14, -4], [0.12, 0.13, -8]]);
  },
  /** おだんご */
  bun(b, color) {
    cover(b, color);
    b.head.part(sphere(0.098, { color, finish: soft }), { at: [0, 0.29, -0.07] });
    b.head.part(ring(0.056, 0.018, { color: "#ff6b57", finish: soft }), { at: [0, 0.232, -0.058], turn: [-14, 0, 0] });
    bangs(b, color, [[-0.105, 0.145, 38], [0.105, 0.145, -38], [-0.045, 0.176, 50], [0.045, 0.176, -50]]);
  },
  /** ポニーテール */
  ponytail(b, color) {
    cover(b, color);
    b.head.part(ring(0.04, 0.018, { color: "#ffd23f", finish: soft }), { at: [0, 0.13, -0.245], turn: [68, 0, 0] });
    const tail = b.head.part(null, { at: [0, 0.13, -0.25], turn: [24, 0, 0] });
    tail.part(oval([0.07, 0.11, 0.07], { color, finish: soft }), { at: [0, -0.06, -0.03] });
    tail.part(oval([0.062, 0.16, 0.058], { color, finish: soft }), { at: [0, -0.19, -0.02] });
    tail.part(oval([0.036, 0.09, 0.034], { color, finish: soft }), { at: [0, -0.33, 0] });
    bangs(b, color, [[-0.1, 0.15, 46], [-0.03, 0.172, 52], [0.05, 0.168, 48], [0.115, 0.14, -14]]);
  },
  /** くるくるの髪 */
  curly(b, color) {
    cover(b, color, 1.04);
    for (let i = 0; i < 26; i++) {
      const y = 1 - (i / 25) * 1.12, r = Math.sqrt(Math.max(0, 1 - y * y)), a = i * 2.399963;
      const x = Math.cos(a) * r, z = Math.sin(a) * r;
      if (z > 0.35 && y < 0.6) continue; // 顔にはかぶせない
      b.head.part(sphere(0.074, { color, finish: soft }), { at: [x * 0.215, 0.05 + y * 0.225, z * 0.205 - 0.03] });
    }
  },
  /** つんつんした髪 */
  spiky(b, color) {
    cover(b, color);
    for (const [x, y, z, tx, tz] of [
      [0, 0.24, 0.07, 32, 0], [-0.1, 0.22, 0.05, 24, 26], [0.1, 0.22, 0.05, 24, -26], [0, 0.27, -0.05, -8, 0], [-0.12, 0.215, -0.06, -14, 36],
      [0.12, 0.215, -0.06, -14, -36], [0, 0.21, -0.16, -44, 0], [-0.18, 0.12, -0.05, -8, 66], [0.18, 0.12, -0.05, -8, -66],
    ] as const) b.head.part(cylinder(0.072, 0.17, { color, finish: soft, top: 0.008 }), { at: [x, y, z], turn: [tx, 0, tz] });
  },
  /** ロング */
  long(b, color) {
    cover(b, color, 1.04);
    b.head.part(oval([0.205, 0.3, 0.09], { color, finish: soft }), { at: [0, -0.15, -0.155] });
    pair((side) => b.head.part(oval([0.055, 0.27, 0.085], { color, finish: soft }), { at: [side * 0.18, -0.13, -0.05] }));
    bangs(b, color, [[-0.115, 0.13, 34], [-0.055, 0.168, 44], [0.055, 0.168, -44], [0.115, 0.13, -34]]);
  },
} satisfies Record<string, Dress>;

/** 胴に着る服。胸からすそまで */
function shirt({ build, torso, chest }: Body, look: Surface, hem = true) {
  const { chest: c, waist: w, pelvis: p } = build;
  chest.part(oval([c[0] + 0.012, 0.19, c[1] + 0.012], look), { at: [0, 0.13, 0] });
  chest.part(capsule(0.073, build.shoulder * 2 + 0.03, look), { at: [0, 0.232, -0.008], turn: [0, 0, 90] });
  if (!hem) return;
  torso.part(oval([w[0] + 0.018, 0.17, w[1] + 0.018], look), { at: [0, 0.17, 0.004] });
  barrel(torso, [Math.max(p[0] + 0.03, build.hip + 0.1 * build.leg + 0.024), p[1] + 0.034], [w[0] + 0.018, w[1] + 0.018], 0.15, look, [0, 0.085, 0]);
}
function sleeves({ build, arms, elbows }: Body, look: Surface, long: boolean) {
  const k = build.arm;
  for (const arm of arms) limb(arm, long ? 0.25 : 0.12, 0.066 * k + 0.009, (long ? 0.056 : 0.066) * k + 0.012, look);
  if (long) for (const elbow of elbows) { limb(elbow, 0.18, 0.052 * k + 0.012, 0.046 * k + 0.01, look); elbow.part(ring(0.04 * k + 0.012, 0.016, look), { at: [0, -0.195, 0] }); }
}
function pants({ build, hips, thighs, shins }: Body, look: Surface, length: "short" | "tight" | "loose") {
  const k = build.leg, fat = length === "tight" ? 0.007 : 0.018, [w, d] = build.pelvis;
  hips.part(oval([w + fat, 0.125, d + fat], look), { at: [0, 0.005, 0] });
  for (const thigh of thighs) limb(thigh, length === "short" ? build.thigh * 0.55 : build.thigh, 0.1 * k + fat, (length === "short" ? 0.092 : 0.066) * k + fat, look);
  if (length === "short") return;
  for (const shin of shins) {
    limb(shin, build.shin * 0.84, 0.066 * k + fat, (length === "loose" ? 0.052 : 0.043) * k + fat, look);
    shin.part(oval([0.054 * k + fat, 0.12, 0.056 * k + fat], look), { at: [0, -0.13, -0.02] });
  }
}
const navy = { color: "#2a3050", finish: soft }, charcoal = { color: "#32343f", finish: soft };

export const outfits = {
  /** Tシャツと短パン */
  tee(b, color) { const look = { color, finish: soft }; shirt(b, look); sleeves(b, look, false); pants(b, navy, "short"); },
  /** タンクトップとレギンス */
  tank(b, color) { shirt(b, { color, finish: soft }); pants(b, charcoal, "tight"); },
  /** パーカーとスウェット */
  hoodie(b, color) {
    const look = { color, finish: soft };
    shirt(b, look); sleeves(b, look, true); pants(b, charcoal, "loose");
    b.chest.part(ring(0.098, 0.042, look), { at: [0, 0.3, -0.03], turn: [16, 0, 0] });
    b.torso.part(box([b.build.waist[0] * 1.35, 0.11, 0.05], { ...look, round: 0.024 }), { at: [0, 0.12, b.build.waist[1] + 0.012] });
    pair((side) => b.chest.part(capsule(0.007, 0.12, { color: "#ffffff" }), { at: [side * 0.035, 0.2, b.build.chest[1] + 0.008], turn: [-14, 0, 0] }));
  },
  /** セパレートのトレーニングウェア */
  sport(b, color) {
    const look = { color, finish: soft };
    shirt(b, look, false); pants(b, look, "tight");
    b.torso.part(ring(1, 0.075, { color: "#ffffff", finish: soft }), { at: [0, 0.1, 0] }).scale.x.write(b.build.pelvis[0] + 0.005, 0);
    const band = b.torso.children[b.torso.children.length - 1]!;
    band.scale.y.write(0.2, 0); band.scale.z.write(b.build.pelvis[1] + 0.005, 0);
  },
} satisfies Record<string, Dress>;

export const extras = {
  none() {},
  /** めがね */
  glasses({ head }) {
    const frame = { color: "#23263a", finish: gloss };
    pair((side) => {
      head.part(ring(0.052, 0.0075, frame), { at: [side * 0.076, -0.004, 0.208], turn: [90, side * 12, 0] });
      head.part(capsule(0.0065, 0.2, frame), { at: [side * 0.178, 0.004, 0.105], turn: [90, side * -22, 0] });
    });
    head.part(capsule(0.007, 0.055, frame), { at: [0, 0.004, 0.216], turn: [0, 0, 90] });
  },
  /** キャップ */
  cap({ head }, color) {
    const look = { color, finish: soft };
    head.part(oval([0.228, 0.19, 0.24], look), { at: [0, 0.115, -0.022], turn: [-6, 0, 0] });
    head.part(oval([0.15, 0.016, 0.125], look), { at: [0, 0.128, 0.225], turn: [12, 0, 0] });
    head.part(sphere(0.02, look), { at: [0, 0.305, -0.03] });
  },
  /** ヘアバンド */
  headband({ head }, color) {
    const band = head.part(ring(1, 0.1, { color, finish: soft }), { at: [0, 0.1, -0.022], turn: [-8, 0, 0] });
    band.scale.x.write(0.21, 0); band.scale.y.write(0.26, 0); band.scale.z.write(0.212, 0);
  },
  /** ひげ */
  beard({ head }, _color, hair) {
    head.part(oval([0.162, 0.076, 0.145], { color: hair, finish: soft }), { at: [0, -0.156, 0.048] });
    pair((side) => head.part(oval([0.04, 0.014, 0.018], { color: hair, finish: soft }), { at: [side * 0.032, -0.082, 0.196], turn: [0, side * 12, side * -14] }));
  },
  /** ヘッドホン */
  headphones({ head }, color) {
    head.part(ring(0.232, 0.017, { color: "#2b2e45", finish: gloss, arc: 180 }), { at: [0, 0.01, -0.02], turn: [-90, 0, 0] });
    pair((side) => {
      head.part(cylinder(0.07, 0.055, { color, finish: gloss }), { at: [side * 0.222, -0.005, -0.02], turn: [0, 0, 90] });
      head.part(cylinder(0.046, 0.07, { color: "#c3cadb", finish: metal }), { at: [side * 0.226, -0.005, -0.02], turn: [0, 0, 90] });
    });
  },
} satisfies Record<string, (body: Body, color: string, hair: string) => void>;

const skins = ["#ffe0c7", "#f8cba6", "#e8ae83", "#c98a5e", "#99623f", "#6b432d"];
const hairColors = ["#2b2430", "#4a3026", "#7d4b2a", "#c98a3c", "#ecc76a", "#b5472f", "#8d8f9c", "#5a6fd6"];
const outfitColors = ["#ff5a4a", "#ff9a2b", "#ffcf33", "#37b98b", "#2f9fe0", "#4a5be0", "#9a5be0", "#ff7fa8", "#f2f3f7"];

/** 選べるものの一覧。確認画面はこれを並べるだけで作れる */
export const personParts = {
  build: Object.keys(builds) as (keyof typeof builds)[],
  hair: Object.keys(hairs) as (keyof typeof hairs)[],
  outfit: Object.keys(outfits) as (keyof typeof outfits)[],
  extra: Object.keys(extras) as (keyof typeof extras)[],
  skin: skins, hairColor: hairColors, outfitColor: outfitColors,
};

export interface PersonLook {
  build: keyof typeof builds;
  hair: keyof typeof hairs;
  outfit: keyof typeof outfits;
  extra: keyof typeof extras;
  skin: string; hairColor: string; outfitColor: string;
}
export interface PersonOptions extends Partial<PersonLook>, Pick<CharacterOptions, "energy"> {
  /** 好きな文字列。利用者のIDなどを渡すと、決めなかった見た目がここから決まる。同じ文字列なら、いつも同じ人 */
  seed?: string;
}

const standard: PersonLook = { build: "regular", hair: "short", outfit: "tee", extra: "none", skin: skins[1]!, hairColor: hairColors[1]!, outfitColor: outfitColors[4]! };

/** 決めた項目はそのまま、決めなかった項目は seed から選ぶ */
export function personLook({ seed, energy: _, ...chosen }: PersonOptions = {}): PersonLook {
  const look: Record<string, string> = { ...standard };
  if (seed !== undefined) for (const [key, list] of Object.entries(personParts)) look[key] = list[hash(`${seed}/${key}`) % list.length]!;
  for (const [key, value] of Object.entries(chosen)) if (value !== undefined) look[key] = value;
  return look as unknown as PersonLook;
}

/** 肌の色から、ほおの色を作る */
export function blush(skin: string): string {
  const [r, g, b] = [1, 3, 5].map((i) => parseInt(skin.slice(i, i + 2), 16)) as [number, number, number];
  return "#" + [r * 0.75 + 62, g * 0.72 + 14, b * 0.74 + 18].map((n) => Math.round(Math.min(255, n)).toString(16).padStart(2, "0")).join("");
}
