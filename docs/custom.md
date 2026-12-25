# 自分のキャラクターと動きを作る

例はReact版（TypeScript）です。Flutter版も、部品と動きの名前は同じです。

## キャラクター

`Character` を継承し、形を作って `body`、`head`、`arms` に割り当てると、`greet` などの標準の動きがそのまま使えます。`head` と `arms` は、なければ省けます。

```ts
import { box, capsule, Character, ease, Finish, oval, repeat, sequence, sphere, spring, together, type Motion, type Part } from "shigusa";

export class Penguin extends Character {
  readonly body: Part;
  override readonly head: Part;
  override readonly arms: readonly Part[];

  constructor() {
    super();
    const navy = { color: "#26324a" };
    this.body = this.part(oval([0.45, 0.6, 0.4], navy), { at: [0, 0.65, 0] });
    this.body.part(oval([0.34, 0.48, 0.3], { color: "#ffffff" }), { at: [0, -0.04, 0.14] });
    this.head = this.body.part(sphere(0.34, navy), { at: [0, 0.8, 0], pivot: [0, -0.3, 0] }); // 首を中心に回る
    this.head.part(box([0.14, 0.08, 0.2], { round: 0.03, color: "#ffa21f" }), { at: [0, -0.04, 0.38] });
    this.arms = [1, -1].map((side) => // 左、右の順
      this.body.part(capsule(0.08, 0.6, { ...navy, finish: Finish.gloss }), { at: [side * 0.48, 0.05, 0], pivot: [0, 0.26, 0] }));
  }

  /** 羽ばたく。 */
  flap(times = 3): Motion {
    const lift = (deg: number) => together(...this.arms.map((arm, i) => arm.rotation.to({ z: i ? -deg : deg }, ease(0.12))));
    return sequence(repeat(() => sequence(lift(100), lift(20)), times), lift(0));
  }
}
```

- 背の高さは約2、足もとは高さ0にそろえます。左は `x` がプラス、正面は `z` がプラスです。
- `at` は親の中心から見た位置、`pivot` は回転の中心です。腕の `pivot` を忘れると、肩ではなく腕の真ん中で回ります。
- `position`、`rotation`（度）、`scale` は、最初に置いた姿勢からの差です。

## 動き

| 書き方 | 意味 |
|---|---|
| `部品.rotation.to({ z: 90 }, 動き方)` | その値まで動かす。`position` と `scale` も同じ |
| `部品.rotation.by({ y: 360 })` | 今の行き先から、さらに動かす |
| `部品.rotation.set({ y: 0 })` | 動かさずに今すぐ変える |
| `ease(秒, easeInOut)`、`spring({ duration, bounce })` | 動き方。省くと `spring()` |
| `sequence(a, b)`、`together(a, b)` | 順番に、同時に |
| `repeat(() => a, 回数)` | くり返す。回数を省くと、止めるまで続く。毎回作り直すので、関数で渡す |
| `wait(秒)`、`run(() => {})` | 待つ、処理を挟む |

- 動きは、作った時点で次のフレームから始まります。`sequence` などに渡したものは、その中で始まります。同じ動きは1回しか使えません。
- 同じ部品の同じ軸を2つの動きが動かすと、あとから始めた動きが勝ちます。負けた側も自分の時間は使うので、続きの順番は早まりません。
- `repeat` は、割り込んだ動きが終わると続きに戻ります。
- 画面に出ている間の動きを変えるには、`idle()` を書き直します。
- `rest()` は、すべての部品の位置と向きを戻します。大きさは、全体、`body`、`head`、`arms` だけを戻します。

マネキンに動きを足すときは、関節の名前で動かす `pose` が簡単です。角度の決まりは[種目](exercises.md#角度の決まり)と同じです。

```ts
const beckon = () => sequence(
  guide.pose({ left: { shoulders: 80, elbows: 60 } }),
  repeat(() => sequence(guide.pose({ left: { elbows: 110 } }, ease(0.25)), guide.pose({ left: { elbows: 60 } }, ease(0.25))), 3),
  guide.rest(),
);
```

## 自分のthree.jsの画面に置く

```ts
import { toObject3D } from "shigusa/three";

const guide = new Mannequin();
const { object, connect, dispose } = toObject3D(guide);
object.position.set(2, 0, 0); // 位置、向き、大きさは自由に変えられる
scene.add(object);
const disconnect = connect(); // ここからモデルに合わせて動く
const hide = guide.show();    // 待っている間の動きを始める

// 片付け
hide(); disconnect(); scene.remove(object); dispose();
```

動きは `requestAnimationFrame` で自動的に進むので、自分の描画ループでは描くだけで済みます。時間を自分で進めたいときは、`engine.requestFrame = () => {}` として、毎フレーム `engine.frame(秒で表した時刻)` を呼びます。

「動きを減らす」設定は、`ModelView` が自動で読み取ります。`ModelView` を使わないときは、`engine.reducedMotion` に自分で入れてください。

## テスト

画面なしで、時間を進めて確かめられます。

```ts
engine.requestFrame = () => {};
const guide = new Mannequin();
let reps = 0, now = 0;
guide.play(squat, { times: 2, onRep: () => reps++ });
for (let i = 0; i < 600; i++) engine.frame((now += 1 / 60));
// reps は 2
engine.stopAll(); // 動きを次のテストに残さない
```

1回の `engine.frame` で進む時間は、最大0.1秒です。もっと大きく進めたいときは `engine.maxStep` を変えます。
