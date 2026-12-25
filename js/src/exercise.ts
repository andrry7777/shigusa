// shigusa: 種目のデータの形と、その検査。サーバーなどから届いた JSON の間違いを、動かす前に見つける
/** 使える関節の名前。角度は、まっすぐ立った姿勢を0度とする。 */
export const jointNames = [
  "neck", "neckTwist", "waist", "waistTwist", "waistSide", "shoulders", "shouldersOpen", "shouldersTwist", "elbows", "wrists", "hips", "hipsOpen", "knees", "ankles",
] as const;
const fixes = ["feet", "left foot", "right foot", "hands", "hips", "hands and feet"] as const;

export type JointName = (typeof jointNames)[number];
interface Angles {
  /** 首を前に倒す。 */ neck?: number;
  /** 顔を本人の左へ向ける。 */ neckTwist?: number;
  /** 腰から上を前に倒す。 */ waist?: number;
  /** 腰から上を本人の左へひねる。 */ waistTwist?: number;
  /** 腰から上を本人の右へ倒す。 */ waistSide?: number;
  /** 腕を前に上げる。180 で真上。 */ shoulders?: number;
  /** 腕を横に開く。90 で水平、180 で真上。 */ shouldersOpen?: number;
  /** 腕全体を、縦の軸のまわりに外へ回す。下げた腕でひじを曲げていれば手が外を向き、横に開いた腕なら後ろへ動く。 */ shouldersTwist?: number;
  /** ひじを曲げる。 */ elbows?: number;
  /** 手を、手のひらの側へ曲げる。 */ wrists?: number;
  /** ももを前に上げる。 */ hips?: number;
  /** ももを横に開く。足を固定する種目では、start に書いた値だけが足の幅になる。 */ hipsOpen?: number;
  /** ひざを曲げる。 */ knees?: number;
  /** つま先を上げる(足が床にあれば、すねを前に倒す)。 */ ankles?: number;
}
/** 姿勢。関節の角度(度)を書く。left と right を使うと左右で変えられる。 */
export interface Pose extends Angles {
  left?: Angles; right?: Angles;
  /** 体の傾き。0 で立ち、-90 であおむけ、90 でうつぶせ。fix が hands か hips の種目だけで使う。 */ lean?: number;
}
/** 動かさない場所。 */
export type Fix = (typeof fixes)[number];
/** 種目。ただのデータなので、JSON で保存して React と Flutter で同じものを使える。 */
export interface Exercise {
  /** 動かさない場所。省略すると足。 */ fix?: Fix;
  /** 構えの姿勢。 */ start?: Pose;
  /** 1回分の動き。seconds 秒かけて pose の姿勢になる。pose を省くと、その秒数だけ止まる。書かなかった関節は start の角度に戻る。 */
  steps: readonly { seconds: number; pose?: Pose | "start" }[];
  /** 手か腰を固定する高さ。 */ height?: number;
  /** 見せる向き(度)。90 で真横。 */ turn?: number;
}
export interface PlayOptions {
  /** 回数。Infinity にすると、止めるまで続く。 */ times?: number;
  /** 速さの倍率。 */ speed?: number;
  /** 1回終わるたびに、何回目かを知らせる。 */ onRep?: (count: number) => void;
  /** 段階が始まるたびに、steps の何番目か(0 から)と、何回目か(1 から)を知らせる。 */ onStep?: (step: number, rep: number) => void;
}

const show = (value: unknown) => JSON.stringify(value) ?? String(value);
const isObject = (value: unknown): value is Record<string, unknown> => typeof value === "object" && value !== null && !Array.isArray(value);
const fail = (message: string): never => { throw new Error(message); };
const checkNumber = (value: unknown, where: string) => {
  if (typeof value !== "number" || !Number.isFinite(value)) fail(`${where} は数で書いてください(受け取った値: ${show(value)})。`);
};
/** 大文字、単数形などの書き間違いを見つける。知らない項目でも、似た名前がなければアプリのデータとして許す。 */
function checkKeys(value: Record<string, unknown>, known: readonly string[], where: string) {
  const plain = (key: string) => key.toLowerCase().replace(/(ed|s)$/, "");
  for (const key of Object.keys(value)) {
    const near = known.includes(key) ? undefined : known.find((k) => plain(k) === plain(key));
    if (near) fail(`${where}「${key}」は「${near}」の書き間違いではありませんか。`);
  }
}
/** @internal 姿勢を確かめる。 */
export function checkPose(pose: unknown, where: string, side = false): void {
  if (!isObject(pose)) return fail(`${where} は { "knees": 90 } のような形で書いてください(受け取った値: ${show(pose)})。`);
  for (const [key, value] of Object.entries(pose)) {
    if (value === undefined || value === null) continue;
    if (!side && (key === "left" || key === "right")) checkPose(value, `${where}.${key}`, true);
    else if ((jointNames as readonly string[]).includes(key) || (!side && key === "lean")) checkNumber(value, `${where}.${key}`);
    else fail(`${where} の「${key}」という関節はありません。使える名前: ${jointNames.join(", ")}`);
  }
}
/** @internal 種目を確かめる。 */
export function checkExercise(data: unknown): asserts data is Exercise {
  if (!isObject(data)) return fail(`種目は { "steps": [...] } のような形で書いてください(受け取った値: ${show(data)})。`);
  checkKeys(data, ["fix", "start", "steps", "height", "turn"], "種目の");
  const { fix, start, steps, height, turn } = data;
  if (fix != null && !(fixes as readonly unknown[]).includes(fix)) fail(`fix に ${show(fix)} は使えません。使える値: ${fixes.join(", ")}`);
  if (height != null) checkNumber(height, "height");
  if (turn != null) checkNumber(turn, "turn");
  const poses: [string, unknown][] = start == null ? [] : [["start", start]];
  if (!Array.isArray(steps) || steps.length === 0) return fail(`steps に、1回分の動きを1つ以上書いてください(受け取った値: ${show(steps)})。`);
  steps.forEach((step: unknown, i) => {
    const where = `steps[${i}]`;
    if (!isObject(step)) return fail(`${where} は { "seconds": 1, "pose": {...} } のような形で書いてください(受け取った値: ${show(step)})。`);
    checkKeys(step, ["seconds", "pose"], `${where} の`);
    checkNumber(step.seconds, `${where}.seconds`);
    if ((step.seconds as number) < 0) fail(`${where}.seconds は 0 以上で書いてください(受け取った値: ${show(step.seconds)})。`);
    if (step.pose != null && step.pose !== "start") poses.push([`${where}.pose`, step.pose]);
  });
  for (const [where, pose] of poses) {
    checkPose(pose, where);
    if ((pose as Pose).lean && fix !== "hands" && fix !== "hips") fail(`${where}.lean は、fix が hands か hips のときだけ使えます。足を固定した種目の体の傾きは、hips、knees、ankles から決まります。`);
  }
}
/** JSON から読んだ値を確かめて、種目として返す。間違いがあれば、場所と直し方を書いたエラーになる。 */
export function parseExercise(data: unknown): Exercise {
  checkExercise(data);
  return data;
}
