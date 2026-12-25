// shigusa: 顔のないマネキン。実際の人に近い頭身で、筋肉の形と関節の曲がりが読み取れる
//
//   const guide = new Mannequin({ seed: "user-1024" });             // 文字列から見た目が決まる
//   const guide = new Mannequin({ seed: "user-1024", palette: "blackOrange" }); // 色の組をそろえる
//   const guide = new Mannequin({ build: "strongMan", color: "#..." }); // 決めたい所だけ選ぶ
import { capsule, Finish, loft, ring, sphere, type Part, type Bump, type Muscle, type Section, type Surface } from "./core.ts";
import { Humanoid } from "./humanoid.ts";
import { hash } from "./hash.ts";

export type { Exercise, Fix, JointName, PlayOptions, Pose } from "./exercise.ts";

/** 体つき。長さは骨組み、残りは太さの倍率。 */
interface Shape {
  /** 肩と股関節の、中心からの幅。 */ wide: number; hip: number;
  /** 胸、腰のくびれ、骨盤、腕、脚の太さ。 */ chest: number; waist: number; pelvis: number; arm: number; leg: number;
  /** 腹の前への張り出し。 */ belly: number;
  /** 筋肉の盛り上がりの強さ。 */ muscle: number;
  /** 胸のふくらみ [横の位置, 高さ, 横の広がり, 縦の広がり, 前への量]。 */ bust?: Bump;
}
const builds = {
  /** 男性の標準的な体つき */ man: { wide: 0.215, hip: 0.098, chest: 1, waist: 1, pelvis: 1, arm: 1, leg: 1, belly: 0, muscle: 1 },
  /** 女性の標準的な体つき */ woman: { wide: 0.185, hip: 0.1, chest: 0.87, waist: 0.87, pelvis: 1.03, arm: 0.8, leg: 0.97, belly: 0, muscle: 0.5, bust: [0.07, 0.205, 0.092, 0.115, 0.036] },
  /** 細身の男性 */ slimMan: { wide: 0.203, hip: 0.094, chest: 0.89, waist: 0.88, pelvis: 0.92, arm: 0.82, leg: 0.87, belly: 0, muscle: 0.75 },
  /** 細身の女性 */ slimWoman: { wide: 0.177, hip: 0.095, chest: 0.8, waist: 0.78, pelvis: 0.93, arm: 0.7, leg: 0.85, belly: 0, muscle: 0.35, bust: [0.064, 0.205, 0.084, 0.105, 0.028] },
  /** 筋肉質の男性 */ strongMan: { wide: 0.238, hip: 0.1, chest: 1.16, waist: 1.03, pelvis: 1.03, arm: 1.3, leg: 1.15, belly: 0, muscle: 1.35 },
  /** 筋肉質の女性 */ strongWoman: { wide: 0.2, hip: 0.101, chest: 0.97, waist: 0.9, pelvis: 1.06, arm: 0.98, leg: 1.09, belly: 0, muscle: 0.85, bust: [0.074, 0.21, 0.095, 0.115, 0.035] },
  /** ふくよかな男性 */ largeMan: { wide: 0.23, hip: 0.106, chest: 1.17, waist: 1.36, pelvis: 1.18, arm: 1.2, leg: 1.18, belly: 0.05, muscle: 0.35, bust: [0.09, 0.225, 0.115, 0.1, 0.045] },
  /** ふくよかな女性 */ largeWoman: { wide: 0.2, hip: 0.112, chest: 1.05, waist: 1.24, pelvis: 1.24, arm: 1.08, leg: 1.2, belly: 0.03, muscle: 0.15, bust: [0.084, 0.195, 0.115, 0.13, 0.05] },
} satisfies Record<string, Shape>;

const finishes = { satin: Finish.satin, matte: Finish.soft, gloss: Finish.gloss, metal: Finish.metal };
const colors = ["#e9e4dc", "#f4f5f8", "#c9ccd4", "#8d939f", "#3a3e4a", "#d8b48f", "#a9764f", "#6b4632", "#b9c7da", "#d9bfc0"];
const accents = ["#ff5a4a", "#ff9a2b", "#2fb58a", "#2f8fe0", "#7a5be0", "#e0568f"];
const outfits = ["none", "shorts", "leggings", "set"] as const;
const outfitColors = ["#23263a", "#2450e6", "#c23b4b", "#1f7a63", "#6a4bc4", "#e07a2f", "#5b6474", "#f2f3f7"];

/** 色の組。seed で決まる色も、この中だけから選ばれる。最初の色が、何も決めなかったときの色になる。 */
export interface MannequinPalette { color: readonly string[]; joint: readonly string[]; outfitColor: readonly string[] }
export const mannequinPalettes = {
  /** 明るい色から濃い色までの、標準の組 */ basic: { color: colors, joint: ["same", ...accents], outfitColor: outfitColors },
  /** 黒い体に、オレンジの関節。暗い画面に合う落ち着いた組 */ blackOrange: {
    color: ["#26272c", "#18191c", "#474950", "#66625d", "#e9e2d8"], joint: ["#ff7a1a", "#ffb04d", "#e65a12"], outfitColor: ["#121316", "#3a3c43", "#f0701c", "#b84a12", "#e9e2d8"],
  },
} satisfies Record<string, MannequinPalette>;

/** 選べるものの一覧。確認画面はこれを並べるだけで作れる。 */
export const mannequinParts = {
  build: Object.keys(builds) as (keyof typeof builds)[], finish: Object.keys(finishes) as (keyof typeof finishes)[],
  color: colors, joint: mannequinPalettes.basic.joint, outfit: [...outfits], outfitColor: outfitColors,
};
export interface MannequinLook {
  build: keyof typeof builds;
  /** 表面の素材。 */ finish: keyof typeof finishes;
  /** 体の色。"#rrggbb" か "#rgb" で書く。 */ color: string;
  /** 関節の輪の色。"same" なら体の色を少し濃くした色。 */ joint: string;
  outfit: (typeof outfits)[number]; outfitColor: string;
}
export interface MannequinOptions extends Partial<MannequinLook> {
  /** 好きな文字列。決めなかった見た目がここから決まる。同じ文字列なら、いつも同じ見た目になる。 */ seed?: string;
  /** 使う色の組。名前か、アプリの色を並べたもの。 */ palette?: keyof typeof mannequinPalettes | Partial<MannequinPalette>;
  energy?: Humanoid["energy"];
}

/** 決めた項目はそのまま、決めなかった項目は seed から選ぶ。 */
export function mannequinLook({ seed, palette = "basic", energy: _, ...chosen }: MannequinOptions = {}): MannequinLook {
  if (typeof palette === "string" && !(palette in mannequinPalettes)) throw new Error(`palette に "${palette}" は使えません。使える値: ${Object.keys(mannequinPalettes).join(", ")}`);
  const lists = { ...mannequinParts, ...(typeof palette === "string" ? mannequinPalettes[palette] : palette) }, look: Record<string, string> = {};
  for (const [key, list] of Object.entries(lists)) look[key] = list[seed === undefined ? 0 : hash(`${seed}/${key}`) % list.length]!;
  for (const [key, value] of Object.entries(chosen)) if (value !== undefined) look[key] = value;
  for (const key of ["build", "finish", "outfit"] as const) if (!(mannequinParts[key] as string[]).includes(look[key]!)) {
    throw new Error(`${key} に "${look[key]}" は使えません。使える値: ${mannequinParts[key].join(", ")}`);
  }
  for (const key of ["color", "joint", "outfitColor"]) if (!(key === "joint" && look[key] === "same") && !/^#(?:[\da-f]{3}|[\da-f]{6})$/i.test(look[key]!)) {
    throw new Error(`${key} の "${look[key]}" は "#ff7a1a" の形で書いてください。`);
  }
  return look as unknown as MannequinLook;
}

// ---- 体の輪郭。[高さ, 横の半径, 前後の半径, 前へのずれ]。高さは関節の位置を 0 とする ----
const head: Section[] = [[-0.07, 0, 0, 0.05], [-0.066, 0.022, 0.026, 0.052], [-0.052, 0.038, 0.047, 0.044], [-0.025, 0.053, 0.069, 0.028], [0.01, 0.063, 0.083, 0.018], [0.05, 0.07, 0.092, 0.012], [0.095, 0.076, 0.099, 0.006], [0.135, 0.074, 0.096, 0.001], [0.17, 0.059, 0.077, -0.003], [0.19, 0.036, 0.046, -0.005], [0.198, 0, 0, -0.006]];
const neck: Section[] = [[-0.07, 0.1, 0.07, -0.022], [-0.04, 0.07, 0.062, -0.016], [0, 0.055, 0.056, -0.006], [0.05, 0.05, 0.053, 0.003], [0.12, 0.05, 0.052, 0.01]];
const pelvis: Section[] = [[-0.115, 0, 0, 0], [-0.106, 0.03, 0.05, 0], [-0.075, 0.075, 0.08, 0], [-0.02, 0.143, 0.105, 0], [0.035, 0.168, 0.113, 0.002], [0.09, 0.154, 0.106, 0.006], [0.135, 0.139, 0.098, 0.009], [0.15, 0.13, 0.09, 0.01], [0.154, 0, 0, 0.01]];
const belly: Section[] = [[0.07, 0.095, 0.06, 0.006], [0.13, 0.124, 0.087, 0.01], [0.2, 0.127, 0.092, 0.012], [0.255, 0.124, 0.088, 0.012], [0.32, 0.1, 0.066, 0.01]];
const chest: Section[] = [[0.0, 0, 0, 0.012], [0.004, 0.118, 0.08, 0.012], [0.03, 0.136, 0.098, 0.012], [0.09, 0.153, 0.109, 0.01], [0.16, 0.17, 0.116, 0.004], [0.235, 0.183, 0.118, -0.004], [0.295, 0.193, 0.114, -0.009], [0.335, 0.206, 0.105, -0.014], [0.362, 0.204, 0.093, -0.018], [0.386, 0.176, 0.083, -0.021], [0.41, 0.134, 0.075, -0.022], [0.435, 0.095, 0.067, -0.02], [0.46, 0.068, 0.06, -0.015], [0.48, 0.05, 0.05, -0.01], [0.485, 0, 0, -0.01]];
const upperArm: Section[] = [[0.042, 0, 0, 0], [0.039, 0.024, 0.028, 0], [0.022, 0.044, 0.049, 0], [-0.01, 0.054, 0.058, 0], [-0.07, 0.05, 0.055, 0.001], [-0.15, 0.044, 0.05, 0.003], [-0.23, 0.039, 0.043, 0.003], [-0.29, 0.036, 0.039, 0], [-0.318, 0.034, 0.037, 0], [-0.322, 0, 0, 0]];
const foreArm: Section[] = [[-0.022, 0, 0, 0], [-0.026, 0.034, 0.036, 0], [-0.07, 0.039, 0.041, 0], [-0.11, 0.038, 0.04, 0], [-0.18, 0.031, 0.032, 0], [-0.24, 0.025, 0.026, 0], [-0.268, 0.023, 0.025, 0], [-0.272, 0, 0, 0]];
const thigh: Section[] = [[0.07, 0, 0, 0], [0.058, 0.045, 0.05, 0], [0.01, 0.078, 0.087, 0], [-0.07, 0.081, 0.091, 0.002], [-0.17, 0.073, 0.084, 0.006], [-0.28, 0.06, 0.07, 0.006], [-0.37, 0.05, 0.057, 0.004], [-0.415, 0.047, 0.052, 0.002], [-0.441, 0.044, 0.049, 0], [-0.445, 0, 0, 0]];
const knee: Section[] = [[0.034, 0, 0, 0.026], [0.031, 0.016, 0.014, 0.027], [0, 0.027, 0.02, 0.031], [-0.034, 0.02, 0.014, 0.029], [-0.038, 0, 0, 0.029]];
const shin: Section[] = [[-0.024, 0, 0, 0], [-0.029, 0.042, 0.046, 0], [-0.07, 0.044, 0.049, -0.003], [-0.14, 0.045, 0.051, -0.008], [-0.22, 0.041, 0.046, -0.008], [-0.32, 0.032, 0.037, -0.004], [-0.4, 0.027, 0.032, 0], [-0.43, 0.027, 0.033, 0], [-0.436, 0, 0, 0]];
/** 足。かかとからつま先へ [前後, 横の半径, 高さの半分, 下へのずれ]。 */
const foot: Section[] = [[-0.075, 0, 0, 0.045], [-0.068, 0.022, 0.03, 0.048], [-0.045, 0.031, 0.042, 0.038], [0.01, 0.034, 0.05, 0.03], [0.07, 0.039, 0.037, 0.043], [0.13, 0.045, 0.024, 0.056], [0.18, 0.042, 0.017, 0.063], [0.208, 0.031, 0.012, 0.067], [0.22, 0, 0, 0.069]];

// ---- 筋肉。muscle(向き, 高さ, まわりの広がり, 縦の広がり, 盛り上がり, 縁のなだらかさ)。腕と脚は左の向きで書く ----
const muscle = (angle: number, y: number, wide: number, tall: number, push: number, soft = 1.5): Muscle => ({ at: [angle, y], size: [wide, tall], push, soft });
const mirror = (list: readonly Muscle[]): Muscle[] => list.map((m) => ({ ...m, at: [-m.at[0], m.at[1]] }));
const both = (...list: Muscle[]): Muscle[] => [...list, ...mirror(list)];
const muscles = {
  head: [muscle(0, 0.03, 40, 0.075, 0.004, 1.6), ...both(/* ほお */ muscle(62, 0.02, 30, 0.04, 0.003, 1.6), /* あご */ muscle(80, -0.03, 42, 0.03, 0.005, 1.4))],
  chest: [
    ...both(
      /* 胸 */ muscle(34, 0.288, 40, 0.074, 0.0145, 0.9), muscle(50, 0.266, 31, 0.058, 0.0165, 0.9),
      /* 背中 */ muscle(100, 0.2, 34, 0.17, 0.02, 1.2), muscle(148, 0.27, 32, 0.12, 0.017, 1.1),
      /* 腹の上とわき */ muscle(20, 0.075, 17, 0.07, 0.009, 0.9), muscle(66, 0.1, 13, 0.035, 0.007), muscle(70, 0.055, 13, 0.035, 0.007),
    ),
    /* 背骨と、胸の真ん中の溝 */ muscle(180, 0.2, 12, 0.24, -0.012, 1.2), muscle(0, 0.25, 8, 0.11, -0.008, 1.2),
  ],
  belly: [...both(muscle(17, 0.176, 17, 0.026, 0.007, 0.9), muscle(75, 0.17, 34, 0.09, 0.008)), muscle(180, 0.2, 13, 0.15, -0.01)],
  pelvis: [...both(muscle(48, 0.075, 14, 0.1, 0.008, 1)), muscle(180, 0, 9, 0.12, -0.012)],
  upperArm: [/* 肩 */ muscle(80, -0.035, 100, 0.105, 0.02, 0.9), /* 腕の前と後ろ */ muscle(8, -0.175, 56, 0.095, 0.014, 1), muscle(172, -0.15, 62, 0.13, 0.014, 1)],
  foreArm: [muscle(50, -0.09, 60, 0.095, 0.01, 1), muscle(-80, -0.1, 60, 0.1, 0.008, 1), muscle(170, -0.11, 40, 0.11, 0.005, 1)],
  thigh: [
    /* 前 */ muscle(12, -0.19, 40, 0.2, 0.012, 1), muscle(75, -0.2, 40, 0.19, 0.012, 1), muscle(-42, -0.33, 38, 0.085, 0.014, 1), muscle(48, -0.335, 26, 0.07, 0.008, 1),
    /* 後ろと内側 */ muscle(165, -0.2, 45, 0.2, 0.012, 1), muscle(-110, -0.08, 50, 0.13, 0.008, 1.2),
  ],
  shin: [/* ふくらはぎ */ muscle(135, -0.14, 52, 0.12, 0.02, 1), muscle(-142, -0.155, 52, 0.125, 0.02, 1), /* すね */ muscle(0, -0.2, 13, 0.2, 0.006, 1.2), muscle(50, -0.16, 34, 0.13, 0.006, 1.1)],
};
type Place = keyof typeof muscles;

/** 横と前後の太さを変える。grow は、服のように一回り外側へ広げる長さ。 */
const thick = (sections: readonly Section[], x: number, z = x, grow = 0, front = 0): Section[] =>
  sections.map(([y, a, b, shift = 0]) => [y, a ? a * x + grow : 0, b ? b * z + grow : 0, shift + front]);
/** 胸の下と骨盤の上を、腰まわりの太さへなめらかにつなぐ。from の高さで腰の太さ、to の高さで k になる。 */
const toWaist = (sections: readonly Section[], b: Shape, k: number, from: number, to: number, grow = 0): Section[] =>
  sections.map(([y, x, z, shift = 0]) => {
    const t = Math.min(1, Math.max(0, (y - from) / (to - from))), n = b.waist + (k - b.waist) * t;
    return [y, x ? x * n + grow : 0, z ? z * n + grow : 0, shift + b.belly * (1 - t)];
  });
const chestOf = (b: Shape, grow = 0) => toWaist(chest, b, b.chest, 0.03, 0.2, grow);
const pelvisOf = (b: Shape, grow = 0) => toWaist(pelvis, b, b.pelvis, 0.135, 0.035, grow);
/** 高さ low から high までを切り取る。切り口は平らになる。 */
function cut(sections: readonly Section[], low: number, high: number): Section[] {
  const rows = [...sections].sort((a, b) => a[0] - b[0]);
  const at = (y: number): Section => {
    const i = Math.max(1, rows.findIndex((r) => r[0] >= y)), [a, b] = [rows[i - 1]!, rows[i]!], k = (y - a[0]) / (b[0] - a[0]);
    return [y, a[1] + (b[1] - a[1]) * k, a[2] + (b[2] - a[2]) * k, (a[3] ?? 0) + ((b[3] ?? 0) - (a[3] ?? 0)) * k];
  };
  return [at(low), ...rows.filter((r) => r[0] > low + 0.004 && r[0] < high - 0.004), at(high)];
}
/** 体つきに合わせた強さの筋肉。side が -1 のときは、右の腕や脚のために左右を入れ替える。 */
function flesh(place: Place, b: Shape, side = 1): Muscle[] {
  const list = muscles[place].map((m) => ({ ...m, push: m.push * (place === "head" ? 1 : b.muscle) }));
  // おしりの丸みは、筋肉の量ではなく骨盤の太さに合わせる
  if (place === "pelvis") list.push(...both(muscle(146, -0.03, 38, 0.105, 0.034 * b.pelvis, 1.1)));
  return side > 0 ? list : mirror(list);
}
/** 胸のふくらみ。 */
const bustOf = ({ bust }: Shape): Bump[] => (bust ? [bust, [-bust[0], bust[1], bust[2], bust[3], bust[4]]] : []);
/** 色を濃くする。#rrggbb と #rgb を受け取る。 */
function darker(color: string, k: number) {
  const digits = color.slice(1), pairs = digits.length === 3 ? [...digits].map((d) => d + d) : digits.match(/../g)!;
  return "#" + pairs.map((pair) => Math.round(parseInt(pair, 16) * k).toString(16).padStart(2, "0")).join("");
}

export class Mannequin extends Humanoid {
  /** 実際に使われた見た目。 */ readonly look: MannequinLook;

  constructor(options: MannequinOptions = {}) {
    const look = mannequinLook(options), b: Shape = builds[look.build];
    // 身長2に対する長さ。腕、脚、幅は日本人の平均に近い割合で、長さはどの体つきでも同じにする
    super({ ankle: 0.08, thigh: 0.47, shin: 0.47, upper: 0.344, fore: 0.294, hip: b.hip, wide: b.wide, waist: 0.2, shoulder: 0.36, neck: 0.46, head: [0, 0.09, 0.012], toe: 0.229, palm: 0.035 }, options);
    this.look = look;
    const main: Surface = { color: look.color, finish: finishes[look.finish] }, core: Surface = { ...main, color: darker(look.color, 0.42) };
    const line: Surface = { ...main, color: look.joint === "same" ? darker(look.color, 0.72) : look.joint };
    const { body, chest: ribs, arms, hands, feet } = this, { arm: k, leg: l } = b, fore = (k + 1) / 2;

    // 胴。腰と胸の間の、曲がる所は暗い色の芯にする
    body.part(loft(pelvisOf(b), { ...main, square: 2.3, muscles: flesh("pelvis", b) }));
    body.part(loft(thick(belly, b.waist, b.waist, 0, b.belly), { ...core, square: 2.2, muscles: flesh("belly", b) }));
    ribs.part(loft(chestOf(b), { ...main, square: 2.3, bumps: bustOf(b), muscles: flesh("chest", b) }));
    // 腕を上げたときに、わきが開いて見えないようにする
    for (const s of [1, -1]) ribs.part(sphere(0.048 * Math.sqrt(k), main), { at: [s * b.wide * 0.95, 0.35, -0.004] });
    this.neck.part(loft(thick(neck, Math.sqrt(k) * (b.chest < 0.95 ? 0.94 : 1)), main));
    this.head.part(loft(head, { ...main, muscles: flesh("head", b) }));

    // 腕と脚。関節は暗い色の芯で、その上の細い輪が、曲がる所を示す
    arms.forEach((arm, i) => arm.part(loft(thick(upperArm, k), { ...main, muscles: flesh("upperArm", b, i ? -1 : 1) })));
    hands.forEach((h, i) => {
      const s = i ? -1 : 1;
      h.upper.part(ring(0.0355 * k, 0.0032, line), { at: [0, -0.321, 0] });
      h.lower.part(sphere(0.0345 * k, core));
      h.lower.part(loft(thick(foreArm, fore), { ...main, muscles: flesh("foreArm", b, s) }));
      h.lower.part(ring(0.0235 * fore, 0.0028, line), { at: [0, -0.272, 0] });
      h.end.part(sphere(0.021 * Math.sqrt(k), core));
      palm(h.end, s, main, b.wide < 0.202 ? 0.88 : 0.95);
    });
    feet.forEach((f, i) => {
      const s = i ? -1 : 1;
      f.upper.part(loft(thick(thigh, l), { ...main, muscles: flesh("thigh", b, s) }));
      f.upper.part(ring(0.0465 * l, 0.0036, line), { at: [0, -0.444, 0] });
      f.lower.part(sphere(0.045 * l, core));
      f.lower.part(loft(thick(knee, l).map(([y, x, z, front]) => [y, x, z, front! * l] as const), main));
      f.lower.part(loft(thick(shin, l), { ...main, muscles: flesh("shin", b, s) }));
      f.lower.part(ring(0.029 * l, 0.003, line), { at: [0, -0.436, 0] });
      f.end.part(sphere(0.029 * Math.sqrt(l), core));
      f.end.part(loft(foot, main), { turn: [90, 0, 0] });
    });
    this.dress(b, { color: look.outfitColor, finish: Finish.soft });
  }

  /** ウェア。体の輪郭を少し外側へ広げた形なので、どの体つきにも合う。 */
  private dress(b: Shape, look: Surface) {
    const { outfit } = this.look;
    if (outfit === "none") return;
    const gap = 0.007, tight = outfit === "leggings", { body, chest: ribs, feet } = this;
    body.part(loft(cut(pelvisOf(b, gap), -0.112, 0.125), { ...look, square: 2.3, muscles: flesh("pelvis", b) }));
    feet.forEach((f, i) => {
      const s = i ? -1 : 1;
      f.upper.part(loft(cut(thick(thigh, b.leg, b.leg, tight ? gap : 0.011), tight ? -0.44 : -0.25, 0.068), { ...look, muscles: flesh("thigh", b, s) }));
      if (tight) { f.lower.part(sphere(0.052 * b.leg + gap, look)); f.lower.part(loft(cut(thick(shin, b.leg, b.leg, gap), -0.38, -0.03), { ...look, muscles: flesh("shin", b, s) })); }
    });
    if (outfit !== "set") return;
    ribs.part(loft(cut(chestOf(b, gap), 0.03, 0.44), { ...look, square: 2.3, bumps: bustOf(b), muscles: flesh("chest", b) }));
  }
}

/** 手。side は 1 が左手。手のひらは体の側を向く。 */
function palm(wrist: Part, side: number, look: Surface, size: number) {
  const n = size;
  wrist.part(loft([[-0.008, 0, 0], [-0.014, 0.017 * n, 0.021 * n], [-0.05 * n, 0.017 * n, 0.035 * n], [-0.09 * n, 0.015 * n, 0.04 * n], [-0.106 * n, 0.011 * n, 0.037 * n], [-0.11 * n, 0, 0]], look));
  // 力を抜いた手。小指に近い指ほど、少し深く曲がる
  [0.03, 0.0105, -0.0095, -0.0285].forEach((z, i) => {
    const long = [0.05, 0.056, 0.052, 0.042][i]! * n, base = wrist.part(null, { at: [0, -0.1 * n, z * n], turn: [z * -160, 0, side * (-9 - i * 3)] });
    base.part(capsule(0.0095 * n, long + 0.018, look), { at: [0, -long / 2, 0] });
    base.part(capsule(0.0085 * n, long * 0.85 + 0.018, look), { at: [side * -0.008, -long - long * 0.36, 0], turn: [0, 0, side * -20] });
  });
  const thumb = wrist.part(null, { at: [side * -0.008, -0.035 * n, 0.03 * n], turn: [-38, 0, side * -12] });
  thumb.part(capsule(0.0125 * n, 0.07 * n, look), { at: [0, -0.025 * n, 0] });
  thumb.part(capsule(0.0105 * n, 0.05 * n, look), { at: [0, -0.066 * n, -0.004], turn: [10, 0, 0] });
}
