import { Character } from "../../src/character.ts";
import { cylinder, ease, sequence, sphere, together } from "../../src/core.ts";

// 自分で作るキャラクター: 形を組み、body と head を決めれば、標準の動きがすべて使える
export class Snowman extends Character {
  readonly body = this.part(sphere(0.55, { color: "#ffffff" }), { at: [0, 0.5, 0] });
  override readonly head = this.body.part(sphere(0.38, { color: "#ffffff" }), {
    at: [0, 0.8, 0],
    pivot: [0, -0.38, 0], // 首を中心に回る
  });
  readonly nose = this.head.part(cylinder(0.07, 0.3, { top: 0, color: "#ff8a3d" }), { at: [0, 0, 0.48], turn: [90, 0, 0] });
  readonly hat = this.head.part(cylinder(0.24, 0.36, { color: "#2b3a67" }), { at: [0, 0.48, 0] });

  // 自分だけの動き: 帽子を取って会釈する
  bow() {
    return sequence(
      together(this.hat.position.to({ y: 0.35 }, this.bouncy), this.head.rotation.to({ x: 18 }, ease(0.3))),
      together(this.hat.position.to({ y: 0 }), this.head.rotation.to({ x: 0 })),
    );
  }
}
