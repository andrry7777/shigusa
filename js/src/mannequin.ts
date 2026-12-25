// shigusa: 顔のないマネキン。実際の人に近い頭身で、関節の曲がりと体の輪郭が読み取れる
//
//   const guide = new Mannequin({ seed: "user-1024" });             // 文字列から見た目が決まる
//   const guide = new Mannequin({ seed: "user-1024", palette: "blackOrange" }); // 色の組をそろえる
//   const guide = new Mannequin({ build: "strongMan", color: "#..." }); // 決めたい所だけ選ぶ
import { capsule, Finish, loft, oval, sphere, type Part, type Bump, type Section, type Surface } from "./core.ts";
import { Humanoid } from "./humanoid.ts";
import { hash } from "./hash.ts";

export type { Exercise, Fix, JointName, PlayOptions, Pose } from "./exercise.ts";

/** 体つき。長さは骨組み、残りは太さの倍率。 */
interface Shape {
  /** 肩と股関節の、中心からの幅。 */ wide: number; hip: number;
  /** 胸、腰のくびれ、骨盤、腕、脚の太さ。 */ chest: number; waist: number; pelvis: number; arm: number; leg: number;
  /** 腹の前への張り出し。 */ belly: number;
  /** 胸のふくらみ [横の位置, 高さ, 横の広がり, 縦の広がり, 前への量]。 */ bust: Bump;
}
const builds = {
  /** 男性の標準的な体つき */ man: { wide: 0.215, hip: 0.098, chest: 1, waist: 1, pelvis: 1, arm: 1, leg: 1, belly: 0, bust: [0.082, 0.245, 0.1, 0.095, 0.022] },
  /** 女性の標準的な体つき */ woman: { wide: 0.185, hip: 0.1, chest: 0.87, waist: 0.87, pelvis: 1.03, arm: 0.8, leg: 0.97, belly: 0, bust: [0.07, 0.205, 0.092, 0.115, 0.036] },
  /** 細身の男性 */ slimMan: { wide: 0.203, hip: 0.094, chest: 0.89, waist: 0.88, pelvis: 0.92, arm: 0.82, leg: 0.87, belly: 0, bust: [0.076, 0.245, 0.09, 0.09, 0.014] },
  /** 細身の女性 */ slimWoman: { wide: 0.177, hip: 0.095, chest: 0.8, waist: 0.78, pelvis: 0.93, arm: 0.7, leg: 0.85, belly: 0, bust: [0.064, 0.205, 0.084, 0.105, 0.028] },
  /** 筋肉質の男性 */ strongMan: { wide: 0.238, hip: 0.1, chest: 1.16, waist: 1.03, pelvis: 1.03, arm: 1.3, leg: 1.15, belly: 0, bust: [0.094, 0.25, 0.115, 0.1, 0.038] },
  /** 筋肉質の女性 */ strongWoman: { wide: 0.2, hip: 0.101, chest: 0.97, waist: 0.9, pelvis: 1.06, arm: 0.98, leg: 1.09, belly: 0, bust: [0.074, 0.21, 0.095, 0.115, 0.035] },
  /** ふくよかな男性 */ largeMan: { wide: 0.23, hip: 0.106, chest: 1.17, waist: 1.36, pelvis: 1.18, arm: 1.2, leg: 1.18, belly: 0.05, bust: [0.09, 0.225, 0.115, 0.1, 0.045] },
  /** ふくよかな女性 */ largeWoman: { wide: 0.2, hip: 0.112, chest: 1.05, waist: 1.24, pelvis: 1.24, arm: 1.08, leg: 1.2, belly: 0.03, bust: [0.084, 0.195, 0.115, 0.13, 0.05] },
} satisfies Record<string, Shape>;

const finishes = { matte: Finish.soft, gloss: Finish.gloss, metal: Finish.metal };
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
  /** 関節の色。"same" なら体の色を少し濃くした色。 */ joint: string;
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
const head: Section[] = [[-0.062, 0, 0, 0.062], [-0.056, 0.024, 0.024, 0.062], [-0.035, 0.044, 0.05, 0.048], [0, 0.064, 0.084, 0.026], [0.05, 0.079, 0.102, 0.016], [0.1, 0.086, 0.11, 0.01], [0.148, 0.083, 0.106, 0.004], [0.185, 0.063, 0.081, 0], [0.204, 0.034, 0.044, -0.002], [0.21, 0, 0, -0.002]];
const neck: Section[] = [[-0.1, 0.09, 0.07, -0.02], [-0.05, 0.068, 0.064, -0.012], [0, 0.057, 0.06, -0.004], [0.05, 0.053, 0.057, 0.003], [0.12, 0.053, 0.055, 0.008]];
const pelvis: Section[] = [[-0.115, 0, 0, 0], [-0.105, 0.05, 0.06, 0], [-0.07, 0.13, 0.1, 0], [-0.015, 0.176, 0.12, 0], [0.04, 0.181, 0.122, 0.002], [0.1, 0.167, 0.114, 0.006], [0.155, 0.15, 0.102, 0.009], [0.183, 0.128, 0.084, 0.01], [0.19, 0, 0, 0.01]];
const belly: Section[] = [[0.07, 0.13, 0.085, 0.006], [0.14, 0.142, 0.098, 0.01], [0.2, 0.139, 0.096, 0.012], [0.26, 0.142, 0.098, 0.012], [0.33, 0.13, 0.085, 0.01]];
const chest: Section[] = [[-0.012, 0, 0, 0.01], [-0.006, 0.125, 0.08, 0.01], [0.025, 0.149, 0.105, 0.012], [0.1, 0.167, 0.12, 0.012], [0.18, 0.184, 0.13, 0.008], [0.26, 0.193, 0.127, -0.002], [0.32, 0.19, 0.114, -0.01], [0.365, 0.165, 0.095, -0.016], [0.4, 0.125, 0.079, -0.018], [0.43, 0.084, 0.066, -0.016], [0.455, 0.058, 0.056, -0.012], [0.465, 0, 0, -0.012]];
const upperArm: Section[] = [[0.056, 0, 0, 0], [0.05, 0.026, 0.032, 0], [0.025, 0.051, 0.059, 0], [-0.02, 0.065, 0.071, 0], [-0.084, 0.06, 0.067, 0.002], [-0.158, 0.051, 0.061, 0.006], [-0.232, 0.045, 0.053, 0.004], [-0.288, 0.041, 0.045, 0], [-0.311, 0.034, 0.036, 0], [-0.318, 0, 0, 0]];
const foreArm: Section[] = [[-0.026, 0, 0, 0], [-0.032, 0.034, 0.034, 0], [-0.06, 0.046, 0.047, 0], [-0.1, 0.046, 0.046, 0], [-0.17, 0.037, 0.036, 0], [-0.24, 0.028, 0.027, 0], [-0.275, 0.024, 0.026, 0], [-0.284, 0, 0, 0]];
const thigh: Section[] = [[0.075, 0, 0, 0], [0.06, 0.05, 0.055, 0], [0.01, 0.086, 0.094, 0], [-0.07, 0.091, 0.1, 0.002], [-0.17, 0.083, 0.095, 0.008], [-0.28, 0.07, 0.081, 0.008], [-0.37, 0.059, 0.066, 0.004], [-0.42, 0.052, 0.057, 0.002], [-0.435, 0.042, 0.046, 0], [-0.44, 0, 0, 0]];
const shin: Section[] = [[-0.03, 0, 0, 0], [-0.036, 0.04, 0.044, 0], [-0.07, 0.052, 0.058, -0.006], [-0.14, 0.057, 0.065, -0.014], [-0.22, 0.05, 0.056, -0.012], [-0.32, 0.037, 0.041, -0.004], [-0.41, 0.031, 0.035, 0], [-0.45, 0.029, 0.033, 0], [-0.458, 0, 0, 0]];
/** 足。かかとからつま先へ [前後, 横の半径, 高さの半分, 下へのずれ]。 */
const foot: Section[] = [[-0.08, 0, 0, 0.045], [-0.072, 0.024, 0.028, 0.05], [-0.045, 0.034, 0.038, 0.042], [0.01, 0.036, 0.046, 0.034], [0.07, 0.041, 0.038, 0.042], [0.13, 0.049, 0.025, 0.055], [0.18, 0.048, 0.018, 0.062], [0.208, 0.036, 0.013, 0.066], [0.222, 0, 0, 0.068]];

/** 横と前後の太さを変える。grow は、服のように一回り外側へ広げる長さ。 */
const thick = (sections: readonly Section[], x: number, z = x, grow = 0, front = 0): Section[] =>
  sections.map(([y, a, b, shift = 0]) => [y, a ? a * x + grow : 0, b ? b * z + grow : 0, shift + front]);
/** 高さ low から high までを切り取る。切り口は平らになる。 */
function cut(sections: readonly Section[], low: number, high: number): Section[] {
  const rows = [...sections].sort((a, b) => a[0] - b[0]);
  const at = (y: number): Section => {
    const i = Math.max(1, rows.findIndex((r) => r[0] >= y)), [a, b] = [rows[i - 1]!, rows[i]!], k = (y - a[0]) / (b[0] - a[0]);
    return [y, a[1] + (b[1] - a[1]) * k, a[2] + (b[2] - a[2]) * k, (a[3] ?? 0) + ((b[3] ?? 0) - (a[3] ?? 0)) * k];
  };
  return [at(low), ...rows.filter((r) => r[0] > low + 0.004 && r[0] < high - 0.004), at(high)];
}
/** 胸と肩甲骨のふくらみ。 */
const chestBumps = ({ bust: [x, y, w, h, push], chest: c }: Shape): Bump[] => [1, -1].flatMap((s) => [[s * x, y, w, h, push], [s * 0.088 * c, 0.25, 0.085 * c, 0.13, -0.014 * c]] as Bump[]);
/** おしりのふくらみ。 */
const hipBumps = ({ pelvis: p }: Shape): Bump[] => [1, -1].map((s) => [s * 0.082 * p, -0.035, 0.1 * p, 0.125, -0.052 * p]);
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
    const main: Surface = { color: look.color, finish: finishes[look.finish] };
    const seam: Surface = { color: look.joint === "same" ? darker(look.color, 0.72) : look.joint, finish: finishes[look.finish] };
    const { body, chest: ribs, arms, hands, feet } = this, { arm: k, leg: l } = b;

    // 胴。腰と胸の間の、曲がる所だけ関節の色にする
    body.part(loft(thick(pelvis, b.pelvis), { ...main, square: 2.3, bumps: hipBumps(b) }));
    body.part(loft(thick(belly, b.waist, b.waist, 0, b.belly), { ...seam, square: 2.2 }));
    ribs.part(loft(thick(chest, b.chest), { ...main, square: 2.3, bumps: chestBumps(b) }));
    // 腕を上げたときに、わきが開いて見えないようにする
    for (const s of [1, -1]) ribs.part(sphere(0.052 * Math.sqrt(k), main), { at: [s * b.wide * 0.97, 0.355, 0] });
    this.neck.part(loft(thick(neck, Math.sqrt(k) * (b.chest < 0.95 ? 0.94 : 1)), main));
    this.head.part(loft(head, main));

    // 腕と脚。ひじ、ひざ、手首、足首の球が、曲がる所を示す
    arms.forEach((arm) => arm.part(loft(thick(upperArm, k), main)));
    hands.forEach((h, i) => {
      h.lower.part(sphere(0.0395 * k, seam));
      h.lower.part(loft(thick(foreArm, (k + 1) / 2), main));
      h.end.part(sphere(0.025 * Math.sqrt(k), seam));
      palm(h.end, i ? -1 : 1, main, b.wide < 0.202 ? 0.88 : 1);
    });
    feet.forEach((f) => {
      f.upper.part(loft(thick(thigh, l), main));
      f.lower.part(sphere(0.05 * l, seam));
      f.lower.part(oval([0.034, 0.042, 0.022], seam), { at: [0, 0.002, 0.043 * l] });
      f.lower.part(loft(thick(shin, l), main));
      f.end.part(sphere(0.035 * Math.sqrt(l), seam));
      f.end.part(loft(foot, main), { turn: [90, 0, 0] });
    });
    this.dress(b, { color: look.outfitColor, finish: Finish.soft });
  }

  /** ウェア。体の輪郭を少し外側へ広げた形なので、どの体つきにも合う。 */
  private dress(b: Shape, look: Surface) {
    const { outfit } = this.look;
    if (outfit === "none") return;
    const gap = 0.007, tight = outfit === "leggings", { body, chest: ribs, feet } = this;
    body.part(loft(cut(thick(pelvis, b.pelvis, b.pelvis, gap), -0.112, 0.125), { ...look, square: 2.3, bumps: hipBumps(b) }));
    for (const f of feet) {
      f.upper.part(loft(cut(thick(thigh, b.leg, b.leg, tight ? gap : 0.011), tight ? -0.432 : -0.25, 0.07), look));
      if (tight) { f.lower.part(sphere(0.053 * b.leg + gap, look)); f.lower.part(loft(cut(thick(shin, b.leg, b.leg, gap), -0.38, -0.036), look)); }
    }
    if (outfit !== "set") return;
    ribs.part(loft(cut(thick(chest, b.chest, b.chest, gap), 0.03, 0.4), { ...look, square: 2.3, bumps: chestBumps(b) }));
  }
}

/** 手。side は 1 が左手。手のひらは体の側を向く。 */
function palm(wrist: Part, side: number, look: Surface, size: number) {
  const n = size;
  wrist.part(loft([[-0.012, 0, 0], [-0.018, 0.019 * n, 0.022 * n], [-0.05 * n, 0.018 * n, 0.036 * n], [-0.09 * n, 0.016 * n, 0.041 * n], [-0.108 * n, 0.012 * n, 0.038 * n], [-0.112 * n, 0, 0]], look));
  [0.03, 0.0105, -0.0095, -0.0285].forEach((z, i) => {
    const long = [0.05, 0.056, 0.052, 0.042][i]! * n, base = wrist.part(null, { at: [0, -0.1 * n, z * n], turn: [z * -160, 0, side * -9] });
    base.part(capsule(0.0098 * n, long + 0.018, look), { at: [0, -long / 2, 0] });
    base.part(capsule(0.009 * n, long * 0.85 + 0.018, look), { at: [side * -0.006, -long - long * 0.36, 0], turn: [0, 0, side * -14] });
  });
  const thumb = wrist.part(null, { at: [side * -0.008, -0.035 * n, 0.03 * n], turn: [-38, 0, side * -12] });
  thumb.part(capsule(0.0125 * n, 0.07 * n, look), { at: [0, -0.025 * n, 0] });
  thumb.part(capsule(0.0105 * n, 0.05 * n, look), { at: [0, -0.066 * n, -0.004], turn: [10, 0, 0] });
}
