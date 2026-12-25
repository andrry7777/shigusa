import { box, capsule, ease, easeIn, easeInOut, Finish, Model, repeat, sequence, sphere, spring, together } from "../../src/core.ts";

const bouncy = spring({ duration: 0.5, bounce: 0.4 });

export class RobotModel extends Model {
  // 形: 部品を作って、親にくっつける
  readonly body = this.part(box([1, 1.2, 0.7], { round: 0.15, color: "#4f7cff", finish: Finish.gloss }), { at: [0, 0.6, 0] });
  readonly head = this.body.part(sphere(0.4, { color: "#ffd166", finish: Finish.metal }), { at: [0, 1, 0] });
  readonly arm = this.body.part(capsule(0.12, 0.8, { color: "#ef476f" }), {
    at: [0.65, 0.1, 0],
    pivot: [0, 0.3, 0], // 肩を中心に回る
  });

  // 状態: たまに変わるもの
  readonly greeting = this.state(false);

  // 動き: メソッドで書く
  idle() {
    return repeat(() => sequence(
      this.body.position.to({ y: 0.08 }, ease(1, easeInOut)),
      this.body.position.to({ y: 0 }, ease(1, easeInOut)),
    ));
  }

  greet() {
    this.greeting.set(true);
    return sequence(
      together(this.arm.rotation.to({ z: 150 }, bouncy), this.head.rotation.to({ z: -12 })),
      this.arm.rotation.to({ z: 120 }, ease(0.15)),
      this.arm.rotation.to({ z: 150 }, ease(0.15)),
    );
  }

  // 縮んでから跳ねる
  jump() {
    const { position, scale } = this.root;
    return sequence(
      scale.to({ x: 1.15, y: 0.8, z: 1.15 }, ease(0.15)),
      together(scale.to({ all: 1 }, bouncy), position.to({ y: 0.6 }, ease(0.25))),
      position.to({ y: 0 }, ease(0.25, easeIn)),
    );
  }

  rest() {
    this.greeting.set(false);
    return together(this.arm.rotation.to({ z: 0 }), this.head.rotation.to({ z: 0 }));
  }
}
