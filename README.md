# shigusa

名前で動かせる3Dキャラクターを、ReactとFlutterで同じように書けるライブラリです。形も動きもコードだけで作るので、3Dモデルのファイルは要りません。

![黒い体にオレンジの関節のマネキンが、スクワットなどの種目を見せている](docs/mannequin.png)

*shigusa (仕草, "gesture") gives you 3D characters that already know how to move, with the same API in React (three.js) and Flutter (flutter_scene). Shapes and motions are written in code, so there are no model files to load. It is an early prototype: it has not been tested on real phones and is not on npm or pub.dev yet.*

> **まだ試作の段階です。** iPhoneとAndroidの実機では、まだ動きを確かめていません。npmとpub.devにも公開していないので、使うにはこのリポジトリのコードを取ってきてください。書き方は予告なく変わることがあります。

## できること

- `guide.greet()` や `guide.jump()` のように、動きを名前で呼べます。途中で別の動きを呼んでも、今の姿勢と勢いから滑らかに続きます。
- 顔のないマネキン `Mannequin` は、体つき、素材、色、ウェアを引数で選べます。`seed` に文字列を渡すと、その文字列から見た目が決まります。
- 運動などの種目は、アプリ側がデータとして書きます。同じJSONをReactとFlutterの両方で使えます。
- 自分のキャラクターと動きも、コードで作れます。

種目そのものは入っていません。[`shared/exercises.json`](shared/exercises.json) はテストと見本のためのデータで、運動のフォームとして正しいかは確かめていません。

| 詳しい説明 | 中身 |
|---|---|
| [種目を書く](docs/exercises.md) | 角度の決まり、一時停止や回数の表示、JSONの検査 |
| [自分のキャラクターと動きを作る](docs/custom.md) | 部品と動きの組み立て、自分のthree.jsの画面に置く方法、テストの書き方 |

## Reactで使う

### 入れ方

npmにはまだ公開していないので、手元でパッケージのファイルを作って入れます。

```sh
git clone https://github.com/andrry7777/shigusa.git
cd shigusa/js && npm install && npm pack   # shigusa-0.1.0.tgz ができる
cd 自分のアプリ
npm install /どこか/shigusa/js/shigusa-0.1.0.tgz three
```

`npm install ../shigusa/js` のようにフォルダを直接入れないでください。Reactが二重に読み込まれ、本番の画面が真っ白になることがあります。

`three` 0.188以上と `react` 18以上が要ります。TypeScriptでは `@types/three` も入れてください。

### 書き方

```tsx
"use client"; // Next.js の App Router で使うときだけ要る

import { useState } from "react";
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
  const [count, setCount] = useState(0);
  return (
    <>
      <ModelView model={guide} dark style={{ width: 300, height: 450 }} aria-label="お手本" />
      <p>{count} 回</p>
      <button onClick={() => { setCount(0); guide.play(squat, { times: 10, onRep: setCount }); }}>スクワット</button>
      <button onClick={() => guide.greet()}>あいさつ</button>
      <button onClick={() => guide.rest()}>やめる</button>
    </>
  );
}
```

モデルは `useModel` の中で作ってください。部品の中で直接 `new` すると、再描画のたびに新しいモデルに替わり、動きが見えません。色などをあとから変えるときは、`useModel(() => new Mannequin({ color }), [color])` のように、変わる値を2つ目の引数に並べます。

`ModelView` には、`<div>` に渡せるもの（`style`、`className`、`onClick` など）と、次のものを渡せます。

| 引数 | 既定値 | 意味 |
|---|---|---|
| `model` | | 表示するモデル |
| `eye`、`lookAt` | `[1.6, 1.8, 4.4]`、`[0, 1, 0]` | カメラの位置と、見る点。体は身長約2で、足もとが高さ0。大きく映すには `eye` を近づける |
| `floor` | `true` | 影を受ける見えない床を置く |
| `dark` | `false` | 暗い画面でも輪郭が見える光にする |
| `fallback` | なし | 3Dを表示できない端末で代わりに出すもの |
| `aria-label` | なし | 画像の説明。書かなければ飾りとして読み飛ばされる |

ブラウザが同時に表示できる3Dの画面には限りがあり、`ModelView` は1画面に10個くらいまでが目安です。

## Flutterで使う

### 入れ方

pub.devにはまだ公開していないので、`pubspec.yaml` にリポジトリを書きます。

```yaml
dependencies:
  shigusa:
    git:
      url: https://github.com/andrry7777/shigusa.git
      path: flutter
```

### 書き方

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

## 動きの一覧

| 呼び方 | 動き | `Mannequin` | `Robot`、`Rabbit` |
|---|---|---|---|
| `greet()` | 手を振る（腕がなければ体をゆらす） | ○ | ○ |
| `nod()` | うなずく | ○ | ○ |
| `jump()` | 跳ねる | ○ | ○ |
| `cheer()` | 両手を上げて跳ねる | ○ | ○ |
| `sad()` | うつむく | ○ | ○ |
| `bow()` | おじぎする | ○ | |
| `refuse()` | 首を横に振る | ○ | |
| `pose({...})` | 上半身の関節を、名前と角度で動かす | ○ | |
| `play(種目)` | 種目を見せる | ○ | |
| `rest()` | 種目を止めて、最初の姿勢に戻る | ○ | ○ |

`greet` から `refuse` までには、`times`（回数。`sad` を除く）と `speed`（速さの倍率）を渡せます。Reactでは `greet({ times: 3, speed: 0.5 })`、Flutterでは `greet(times: 3, speed: 0.5)` と書きます。

どの動きも、次のことができる値を返します。

```ts
const motion = guide.greet();
await motion.finished; // 最後まで動けば true、途中で止まるか別の動きに譲れば false
motion.pause();        // 一時停止
motion.resume();       // 続きから
motion.stop();         // 今の姿勢で止める。立った姿勢に戻すのは guide.rest()
```

`await guide.greet()` では待たずに先へ進みます。`.finished` を付けてください。

あいさつの途中で跳ねるなど、標準の動きを重ねると、重なった関節だけが新しい動きに替わり、残りは混ざります。1つずつ見せたいときは、`finished` を待ってから次を呼びます。

OSの「動きを減らす」設定では、標準の動きは途中を見せずに終わります。`play` は見せるための動きなので、この設定でも動きます。

## Mannequinの引数

すべて省略できます。

| 引数 | 選べるもの |
|---|---|
| `build` | `man`、`woman`、`slimMan`、`slimWoman`、`strongMan`、`strongWoman`、`largeMan`、`largeWoman` |
| `finish` | `matte`、`gloss`、`metal`（Flutterは `Finish.soft`、`Finish.gloss`、`Finish.metal`） |
| `color`、`joint`、`outfitColor` | 体、関節、ウェアの色。Reactは `"#ff7a00"`、Flutterは `0xff7a00`。`joint` を省くと、体の色を少し濃くした色 |
| `outfit` | `none`、`shorts`、`leggings`、`set` |
| `seed` | 好きな文字列。書かなかった項目がここから決まり、同じ文字列なら同じ見た目になる |
| `palette` | `seed` で選ぶ色の組。`basic`、`blackOrange`、または自分の色の一覧 |
| `energy` | 標準の動きの元気さ。`calm`、`normal`、`lively` |

Flutterの `Color` は、`Colors.orange.toARGB32()` で渡せる数になります。

## まだできないこと

- iPhoneとAndroidの実機では、動きの滑らかさを確かめていません。
- 種目の途中で、固定する場所や高さを変えることはできません。かかとを上げる、足を開いて跳ぶ、左右の足を交互に踏み出す、ひじを床につく、といった種目は書けません。
- ダンベルやバーを握ることはできません。
- Blenderなどで作ったモデルは読み込めません。
- 作ったあとで部品の色だけを変えることはできません。モデルを作り直してください。
- 種目の一覧に並べるような静止画を書き出す機能はありません。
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
