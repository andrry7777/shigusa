// shigusa: 顔のないマネキン。実際の人に近い頭身で、筋肉の形と関節の曲がりが読み取れる
import 'dart:convert';
import 'dart:math' as math;
import 'character.dart' show Energy;
import 'core.dart';
import 'humanoid.dart';
export 'humanoid.dart' show Exercise, Fix, Joint, Move, Pose;

/// 体つき。骨の長さはどれも同じで、幅と太さだけが違う。
enum Build {
  /// 男性の標準的な体つき
  man(wide: 0.215, hip: 0.098, chest: 1, waist: 1, pelvis: 1, arm: 1, leg: 1, belly: 0, muscle: 1),
  /// 女性の標準的な体つき
  woman(wide: 0.185, hip: 0.1, chest: 0.87, waist: 0.87, pelvis: 1.03, arm: 0.8, leg: 0.97, belly: 0, muscle: 0.5, bust: [0.07, 0.205, 0.092, 0.115, 0.036]),
  /// 細身の男性
  slimMan(wide: 0.203, hip: 0.094, chest: 0.89, waist: 0.88, pelvis: 0.92, arm: 0.82, leg: 0.87, belly: 0, muscle: 0.75),
  /// 細身の女性
  slimWoman(wide: 0.177, hip: 0.095, chest: 0.8, waist: 0.78, pelvis: 0.93, arm: 0.7, leg: 0.85, belly: 0, muscle: 0.35, bust: [0.064, 0.205, 0.084, 0.105, 0.028]),
  /// 筋肉質の男性
  strongMan(wide: 0.238, hip: 0.1, chest: 1.16, waist: 1.03, pelvis: 1.03, arm: 1.3, leg: 1.15, belly: 0, muscle: 1.35),
  /// 筋肉質の女性
  strongWoman(wide: 0.2, hip: 0.101, chest: 0.97, waist: 0.9, pelvis: 1.06, arm: 0.98, leg: 1.09, belly: 0, muscle: 0.85, bust: [0.074, 0.21, 0.095, 0.115, 0.035]),
  /// ふくよかな男性
  largeMan(wide: 0.23, hip: 0.106, chest: 1.17, waist: 1.36, pelvis: 1.18, arm: 1.2, leg: 1.18, belly: 0.05, muscle: 0.35, bust: [0.09, 0.225, 0.115, 0.1, 0.045]),
  /// ふくよかな女性
  largeWoman(wide: 0.2, hip: 0.112, chest: 1.05, waist: 1.24, pelvis: 1.24, arm: 1.08, leg: 1.2, belly: 0.03, muscle: 0.15, bust: [0.084, 0.195, 0.115, 0.13, 0.05]);

  const Build({
    required this.wide, required this.hip, required this.chest, required this.waist, required this.pelvis,
    required this.arm, required this.leg, required this.belly, required this.muscle, this.bust, //
  });

  /// 肩と股関節の、中心からの幅。
  final double wide, hip;

  /// 胸、腰のくびれ、骨盤、腕、脚の太さの倍率と、腹の前への張り出し。
  final double chest, waist, pelvis, arm, leg, belly;

  /// 筋肉の盛り上がりの強さ。
  final double muscle;

  /// 胸のふくらみ。
  final Bump? bust;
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

const _finishes = [Finish.satin, Finish.soft, Finish.gloss, Finish.metal];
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
const _head = <Section>[[-0.07, 0, 0, 0.05], [-0.066, 0.022, 0.026, 0.052], [-0.052, 0.038, 0.047, 0.044], [-0.025, 0.053, 0.069, 0.028], [0.01, 0.063, 0.083, 0.018], [0.05, 0.07, 0.092, 0.012], [0.095, 0.076, 0.099, 0.006], [0.135, 0.074, 0.096, 0.001], [0.17, 0.059, 0.077, -0.003], [0.19, 0.036, 0.046, -0.005], [0.198, 0, 0, -0.006]];
const _neck = <Section>[[-0.07, 0.1, 0.07, -0.022], [-0.04, 0.07, 0.062, -0.016], [0, 0.055, 0.056, -0.006], [0.05, 0.05, 0.053, 0.003], [0.12, 0.05, 0.052, 0.01]];
const _pelvis = <Section>[[-0.115, 0, 0, 0], [-0.106, 0.03, 0.05, 0], [-0.075, 0.075, 0.08, 0], [-0.02, 0.143, 0.105, 0], [0.035, 0.168, 0.113, 0.002], [0.09, 0.154, 0.106, 0.006], [0.135, 0.139, 0.098, 0.009], [0.15, 0.13, 0.09, 0.01], [0.154, 0, 0, 0.01]];
const _belly = <Section>[[0.07, 0.095, 0.06, 0.006], [0.13, 0.124, 0.087, 0.01], [0.2, 0.127, 0.092, 0.012], [0.255, 0.124, 0.088, 0.012], [0.32, 0.1, 0.066, 0.01]];
const _chest = <Section>[[0.0, 0, 0, 0.012], [0.004, 0.118, 0.08, 0.012], [0.03, 0.136, 0.098, 0.012], [0.09, 0.153, 0.109, 0.01], [0.16, 0.17, 0.116, 0.004], [0.235, 0.183, 0.118, -0.004], [0.295, 0.193, 0.114, -0.009], [0.335, 0.206, 0.105, -0.014], [0.362, 0.204, 0.093, -0.018], [0.386, 0.176, 0.083, -0.021], [0.41, 0.134, 0.075, -0.022], [0.435, 0.095, 0.067, -0.02], [0.46, 0.068, 0.06, -0.015], [0.48, 0.05, 0.05, -0.01], [0.485, 0, 0, -0.01]];
const _upperArm = <Section>[[0.042, 0, 0, 0], [0.039, 0.024, 0.028, 0], [0.022, 0.044, 0.049, 0], [-0.01, 0.054, 0.058, 0], [-0.07, 0.05, 0.055, 0.001], [-0.15, 0.044, 0.05, 0.003], [-0.23, 0.039, 0.043, 0.003], [-0.29, 0.036, 0.039, 0], [-0.318, 0.034, 0.037, 0], [-0.322, 0, 0, 0]];
const _foreArm = <Section>[[-0.022, 0, 0, 0], [-0.026, 0.034, 0.036, 0], [-0.07, 0.039, 0.041, 0], [-0.11, 0.038, 0.04, 0], [-0.18, 0.031, 0.032, 0], [-0.24, 0.025, 0.026, 0], [-0.268, 0.023, 0.025, 0], [-0.272, 0, 0, 0]];
const _thigh = <Section>[[0.07, 0, 0, 0], [0.058, 0.045, 0.05, 0], [0.01, 0.078, 0.087, 0], [-0.07, 0.081, 0.091, 0.002], [-0.17, 0.073, 0.084, 0.006], [-0.28, 0.06, 0.07, 0.006], [-0.37, 0.05, 0.057, 0.004], [-0.415, 0.047, 0.052, 0.002], [-0.441, 0.044, 0.049, 0], [-0.445, 0, 0, 0]];
const _knee = <Section>[[0.034, 0, 0, 0.026], [0.031, 0.016, 0.014, 0.027], [0, 0.027, 0.02, 0.031], [-0.034, 0.02, 0.014, 0.029], [-0.038, 0, 0, 0.029]];
const _shin = <Section>[[-0.024, 0, 0, 0], [-0.029, 0.042, 0.046, 0], [-0.07, 0.044, 0.049, -0.003], [-0.14, 0.045, 0.051, -0.008], [-0.22, 0.041, 0.046, -0.008], [-0.32, 0.032, 0.037, -0.004], [-0.4, 0.027, 0.032, 0], [-0.43, 0.027, 0.033, 0], [-0.436, 0, 0, 0]];

/// 足。かかとからつま先へ [前後, 横の半径, 高さの半分, 下へのずれ]。
const _foot = <Section>[[-0.075, 0, 0, 0.045], [-0.068, 0.022, 0.03, 0.048], [-0.045, 0.031, 0.042, 0.038], [0.01, 0.034, 0.05, 0.03], [0.07, 0.039, 0.037, 0.043], [0.13, 0.045, 0.024, 0.056], [0.18, 0.042, 0.017, 0.063], [0.208, 0.031, 0.012, 0.067], [0.22, 0, 0, 0.069]];

// ---- 筋肉。腕と脚は左の向きで書く ----
Muscle _flip(Muscle m, [double k = -1]) => Muscle(k * m.angle, m.y, m.wide, m.tall, m.push, soft: m.soft);
List<Muscle> _both(List<Muscle> list) => [...list, for (final m in list) _flip(m)];
final _headMuscles = [Muscle(0, 0.03, 40, 0.075, 0.004, soft: 1.6), ..._both(const [/* ほお */ Muscle(62, 0.02, 30, 0.04, 0.003, soft: 1.6), /* あご */ Muscle(80, -0.03, 42, 0.03, 0.005, soft: 1.4)])];
final _chestMuscles = [
    ..._both(const [
      /* 胸 */ Muscle(34, 0.288, 40, 0.074, 0.0145, soft: 0.9), Muscle(50, 0.266, 31, 0.058, 0.0165, soft: 0.9),
      /* 背中 */ Muscle(100, 0.2, 34, 0.17, 0.02, soft: 1.2), Muscle(148, 0.27, 32, 0.12, 0.017, soft: 1.1),
      /* 腹の上とわき */ Muscle(20, 0.075, 17, 0.07, 0.009, soft: 0.9), Muscle(66, 0.1, 13, 0.035, 0.007), Muscle(70, 0.055, 13, 0.035, 0.007),
    ]),
    /* 背骨と、胸の真ん中の溝 */ const Muscle(180, 0.2, 12, 0.24, -0.012, soft: 1.2), const Muscle(0, 0.25, 8, 0.11, -0.008, soft: 1.2),
  ];
final _bellyMuscles = [..._both(const [Muscle(17, 0.176, 17, 0.026, 0.007, soft: 0.9), Muscle(75, 0.17, 34, 0.09, 0.008)]), const Muscle(180, 0.2, 13, 0.15, -0.01)];
final _pelvisMuscles = [..._both(const [Muscle(48, 0.075, 14, 0.1, 0.008, soft: 1)]), const Muscle(180, 0, 9, 0.12, -0.012)];
const _upperArmMuscles = [/* 肩 */ Muscle(80, -0.035, 100, 0.105, 0.02, soft: 0.9), /* 腕の前と後ろ */ Muscle(8, -0.175, 56, 0.095, 0.014, soft: 1), Muscle(172, -0.15, 62, 0.13, 0.014, soft: 1)];
const _foreArmMuscles = [Muscle(50, -0.09, 60, 0.095, 0.01, soft: 1), Muscle(-80, -0.1, 60, 0.1, 0.008, soft: 1), Muscle(170, -0.11, 40, 0.11, 0.005, soft: 1)];
const _thighMuscles = [
    /* 前 */ Muscle(12, -0.19, 40, 0.2, 0.012, soft: 1), Muscle(75, -0.2, 40, 0.19, 0.012, soft: 1), Muscle(-42, -0.33, 38, 0.085, 0.014, soft: 1), Muscle(48, -0.335, 26, 0.07, 0.008, soft: 1),
    /* 後ろと内側 */ Muscle(165, -0.2, 45, 0.2, 0.012, soft: 1), Muscle(-110, -0.08, 50, 0.13, 0.008, soft: 1.2),
  ];
const _shinMuscles = [/* ふくらはぎ */ Muscle(135, -0.14, 52, 0.12, 0.02, soft: 1), Muscle(-142, -0.155, 52, 0.125, 0.02, soft: 1), /* すね */ Muscle(0, -0.2, 13, 0.2, 0.006, soft: 1.2), Muscle(50, -0.16, 34, 0.13, 0.006, soft: 1.1)];

/// 横と前後の太さを変える。grow は、服のように一回り外側へ広げる長さ。
List<Section> _thick(List<Section> sections, double k, {double grow = 0, double front = 0}) => [
  for (final s in sections) [s[0], s[1] == 0 ? 0 : s[1] * k + grow, s[2] == 0 ? 0 : s[2] * k + grow, (s.length > 3 ? s[3] : 0) + front],
];

/// 胸の下と骨盤の上を、腰まわりの太さへなめらかにつなぐ。from の高さで腰の太さ、to の高さで k になる。
List<Section> _toWaist(List<Section> sections, Build b, double k, double from, double to, double grow) => [
  for (final [y, x, z, shift] in sections)
    if (((y - from) / (to - from)).clamp(0.0, 1.0) case final t)
      if (b.waist + (k - b.waist) * t case final n) [y, x == 0 ? 0 : x * n + grow, z == 0 ? 0 : z * n + grow, shift + b.belly * (1 - t)],
];
List<Section> _chestOf(Build b, [double grow = 0]) => _toWaist(_chest, b, b.chest, 0.03, 0.2, grow);
List<Section> _pelvisOf(Build b, [double grow = 0]) => _toWaist(_pelvis, b, b.pelvis, 0.135, 0.035, grow);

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
  /// palette は使う色の組。joint は関節の輪の色で、決めなければ体の色を少し濃くした色になる。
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
    final Build(arm: k, leg: l, :wide) = build;
    final fore = (k + 1) / 2, core = _darker(color, 0.42), line = joint ?? _darker(color, 0.72);
    Loft skin(List<Section> s, {double square = 2, List<Bump> bumps = const [], List<Muscle> muscles = const []}) =>
        Loft(s, square: square, bumps: bumps, muscles: muscles, color: color, finish: finish);
    Oval ball(double r) => Sphere(r, color: core, finish: finish);
    Ring ring(double r, double tube) => Ring(r, tube, color: line, finish: finish);

    // 胴。腰と胸の間の、曲がる所は暗い色の芯にする
    body.part(skin(_pelvisOf(build), square: 2.3, muscles: _hips));
    body.part(Loft(_thick(_belly, build.waist, front: build.belly), square: 2.2, muscles: _flesh(_bellyMuscles), color: core, finish: finish));
    chest.part(skin(_chestOf(build), square: 2.3, bumps: _bust, muscles: _flesh(_chestMuscles)));
    // 腕を上げたときに、わきが開いて見えないようにする
    for (final s in [1, -1]) {
      chest.part(Sphere(0.048 * math.sqrt(k), color: color, finish: finish), at: (s * wide * 0.95, 0.35, -0.004));
    }
    neck.part(skin(_thick(_neck, math.sqrt(k) * (build.chest < 0.95 ? 0.94 : 1))));
    head.part(skin(_head, muscles: _headMuscles));

    // 腕と脚。関節は暗い色の芯で、その上の細い輪が、曲がる所を示す
    for (final (i, arm) in arms.indexed) {
      arm.part(skin(_thick(_upperArm, k), muscles: _flesh(_upperArmMuscles, i)));
    }
    for (final (i, h) in hands.indexed) {
      h.upper.part(ring(0.0355 * k, 0.0032), at: (0, -0.321, 0));
      h.lower.part(ball(0.0345 * k));
      h.lower.part(skin(_thick(_foreArm, fore), muscles: _flesh(_foreArmMuscles, i)));
      h.lower.part(ring(0.0235 * fore, 0.0028), at: (0, -0.272, 0));
      h.end.part(ball(0.021 * math.sqrt(k)));
      _hand(h.end, i == 0 ? 1 : -1, wide < 0.202 ? 0.88 : 0.95);
    }
    for (final (i, f) in feet.indexed) {
      f.upper.part(skin(_thick(_thigh, l), muscles: _flesh(_thighMuscles, i)));
      f.upper.part(ring(0.0465 * l, 0.0036), at: (0, -0.444, 0));
      f.lower.part(ball(0.045 * l));
      f.lower.part(skin([for (final [y, x, z, front] in _knee) [y, x * l, z * l, front * l]]));
      f.lower.part(skin(_thick(_shin, l), muscles: _flesh(_shinMuscles, i)));
      f.lower.part(ring(0.029 * l, 0.003), at: (0, -0.436, 0));
      f.end.part(ball(0.029 * math.sqrt(l)));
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

  /// 体つきに合わせた強さの筋肉。i が 1 のときは、右の腕や脚のために左右を入れ替える。
  List<Muscle> _flesh(List<Muscle> list, [int i = 0]) => [
    for (final m in list) _flip(Muscle(m.angle, m.y, m.wide, m.tall, m.push * build.muscle, soft: m.soft), i == 0 ? 1 : -1),
  ];

  /// 骨盤の筋肉。おしりの丸みは、筋肉の量ではなく骨盤の太さに合わせる。
  List<Muscle> get _hips => [..._flesh(_pelvisMuscles), ..._both([Muscle(146, -0.03, 38, 0.105, 0.034 * build.pelvis, soft: 1.1)])];

  /// 胸のふくらみ。
  List<Bump> get _bust => [
    if (build.bust case final b?) ...[b, [-b[0], ...b.skip(1)]],
  ];

  /// ウェア。体の輪郭を少し外側へ広げた形なので、どの体つきにも合う。
  void _dress() {
    if (outfit == Outfit.none) return;
    const gap = 0.007;
    final tight = outfit == Outfit.leggings, l = build.leg;
    Loft cloth(List<Section> s, {double square = 2, List<Bump> bumps = const [], List<Muscle> muscles = const []}) =>
        Loft(s, square: square, bumps: bumps, muscles: muscles, color: outfitColor);
    body.part(cloth(_cut(_pelvisOf(build, gap), -0.112, 0.125), square: 2.3, muscles: _hips));
    for (final (i, f) in feet.indexed) {
      f.upper.part(cloth(_cut(_thick(_thigh, l, grow: tight ? gap : 0.011), tight ? -0.44 : -0.25, 0.068), muscles: _flesh(_thighMuscles, i)));
      if (tight) {
        f.lower.part(Sphere(0.052 * l + gap, color: outfitColor));
        f.lower.part(cloth(_cut(_thick(_shin, l, grow: gap), -0.38, -0.03), muscles: _flesh(_shinMuscles, i)));
      }
    }
    if (outfit != Outfit.set) return;
    chest.part(cloth(_cut(_chestOf(build, gap), 0.03, 0.44), square: 2.3, bumps: _bust, muscles: _flesh(_chestMuscles)));
  }

  /// 手。side は 1 が左手。手のひらは体の側を向く。
  void _hand(Part wrist, double side, double n) {
    Capsule bone(double r, double long) => Capsule(r, long, color: color, finish: finish);
    wrist.part(Loft([
      const [-0.008, 0, 0], [-0.014, 0.017 * n, 0.021 * n], [-0.05 * n, 0.017 * n, 0.035 * n],
      [-0.09 * n, 0.015 * n, 0.04 * n], [-0.106 * n, 0.011 * n, 0.037 * n], [-0.11 * n, 0, 0], //
    ], color: color, finish: finish));
    // 力を抜いた手。小指に近い指ほど、少し深く曲がる
    for (final (i, (z, length)) in const [(0.03, 0.05), (0.0105, 0.056), (-0.0095, 0.052), (-0.0285, 0.042)].indexed) {
      final long = length * n, base = wrist.part(null, at: (0, -0.1 * n, z * n), turn: (z * -160, 0, side * (-9 - i * 3)));
      base.part(bone(0.0095 * n, long + 0.018), at: (0, -long / 2, 0));
      base.part(bone(0.0085 * n, long * 0.85 + 0.018), at: (side * -0.008, -long - long * 0.36, 0), turn: (0, 0, side * -20));
    }
    final thumb = wrist.part(null, at: (side * -0.008, -0.035 * n, 0.03 * n), turn: (-38, 0, side * -12));
    thumb.part(bone(0.0125 * n, 0.07 * n), at: (0, -0.025 * n, 0));
    thumb.part(bone(0.0105 * n, 0.05 * n), at: (0, -0.066 * n, -0.004), turn: (10, 0, 0));
  }
}
