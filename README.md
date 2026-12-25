# shigusa

名前で動かせる3Dキャラクターを、ReactとFlutterで同じように書けるライブラリです。形も動きもコードだけで作るので、3Dモデルのファイルは要りません。

![黒い体にオレンジの関節のマネキンが、スクワットなどの種目を見せている](docs/mannequin.png)

*shigusa (仕草, "gesture") gives you 3D characters that already know how to move, with the same API in React (three.js) and Flutter (flutter_scene). Shapes and motions are written in code, so there are no model files to load. It is an early prototype: it has not been tested on real phones and is not on npm or pub.dev yet.*

> **まだ試作の段階です。** iPhoneとAndroidの実機では、まだ動きを確かめていません。npmとpub.devにも公開していないので、使うにはこのリポジトリのコードを取ってきてください。書き方は予告なく変わることがあります。

## できること

- `guide.greet()` や `guide.jump()` のように、動きを名前で呼べます。途中で別の動きを呼んでも、今の姿勢と勢いから滑らかに続きます。
- 顔のないマネキン `Mannequin` は、体つき、素材、色、ウェアを引数で選べます。`seed` に文字列を渡すと、その文字列から見た目が決まります。
- 運動などの種目は、アプリ側がデータとして書きます。同じJSONをReactとFlutterの両方で使えます。
- OSの「動きを減らす」設定に従います。

種目そのものは入っていません。[`shared/exercises.json`](shared/exercises.json) はテストと見本のためのデータで、運動のフォームとして正しいかは確かめていません。

## Reactで使う

```tsx
import { Mannequin, type Exercise } from "shigusa";
import { ModelView, useModel } from "shigusa/react";

const squat: Exercise = {
  fix: "feet", // 足の裏を床に固定する
  start: { hipsOpen: 8 },
  steps: [
    { seconds: 1.5, pose: { hips: 110, knees: 105, ankles: 28, shoulders: 120 } },
    { seconds: 0.3 }, // そのまま止まる
    { seconds: 1, pose: "start" },
  ],
};

export function Guide() {
  const guide = useModel(() => new Mannequin({ color: "#1a1a1a", joint: "#ff7a00" }));
  return (
    <>
      <ModelView model={guide} dark style={{ width: 300, height: 450 }} aria-label="お手本" />
      <button onClick={() => guide.play(squat, { times: 10 })}>スクワット</button>
      <button onClick={() => guide.greet()}>あいさつ</button>
    </>
  );
}
```

`three` 0.188以上と `react` 18以上が要ります。確かめたのは、three 0.188とReact 19.3です。

## Flutterで使う

```dart
import 'package:material_ui/material_ui.dart';
import 'package:shigusa/shigusa.dart';

const squat = Exercise(
  fix: Fix.feet, // 足の裏を床に固定する
  start: Pose(hipsOpen: 8),
  steps: [
    Move(1.5, Pose(hips: 110, knees: 105, ankles: 28, shoulders: 120)),
    Move(0.3), // そのまま止まる
    Move.start(1),
  ],
);

class Guide extends StatefulWidget {
  const Guide({super.key});
  @override
  State<Guide> createState() => _GuideState();
}

class _GuideState extends State<Guide> {
  final guide = Mannequin(color: 0x1a1a1a, joint: 0xff7a00);

  @override
  Widget build(BuildContext context) => Column(children: [
    Expanded(child: ModelView(model: guide, dark: true, semanticLabel: 'お手本')),
    FilledButton(onPressed: () => guide.play(squat, times: 10), child: const Text('スクワット')),
    FilledButton(onPressed: () => guide.greet(), child: const Text('あいさつ')),
  ]);
}
```

Flutter 3.47.6以上が要ります。スマートフォンでは、3Dの描画に使うFlutter GPUをアプリ側で有効にしてください。

iOSは `ios/Runner/Info.plist` に書きます。

```xml
<key>FLTEnableFlutterGPU</key>
<true/>
```

Androidは `AndroidManifest.xml` の `<application>` の中に書きます。

```xml
<meta-data
    android:name="io.flutter.embedding.android.EnableFlutterGPU"
    android:value="true" />
```

## 種目の書き方

角度は度で、まっすぐ立った姿勢がすべて0です。腰の高さと体の傾きは、固定した場所と関節の角度から自動で決まります。

| 項目 | 意味 |
|---|---|
| `fix` | 動かさない場所。`feet`、`left foot`、`right foot`、`hands`、`hands and feet`、`hips` |
| `start` | 構えの姿勢 |
| `steps` | 1回分の動き。`seconds` 秒かけて `pose` の姿勢になる。`pose` を省くと、その秒数だけ止まる |
| `height` | 手か腰を固定する高さ |
| `turn` | 見せる向き。90で真横 |

使える関節は `neck`、`neckTwist`、`waist`、`waistTwist`、`waistSide`、`shoulders`、`shouldersOpen`、`shouldersTwist`、`elbows`、`wrists`、`hips`、`hipsOpen`、`knees`、`ankles` です。左右で変えるときは、`left` と `right` の中に書きます。

再生するときに `times`（回数）、`speed`（速さの倍率）、`onRep`（1回終わるたびに呼ばれる関数）を渡せます。

## まだできないこと

- iPhoneとAndroidの実機では、動きの滑らかさを確かめていません。
- ダンベルやバーを握ること、種目の途中で足を踏み出すことはできません。
- Blenderなどで作ったモデルは読み込めません。
- 顔と髪のあるキャラクター `Person`（`shigusa/person`）はReact版だけにあり、今後変わる可能性が高いものです。

## 開発

| フォルダ | 中身 |
|---|---|
| [`js/`](js) | React版（TypeScript、three.js） |
| [`flutter/`](flutter) | Flutter版（Dart、flutter_scene） |
| [`shared/`](shared) | 両方のテストと見本が使うデータ |

```sh
# React版: テストと見本
cd js && npm install && npm test
npm run example        # 表示されたアドレスをブラウザで開く

# Flutter版: 先に js のテストを動かすと、比べるためのデータ shared/golden.json ができる
cd flutter && flutter test
cd example && flutter run
```

動きの計算は2つの言語で別々に書いています。Flutter版のテストは、React版が記録した部品の位置と向きに一致するかを調べます。片方の動きを変えたら、もう片方も同じように変えてください。

## ライセンス

[MIT](LICENSE)です。使っている主なライブラリの [three.js](https://github.com/mrdoob/three.js/blob/dev/LICENSE)、[React](https://github.com/facebook/react/blob/main/LICENSE)、[flutter_scene](https://pub.dev/packages/flutter_scene/license) もMITです。このリポジトリには、それらのコードを含めていません。依存を足すときは、先にライセンスを確かめてください。
