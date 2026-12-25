// loft（高さごとのだ円をつないだ形）の点と面を計算する。描画ライブラリに依存しない
import type { Bump, Muscle, Section } from "./core.ts";

/** 点の位置と法線（どちらも x, y, z の並び）、三角形の頂点番号。すべて数の配列なので、言語が違っても比べられる。 */
export interface Mesh { points: number[]; normals: number[]; faces: number[] }

/** 断面の間を、なめらかな曲線（Catmull-Rom）で補う。 */
function smooth(sections: readonly Section[], steps: number): number[][] {
  const at = (i: number, k: number) => sections[Math.min(sections.length - 1, Math.max(0, i))]![k] ?? 0, rows: number[][] = [];
  for (let i = 0; i < sections.length - 1; i++) for (let j = 0; j < steps; j++) {
    const t = j / steps;
    rows.push([0, 1, 2, 3, 4].map((k) => {
      const [a, b, c, d] = [at(i - 1, k), at(i, k), at(i + 1, k), at(i + 2, k)] as const;
      const n = b + 0.5 * t * (c - a + t * (2 * a - 5 * b + 4 * c - d + t * (3 * (b - c) + d - a)));
      return k === 1 || k === 2 ? Math.max(0, n) : n;
    }));
  }
  rows.push([0, 1, 2, 3, 4].map((k) => at(sections.length - 1, k)));
  return rows;
}

/** 筋肉の盛り上がりの量。a はまわりの向き(ラジアン)。 */
export function swell(muscles: readonly Muscle[], a: number, y: number): number {
  let high = 0, low = 0;
  for (const { at, size, push, soft = 1.5 } of muscles) {
    const v = (y - at[1]) / size[1], turn = (a * 180) / Math.PI - at[0], u = (turn - 360 * Math.round(turn / 360)) / size[0], d = u * u + v * v;
    if (d >= 1) continue;
    const n = push * (1 - d) ** soft;
    if (n > 0) high = Math.max(high, n); else low += n;
  }
  return high + low;
}

export function loftMesh(sections: readonly Section[], square = 2, bumps: readonly Bump[] = [], muscles: readonly Muscle[] = []): Mesh {
  const around = muscles.length ? 96 : 48, steps = muscles.length ? 12 : bumps.length ? 9 : 5;
  const rows = smooth(sections, steps), points: number[] = [], faces: number[] = [];
  const bend = (n: number) => Math.sign(n) * Math.abs(n) ** (2 / square);
  for (const [y, x, z, shift, side] of rows as [number, number, number, number, number][]) for (let i = 0; i < around; i++) {
    const a = (i / around) * 2 * Math.PI;
    const px = side + x * bend(Math.sin(a)), front = Math.cos(a);
    let pz = shift + z * bend(front);
    for (const [bx, by, wide, tall, push] of bumps) {
      const d = ((px - bx) / wide) ** 2 + ((y - by) / tall) ** 2, facing = Math.min(1, Math.max(0, front * Math.sign(push) * 2.5));
      if (d < 1) pz += push * (1 - d) ** 2 * facing;
    }
    if (!muscles.length || x * z < 1e-9) { points.push(px, y, pz); continue; }
    const r = Math.hypot(px - side, pz - shift), k = 1 + swell(muscles, Math.atan2(px - side, pz - shift), y) / r;
    points.push(side + (px - side) * k, y, shift + (pz - shift) * k);
  }
  // 断面は下から上、または上から下に並ぶ。どちらでも外側が表になるようにする
  const up = sections[sections.length - 1]![0] > sections[0]![0], face = (a: number, b: number, c: number) => (up ? faces.push(a, b, c) : faces.push(a, c, b));
  for (let r = 0; r < rows.length - 1; r++) for (let i = 0; i < around; i++) {
    const a = r * around + i, b = r * around + ((i + 1) % around);
    face(a, b, a + around); face(b, b + around, a + around);
  }
  // 端が開いているときは、平らにふさぐ
  for (const r of [0, rows.length - 1]) {
    const [y, x, z, shift, side] = rows[r] as [number, number, number, number, number];
    if (x * z < 1e-9) continue;
    const start = points.length / 3;
    points.push(side, y, shift);
    for (let i = 0; i < around; i++) points.push(...points.slice((r * around + i) * 3, (r * around + i) * 3 + 3));
    for (let i = 0; i < around; i++) { const a = start + 1 + i, b = start + 1 + ((i + 1) % around); r ? face(start, a, b) : face(start, b, a); }
  }
  return { points, normals: normalsOf(points, faces, around, rows.length), faces };
}

/** 面の向きを、面積に応じて足し合わせて、点ごとの法線にする。 */
function normalsOf(points: number[], faces: number[], around: number, rows: number): number[] {
  const out = points.map(() => 0), p = (i: number, k: number) => points[i * 3 + k]!;
  for (let f = 0; f < faces.length; f += 3) {
    const [a, b, c] = [faces[f]!, faces[f + 1]!, faces[f + 2]!], u = [0, 1, 2].map((k) => p(b, k) - p(a, k)), v = [0, 1, 2].map((k) => p(c, k) - p(a, k));
    const n = [u[1]! * v[2]! - u[2]! * v[1]!, u[2]! * v[0]! - u[0]! * v[2]!, u[0]! * v[1]! - u[1]! * v[0]!];
    for (const i of [a, b, c]) for (let k = 0; k < 3; k++) out[i * 3 + k]! += n[k]!;
  }
  // 1点にすぼまった端は、同じ場所に重なる点の法線をそろえる
  for (const r of [0, rows - 1]) {
    const from = r * around;
    if ([0, 1, 2].some((k) => Math.abs(p(from, k) - p(from + 1, k)) > 1e-12)) continue;
    const sum = [0, 1, 2].map((k) => { let n = 0; for (let i = 0; i < around; i++) n += out[(from + i) * 3 + k]!; return n; });
    for (let i = 0; i < around; i++) for (let k = 0; k < 3; k++) out[(from + i) * 3 + k] = sum[k]!;
  }
  for (let i = 0; i < out.length; i += 3) {
    const n = Math.hypot(out[i]!, out[i + 1]!, out[i + 2]!) || 1;
    for (let k = 0; k < 3; k++) out[i + k]! /= n;
  }
  return out;
}
