# 種目を書く

種目は、姿勢を順に並べたデータです。関節の角度だけを書けば、腰の高さと体の傾きは、固定した場所から自動で決まります。

```json
{
  "fix": "feet",
  "turn": 55,
  "start": { "hipsOpen": 8 },
  "steps": [
    { "seconds": 1.5, "pose": { "hips": 110, "knees": 105, "ankles": 28, "shoulders": 120 } },
    { "seconds": 0.3 },
    { "seconds": 1, "pose": "start" }
  ]
}
```

| 項目 | 意味 |
|---|---|
| `fix` | 動かさない場所。`feet`（省略時）、`left foot`、`right foot`、`hands`、`hands and feet`、`hips` |
| `start` | 構えの姿勢 |
| `steps` | 1回分の動き。`seconds` 秒かけて `pose` の姿勢になる。`pose` を省くと、その秒数だけ止まる。`"start"` と書くと構えに戻る |
| `height` | 手か腰を固定する高さ。`fix` が `hands` か `hips` のときに使う（省略時は1） |
| `turn` | 見せる向き。90で真横 |

`name` や、段階ごとの `label` のような項目は、自由に足せます。動きには影響しません。

## 角度の決まり

単位は度で、まっすぐ立った姿勢がすべて0です。左右は、キャラクター本人から見た左右です。

| 関節 | プラスの向き |
|---|---|
| `neck` | 首を前に倒す |
| `neckTwist` | 顔を左へ向ける |
| `waist` | 腰から上を前に倒す |
| `waistTwist` | 腰から上を左へひねる |
| `waistSide` | 腰から上を右へ倒す |
| `shoulders` | 腕を前に上げる。90で水平、180で真上 |
| `shouldersOpen` | 腕を横に開く。90で水平、180で真上 |
| `shouldersTwist` | 腕全体を、縦の軸のまわりに外へ回す |
| `elbows` | ひじを曲げる |
| `wrists` | 手を、手のひらの側へ曲げる |
| `hips` | ももを前に上げる |
| `hipsOpen` | ももを横に開く |
| `knees` | ひざを曲げる |
| `ankles` | つま先を上げる。足が床にあれば、すねを前に倒す |
| `lean` | 体全体を前に傾ける。90でうつぶせ、-90であおむけ |

- **左右で変える:** `"left": { "hips": 88 }` と `"right": { "hips": -10 }` のように、中に書きます。
- **書かなかった関節:** `start` の角度に戻ります。前の段階の角度は残りません。
- **腕の組み合わせ:** 横に開いてから、縦の軸で回し、最後に前へ上げる順で決まります。ひじを横に張って手を上に向ける形は、`{ "shouldersOpen": 90, "shoulders": 90, "elbows": 90 }` です。
- **体の傾き:** 足を固定した種目では、`hips + ankles - knees` が前への傾きになります。上の例は 110 + 28 - 105 で33度です。`lean` は使えません。
- **足の幅:** 足を固定した種目では、`start` の `hipsOpen` だけで決まります。途中では変えられません。
- **寝る種目:** `"fix": "hips"` と `lean` を使います。`height` は腰の中心の高さで、床に寝るなら0.16から0.2くらいです。足は固定されないので、床に付く角度を自分で書きます。

## 再生する

```ts
const motion = guide.play(squat, {
  times: 10,                       // 回数。Infinity なら止めるまで続く
  speed: 1,                        // 速さの倍率
  onRep: (count) => {},            // 1回終わるたびに、何回目か
  onStep: (step, rep) => {},       // 段階が始まるたびに、steps の何番目か（0から）と何回目か
});
```

```dart
final motion = guide.play(squat, times: 10, onRep: (count) {}, onStep: (step, rep) {}); // times: null なら止めるまで続く
```

| したいこと | 書き方 |
|---|---|
| 一時停止と再開 | `motion.pause()`、`motion.resume()` |
| やめて立った姿勢に戻す | `guide.rest()` |
| 別の種目に替える | そのまま `guide.play(別の種目)`。前の種目は止まり、前の `onRep` も呼ばれなくなる |
| 終わりを知る | `await motion.finished`。最後まで進めば `true`、止めるか替えれば `false` |
| 今の段階を表示する | `onStep` で受け取った番号から、`steps[step].label` のような自分の項目を引く |

`onRep` などに渡した処理が失敗しても、動きは続きます。失敗は `engine.onError` に届き、何もしなければ、通常のエラーとして記録されます。

画面が隠れている間は時間が進まず、戻ると続きから動きます。React版は、`ModelView` が画面から消えると種目も止まります。Flutter版では、`State` の `dispose` で `motion.stop()` を呼んでください。

## JSONを読む

読み込んだときに間違いを見つけられます。

```ts
import { parseExercise } from "shigusa";
const squat = parseExercise(await response.json());
// 間違いの例: Error: steps[0].seconds は数で書いてください(受け取った値: undefined)。
```

```dart
final squat = Exercise.fromJson(jsonDecode(text) as Map<String, Object?>); // 間違いがあれば FormatException
```

TypeScriptで `.json` を直接 `import` した値は、`fix` がただの文字列とみなされて型が合いません。このときも `parseExercise` を通してください。
