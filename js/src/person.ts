// shigusa: 人型のキャラクター。髪、服、顔を組み合わせる。部品は looks.ts にある
import { Finish, oval } from "./core.ts";
import { Face } from "./face.ts";
import { Humanoid } from "./humanoid.ts";
import { blush, builds, extras, figure, hairs, hand, outfits, personLook, shoe, skull, type Body, type PersonLook, type PersonOptions } from "./looks.ts";

export type { Exercise, Fix, JointName, PlayOptions, Pose } from "./exercise.ts";
export { personLook, personParts, type PersonLook, type PersonOptions } from "./looks.ts";

export class Person extends Humanoid {
  /** 実際に使われた見た目。 */ readonly look: PersonLook;
  override readonly face: Face;

  constructor(options: PersonOptions = {}) {
    const look = personLook(options), build = builds[look.build], skin = { color: look.skin, finish: Finish.soft };
    super({ ankle: 0.09, thigh: build.thigh, shin: build.shin, upper: 0.27, fore: 0.235, hip: build.hip, wide: build.shoulder, waist: 0.2, shoulder: 0.225, neck: 0.36, head: [0, 0.025, 0.018], toe: 0.222, palm: 0.07 }, options);
    this.look = look;
    const { body, chest, arms, hands, feet } = this, head = this.head.part(oval(skull, skin), { at: [0, 0.2, 0] });
    // 関節に部品を付けるだけなので、何を選んでも動きは変わらない
    const parts: Body = { build, torso: body, hips: body, chest, head, arms, elbows: hands.map((h) => h.lower), thighs: feet.map((f) => f.upper), shins: feet.map((f) => f.lower) };
    figure(parts, skin);
    hands.forEach((h, i) => hand(h.end, i ? -1 : 1, skin));
    feet.forEach((f, i) => shoe(f.end, i ? -1 : 1, look.outfitColor));
    this.face = new Face(head, { eyes: [0.078, 0, 0.188], mouth: [-0.108, 0.186], size: 0.035, color: "#2a2230", cheeks: blush(look.skin), brows: look.hairColor });
    outfits[look.outfit](parts, look.outfitColor);
    hairs[look.hair](parts, look.hairColor);
    (extras[look.extra] as (body: Body, color: string, hair: string) => void)(parts, look.outfitColor, look.hairColor);
  }
}
