// shigusa: 顔のないマネキン。実際の人に近い頭身で、関節の曲がりと体の輪郭が読み取れる
import 'dart:convert';
import 'dart:math' as math;
import 'character.dart' show Energy;
import 'core.dart';
import 'humanoid.dart';
export 'humanoid.dart' show Exercise, Fix, Joint, Move, Pose;

/// 体つき。骨の長さはどれも同じで、幅と太さだけが違う。
enum Build {
  /// 男性の標準的な体つき
  man(wide: 0.215, hip: 0.098, chest: 1, waist: 1, pelvis: 1, arm: 1, leg: 1, belly: 0, bust: [0.082, 0.245, 0.1, 0.095, 0.022]),
  /// 女性の標準的な体つき
  woman(wide: 0.185, hip: 0.1, chest: 0.87, waist: 0.87, pelvis: 1.03, arm: 0.8, leg: 0.97, belly: 0, bust: [0.07, 0.205, 0.092, 0.115, 0.036]),
  /// 細身の男性
  slimMan(wide: 0.203, hip: 0.094, chest: 0.89, waist: 0.88, pelvis: 0.92, arm: 0.82, leg: 0.87, belly: 0, bust: [0.076, 0.245, 0.09, 0.09, 0.014]),
  /// 細身の女性
  slimWoman(wide: 0.177, hip: 0.095, chest: 0.8, waist: 0.78, pelvis: 0.93, arm: 0.7, leg: 0.85, belly: 0, bust: [0.064, 0.205, 0.084, 0.105, 0.028]),
  /// 筋肉質の男性
  strongMan(wide: 0.238, hip: 0.1, chest: 1.16, waist: 1.03, pelvis: 1.03, arm: 1.3, leg: 1.15, belly: 0, bust: [0.094, 0.25, 0.115, 0.1, 0.038]),
  /// 筋肉質の女性
  strongWoman(wide: 0.2, hip: 0.101, chest: 0.97, waist: 0.9, pelvis: 1.06, arm: 0.98, leg: 1.09, belly: 0, bust: [0.074, 0.21, 0.095, 0.115, 0.035]),
  /// ふくよかな男性
  largeMan(wide: 0.23, hip: 0.106, chest: 1.17, waist: 1.36, pelvis: 1.18, arm: 1.2, leg: 1.18, belly: 0.05, bust: [0.09, 0.225, 0.115, 0.1, 0.045]),
  /// ふくよかな女性
  largeWoman(wide: 0.2, hip: 0.112, chest: 1.05, waist: 1.24, pelvis: 1.24, arm: 1.08, leg: 1.2, belly: 0.03, bust: [0.084, 0.195, 0.115, 0.13, 0.05]);

  const Build({
    required this.wide, required this.hip, required this.chest, required this.waist, required this.pelvis,
    required this.arm, required this.leg, required this.belly, required this.bust, //
  });

  /// 肩と股関節の、中心からの幅。
  final double wide, hip;

  /// 胸、腰のくびれ、骨盤、腕、脚の太さの倍率と、腹の前への張り出し。
  final double chest, waist, pelvis, arm, leg, belly;

  /// 胸のふくらみ。
  final Bump bust;
}

/// ウェア。
enum Outfit { none, shorts, leggings, set }

/// 色の組。seed で決まる色も、この中だけから選ばれる。最初の色が、何も決めなかったときの色になる。
/// 渡さなかった項目は basic と同じ。joint の null は、体の色を少し濃くした色。
class MannequinPalette {
  const MannequinPalette({this.color = _colors, this.joint = const [null, ..._accents], this.outfitColor = _outfitColors});
  final List<int> color, outfitColor;
  final List<int?> joint;

  /// 明るい色から濃い色までの、標準の組。
  static const basic = MannequinPalette();

  /// 黒い体に、オレンジの関節。暗い画面に合う落ち着いた組。
  static const blackOrange = MannequinPalette(
    color: [0x26272c, 0x18191c, 0x474950, 0x66625d, 0xe9e2d8],
    joint: [0xff7a1a, 0xffb04d, 0xe65a12],
    outfitColor: [0x121316, 0x3a3c43, 0xf0701c, 0xb84a12, 0xe9e2d8],
  );
}

const _finishes = [Finish.soft, Finish.gloss, Finish.metal];
const _colors = [0xe9e4dc, 0xf4f5f8, 0xc9ccd4, 0x8d939f, 0x3a3e4a, 0xd8b48f, 0xa9764f, 0x6b4632, 0xb9c7da, 0xd9bfc0];
const _accents = [0xff5a4a, 0xff9a2b, 0x2fb58a, 0x2f8fe0, 0x7a5be0, 0xe0568f];
const _outfitColors = [0x23263a, 0x2450e6, 0xc23b4b, 0x1f7a63, 0x6a4bc4, 0xe07a2f, 0x5b6474, 0xf2f3f7];

/// 文字列から、いつも同じ数を作る(FNV-1a という、公開されている計算方法)。
int hash(String text) {
  // 32ビットの掛け算。Web でも誤差が出ないよう、上下16ビットに分ける
  int times(int a, int b) => ((a & 0xffff) * b + (((a >>> 16) * b & 0xffff) * 0x10000)) & 0xffffffff;
  var h = 0x811c9dc5;
  for (final byte in utf8.encode(text)) {
    h = times(h ^ byte, 0x01000193);
  }
  h = times(h ^ h >>> 16, 0x45d9f3b); // 下の桁までよく混ぜる
  return h ^ h >>> 16;
}

// ---- 体の輪郭。[高さ, 横の半径, 前後の半径, 前へのずれ]。高さは関節の位置を 0 とする ----
const _head = <Section>[[-0.062, 0, 0, 0.062], [-0.056, 0.024, 0.024, 0.062], [-0.035, 0.044, 0.05, 0.048], [0, 0.064, 0.084, 0.026], [0.05, 0.079, 0.102, 0.016], [0.1, 0.086, 0.11, 0.01], [0.148, 0.083, 0.106, 0.004], [0.185, 0.063, 0.081, 0], [0.204, 0.034, 0.044, -0.002], [0.21, 0, 0, -0.002]];
const _neck = <Section>[[-0.1, 0.09, 0.07, -0.02], [-0.05, 0.068, 0.064, -0.012], [0, 0.057, 0.06, -0.004], [0.05, 0.053, 0.057, 0.003], [0.12, 0.053, 0.055, 0.008]];
const _pelvis = <Section>[[-0.115, 0, 0, 0], [-0.105, 0.05, 0.06, 0], [-0.07, 0.13, 0.1, 0], [-0.015, 0.176, 0.12, 0], [0.04, 0.181, 0.122, 0.002], [0.1, 0.167, 0.114, 0.006], [0.155, 0.15, 0.102, 0.009], [0.183, 0.128, 0.084, 0.01], [0.19, 0, 0, 0.01]];
const _belly = <Section>[[0.07, 0.13, 0.085, 0.006], [0.14, 0.142, 0.098, 0.01], [0.2, 0.139, 0.096, 0.012], [0.26, 0.142, 0.098, 0.012], [0.33, 0.13, 0.085, 0.01]];
const _chest = <Section>[[-0.012, 0, 0, 0.01], [-0.006, 0.125, 0.08, 0.01], [0.025, 0.149, 0.105, 0.012], [0.1, 0.167, 0.12, 0.012], [0.18, 0.184, 0.13, 0.008], [0.26, 0.193, 0.127, -0.002], [0.32, 0.19, 0.114, -0.01], [0.365, 0.165, 0.095, -0.016], [0.4, 0.125, 0.079, -0.018], [0.43, 0.084, 0.066, -0.016], [0.455, 0.058, 0.056, -0.012], [0.465, 0, 0, -0.012]];
const _upperArm = <Section>[[0.056, 0, 0, 0], [0.05, 0.026, 0.032, 0], [0.025, 0.051, 0.059, 0], [-0.02, 0.065, 0.071, 0], [-0.084, 0.06, 0.067, 0.002], [-0.158, 0.051, 0.061, 0.006], [-0.232, 0.045, 0.053, 0.004], [-0.288, 0.041, 0.045, 0], [-0.311, 0.034, 0.036, 0], [-0.318, 0, 0, 0]];
const _foreArm = <Section>[[-0.026, 0, 0, 0], [-0.032, 0.034, 0.034, 0], [-0.06, 0.046, 0.047, 0], [-0.1, 0.046, 0.046, 0], [-0.17, 0.037, 0.036, 0], [-0.24, 0.028, 0.027, 0], [-0.275, 0.024, 0.026, 0], [-0.284, 0, 0, 0]];
const _thigh = <Section>[[0.075, 0, 0, 0], [0.06, 0.05, 0.055, 0], [0.01, 0.086, 0.094, 0], [-0.07, 0.091, 0.1, 0.002], [-0.17, 0.083, 0.095, 0.008], [-0.28, 0.07, 0.081, 0.008], [-0.37, 0.059, 0.066, 0.004], [-0.42, 0.052, 0.057, 0.002], [-0.435, 0.042, 0.046, 0], [-0.44, 0, 0, 0]];
const _shin = <Section>[[-0.03, 0, 0, 0], [-0.036, 0.04, 0.044, 0], [-0.07, 0.052, 0.058, -0.006], [-0.14, 0.057, 0.065, -0.014], [-0.22, 0.05, 0.056, -0.012], [-0.32, 0.037, 0.041, -0.004], [-0.41, 0.031, 0.035, 0], [-0.45, 0.029, 0.033, 0], [-0.458, 0, 0, 0]];
const _foot = <Section>[[-0.08, 0, 0, 0.045], [-0.072, 0.024, 0.028, 0.05], [-0.045, 0.034, 0.038, 0.042], [0.01, 0.036, 0.046, 0.034], [0.07, 0.041, 0.038, 0.042], [0.13, 0.049, 0.025, 0.055], [0.18, 0.048, 0.018, 0.062], [0.208, 0.036, 0.013, 0.066], [0.222, 0, 0, 0.068]];

/// 横と前後の太さを変える。grow は、服のように一回り外側へ広げる長さ。
List<Section> _thick(List<Section> sections, double k, {double grow = 0, double front = 0}) => [
  for (final s in sections) [s[0], s[1] == 0 ? 0 : s[1] * k + grow, s[2] == 0 ? 0 : s[2] * k + grow, (s.length > 3 ? s[3] : 0) + front],
];

/// 高さ low から high までを切り取る。切り口は平らになる。
List<Section> _cut(List<Section> sections, double low, double high) {
  final rows = [...sections]..sort((a, b) => a[0].compareTo(b[0]));
  Section at(double y) {
    final i = math.max(1, rows.indexWhere((r) => r[0] >= y)), a = rows[i - 1], b = rows[i], k = (y - a[0]) / (b[0] - a[0]);
    return [y, for (var n = 1; n < 4; n++) a[n] + (b[n] - a[n]) * k];
  }

  return [at(low), ...rows.where((r) => r[0] > low + 0.004 && r[0] < high - 0.004), at(high)];
}

/// 色を濃くする。
int _darker(int color, double k) => [16, 8, 0].fold(0, (sum, bit) => sum | ((color >> bit & 255) * k).round() << bit);

class Mannequin extends Humanoid {
  /// seed は好きな文字列。決めなかった見た目がここから決まる。同じ文字列なら、いつも同じ見た目になる。
  /// palette は使う色の組。joint は関節の色で、決めなければ体の色を少し濃くした色になる。
  factory Mannequin({
    String? seed, MannequinPalette palette = MannequinPalette.basic, Build? build, Finish? finish, int? color, int? joint, Outfit? outfit, int? outfitColor, Energy energy = Energy.normal, //
  }) {
    T pick<T>(String name, List<T> from) => from[seed == null ? 0 : hash('$seed/$name') % from.length];
    return Mannequin._(
      build: build ?? pick('build', Build.values),
      finish: finish ?? pick('finish', _finishes),
      color: color ?? pick('color', palette.color),
      joint: joint ?? pick('joint', palette.joint),
      outfit: outfit ?? pick('outfit', Outfit.values),
      outfitColor: outfitColor ?? pick('outfitColor', palette.outfitColor),
      energy: energy,
    );
  }

  // 身長2に対する長さ。腕、脚、幅は日本人の平均に近い割合で、長さはどの体つきでも同じにする
  Mannequin._({required this.build, required this.finish, required this.color, required this.joint, required this.outfit, required this.outfitColor, super.energy})
    : super(Frame(
        ankle: 0.08, thigh: 0.47, shin: 0.47, upper: 0.344, fore: 0.294, hip: build.hip, wide: build.wide,
        waist: 0.2, shoulder: 0.36, neck: 0.46, head: (0, 0.09, 0.012), toe: 0.229, palm: 0.035, //
      )) {
    final Build(chest: c, :pelvis, :waist, :belly, arm: k, leg: l, :wide) = build;
    final seam = joint ?? _darker(color, 0.72);
    Loft skin(List<Section> s, {double square = 2, List<Bump> bumps = const []}) => Loft(s, square: square, bumps: bumps, color: color, finish: finish);
    Oval ball(double r) => Sphere(r, color: seam, finish: finish);

    // 胴。腰と胸の間の、曲がる所だけ関節の色にする
    body.part(skin(_thick(_pelvis, pelvis), square: 2.3, bumps: _hipBumps));
    body.part(Loft(_thick(_belly, waist, front: belly), square: 2.2, color: seam, finish: finish));
    chest.part(skin(_thick(_chest, c), square: 2.3, bumps: _chestBumps));
    // 腕を上げたときに、わきが開いて見えないようにする
    for (final s in [1, -1]) {
      chest.part(Sphere(0.052 * math.sqrt(k), color: color, finish: finish), at: (s * wide * 0.97, 0.355, 0));
    }
    neck.part(skin(_thick(_neck, math.sqrt(k) * (c < 0.95 ? 0.94 : 1))));
    head.part(skin(_head));

    // 腕と脚。ひじ、ひざ、手首、足首の球が、曲がる所を示す
    for (final arm in arms) {
      arm.part(skin(_thick(_upperArm, k)));
    }
    for (final (i, h) in hands.indexed) {
      h.lower.part(ball(0.0395 * k));
      h.lower.part(skin(_thick(_foreArm, (k + 1) / 2)));
      h.end.part(ball(0.025 * math.sqrt(k)));
      _hand(h.end, i == 0 ? 1 : -1, wide < 0.202 ? 0.88 : 1);
    }
    for (final f in feet) {
      f.upper.part(skin(_thick(_thigh, l)));
      f.lower.part(ball(0.05 * l));
      f.lower.part(Oval((0.034, 0.042, 0.022), color: seam, finish: finish), at: (0, 0.002, 0.043 * l));
      f.lower.part(skin(_thick(_shin, l)));
      f.end.part(ball(0.035 * math.sqrt(l)));
      f.end.part(skin(_foot), turn: (90, 0, 0));
    }
    _dress();
  }

  /// 実際に使われた見た目。
  final Build build;
  final Finish finish;
  final int color, outfitColor;
  final int? joint;
  final Outfit outfit;

  /// 胸と肩甲骨のふくらみ。
  List<Bump> get _chestBumps {
    final Build(chest: c, bust: [x, y, w, h, push]) = build;
    return [
      for (final s in [1, -1]) ...[
        [s * x, y, w, h, push],
        [s * 0.088 * c, 0.25, 0.085 * c, 0.13, -0.014 * c],
      ],
    ];
  }

  /// おしりのふくらみ。
  List<Bump> get _hipBumps => [
    for (final s in [1, -1]) [s * 0.082 * build.pelvis, -0.035, 0.1 * build.pelvis, 0.125, -0.052 * build.pelvis],
  ];

  /// ウェア。体の輪郭を少し外側へ広げた形なので、どの体つきにも合う。
  void _dress() {
    if (outfit == Outfit.none) return;
    const gap = 0.007;
    final tight = outfit == Outfit.leggings, l = build.leg;
    Loft cloth(List<Section> s, {double square = 2, List<Bump> bumps = const []}) => Loft(s, square: square, bumps: bumps, color: outfitColor);
    body.part(cloth(_cut(_thick(_pelvis, build.pelvis, grow: gap), -0.112, 0.125), square: 2.3, bumps: _hipBumps));
    for (final f in feet) {
      f.upper.part(cloth(_cut(_thick(_thigh, l, grow: tight ? gap : 0.011), tight ? -0.432 : -0.25, 0.07)));
      if (tight) {
        f.lower.part(Sphere(0.053 * l + gap, color: outfitColor));
        f.lower.part(cloth(_cut(_thick(_shin, l, grow: gap), -0.38, -0.036)));
      }
    }
    if (outfit != Outfit.set) return;
    chest.part(cloth(_cut(_thick(_chest, build.chest, grow: gap), 0.03, 0.4), square: 2.3, bumps: _chestBumps));
  }

  /// 手。side は 1 が左手。手のひらは体の側を向く。
  void _hand(Part wrist, double side, double n) {
    Capsule bone(double r, double long) => Capsule(r, long, color: color, finish: finish);
    wrist.part(Loft([
      const [-0.012, 0, 0], [-0.018, 0.019 * n, 0.022 * n], [-0.05 * n, 0.018 * n, 0.036 * n],
      [-0.09 * n, 0.016 * n, 0.041 * n], [-0.108 * n, 0.012 * n, 0.038 * n], [-0.112 * n, 0, 0], //
    ], color: color, finish: finish));
    for (final (z, length) in const [(0.03, 0.05), (0.0105, 0.056), (-0.0095, 0.052), (-0.0285, 0.042)]) {
      final long = length * n, base = wrist.part(null, at: (0, -0.1 * n, z * n), turn: (z * -160, 0, side * -9));
      base.part(bone(0.0098 * n, long + 0.018), at: (0, -long / 2, 0));
      base.part(bone(0.009 * n, long * 0.85 + 0.018), at: (side * -0.006, -long - long * 0.36, 0), turn: (0, 0, side * -14));
    }
    final thumb = wrist.part(null, at: (side * -0.008, -0.035 * n, 0.03 * n), turn: (-38, 0, side * -12));
    thumb.part(bone(0.0125 * n, 0.07 * n), at: (0, -0.025 * n, 0));
    thumb.part(bone(0.0105 * n, 0.05 * n), at: (0, -0.066 * n, -0.004), turn: (10, 0, 0));
  }
}
