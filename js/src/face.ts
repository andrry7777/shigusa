// shigusa: 表情。目と口の形を何種類か重ねておき、見せるものを切り替える
import { capsule, ease, Finish, oval, ring, sequence, sphere, together, type Motion, type Part, type Surface, type Timing } from "./core.ts";

/** 左右で対になる部品を作る。-1 は x が負の側。 */
export const pair = <T>(make: (side: -1 | 1) => T): [T, T] => [make(-1), make(1)];

// ---------------------------------------------------------------- 表情

export type Expression = "calm" | "happy" | "gentle" | "sad" | "closed" | "surprised";

type EyeLook = "open" | "smile" | "shut";
type MouthLook = "smile" | "laugh" | "frown" | "oh";

const looks: Record<Expression, { eyes: EyeLook; mouth: MouthLook; brows?: true }> = {
  calm: { eyes: "open", mouth: "smile" },
  happy: { eyes: "smile", mouth: "laugh" },
  gentle: { eyes: "smile", mouth: "smile" },
  sad: { eyes: "open", mouth: "frown", brows: true },
  closed: { eyes: "shut", mouth: "smile" },
  surprised: { eyes: "open", mouth: "oh" },
};

export interface FaceOptions {
  /** 目の位置 [中心からの幅, 高さ, 奥行き] */
  eyes: [number, number, number];
  /** 口の位置 [高さ, 奥行き]。くちばしなどがあって口が要らなければ省く */
  mouth?: [number, number];
  /** 目の大きさ */
  size?: number;
  color?: string;
  /** 画面に映る顔のように光らせる */
  glow?: boolean;
  /** ほおの色。省くと、ほおなし */
  cheeks?: string;
  /** いつも見えるまゆの色。省くと、しょんぼりしたときだけまゆが出る */
  brows?: string;
}

/** 顔。目と口の形を何種類か重ねておき、表情ごとに見せるものを切り替える */
export class Face {
  private items: { part: Part; on: (e: Expression) => boolean }[] = [];
  private lids: Part[] = [];
  private gaze: Part[] = [];
  private brows: Part[] = [];
  private size: number;

  constructor(head: Part, { eyes: [gap, y, z], mouth, size = 0.08, color = "#1f2136", glow = false, cheeks, brows }: FaceOptions) {
    this.size = size;
    const ink: Surface = { color, finish: glow ? Finish.glow : Finish.gloss };
    const line = size * (glow ? 0.26 : 0.24);
    /** 弧。up なら山なり、そうでなければ谷 */
    const arc = (parent: Part, r: number, up: boolean) => {
      parent.part(ring(r, line, { ...ink, arc: 180 }), { turn: [up ? -90 : 90, 0, 0] });
      for (const side of [-1, 1]) parent.part(sphere(line, ink), { at: [side * r, 0, 0] });
    };
    const item = (parent: Part, at: [number, number, number], on: (e: Expression) => boolean, turn?: [number, number, number]) => {
      const part = parent.part(null, { at, turn });
      this.items.push({ part, on });
      return part;
    };

    pair((side) => {
      const socket = head.part(null, { at: [side * gap, y, z], turn: glow ? [0, 0, 0] : [0, side * 14, 0] });
      const open = item(socket, [0, 0, 0], (e) => looks[e].eyes === "open");
      const lid = open.part(null), ball = lid.part(null);
      this.lids.push(lid);
      this.gaze.push(ball);
      ball.part(oval([size * 0.8, size * 1.12, size * (glow ? 0.2 : 0.55)], ink));
      if (!glow) {
        const shine = { color: "#ffffff", finish: Finish.glow };
        ball.part(sphere(size * 0.27, shine), { at: [size * 0.25, size * 0.45, size * 0.42] });
        ball.part(sphere(size * 0.13, shine), { at: [-size * 0.28, -size * 0.4, size * 0.44] });
      }
      arc(item(socket, [0, -size * 0.35, size * 0.1], (e) => looks[e].eyes === "smile"), size * 0.85, true);
      arc(item(socket, [0, size * 0.25, size * 0.1], (e) => looks[e].eyes === "shut"), size * 0.8, false);
      if (brows) {
        const brow = socket.part(null, { at: [0, size * 2.1, 0] });
        brow.part(capsule(line * 1.15, size * 1.9, { color: brows, finish: Finish.soft }), { turn: [0, 0, 90] });
        this.brows.push(brow);
      } else {
        item(socket, [0, size * 2, 0], (e) => !!looks[e].brows, [0, 0, side * -24])
          .part(capsule(line, size * 1.9, ink), { turn: [0, 0, 90] });
      }
      if (cheeks) {
        head.part(oval([size * 1.05, size * 0.62, size * 0.25], { color: cheeks, finish: glow ? Finish.glow : Finish.soft }),
          { at: [side * gap * 1.62, y - size * 1.75, z - size * (glow ? 0 : 0.95)], turn: glow ? [0, 0, 0] : [0, side * 34, 0] });
      }
    });

    if (mouth) {
      const spot = head.part(null, { at: [0, mouth[0], mouth[1]] });
      arc(item(spot, [0, 0, 0], (e) => looks[e].mouth === "smile"), size * 0.55, false);
      arc(item(spot, [0, -size * 0.5, 0], (e) => looks[e].mouth === "frown"), size * 0.55, true);
      const laugh = item(spot, [0, -size * 0.3, 0], (e) => looks[e].mouth === "laugh");
      laugh.part(oval([size * 0.85, size * 0.72, size * 0.3], glow ? ink : { color: "#7a2136", finish: Finish.soft }));
      if (!glow) laugh.part(oval([size * 0.5, size * 0.32, size * 0.2], { color: "#ff7d8f", finish: Finish.soft }), { at: [0, -size * 0.3, size * 0.16] });
      item(spot, [0, -size * 0.2, 0], (e) => looks[e].mouth === "oh")
        .part(oval([size * 0.4, size * 0.52, size * 0.25], glow ? ink : { color: "#7a2136", finish: Finish.soft }));
    }
    for (const { part, on } of this.items) if (!on("calm")) for (const axis of ["x", "y", "z"] as const) part.scale[axis].set(0);
  }

  /** 表情を変える */
  show(expression: Expression, timing: Timing = ease(0.09)): Motion {
    const tilt = looks[expression].brows ? 20 : 0, lift = this.size * (expression === "surprised" ? 0.5 : expression === "happy" ? 0.25 : 0);
    return together(
      ...this.items.map(({ part, on }) => part.scale.to({ all: on(expression) ? 1 : 0 }, timing)),
      ...this.brows.map((brow, i) => together(brow.rotation.to({ z: i ? -tilt : tilt }, timing), brow.position.to({ y: lift }, timing))),
    );
  }
  blink(): Motion {
    return sequence(
      together(...this.lids.map((lid) => lid.scale.to({ y: 0.08 }, ease(0.06)))),
      together(...this.lids.map((lid) => lid.scale.to({ y: 1 }, ease(0.1)))),
    );
  }
  /** 目を向ける。x は右、y は上。1 が目の大きさ1つ分 */
  look(x: number, y: number): Motion {
    return together(...this.gaze.map((ball) => ball.position.to({ x: x * this.size, y: y * this.size }, ease(0.12))));
  }
}
