// 光の当たり方を、向きごとの色として前もって計算する。描くときは、面の向きからこの色を引くだけで済む
import 'dart:math' as math;
import 'dart:typed_data';
import 'core.dart';

/// 太陽のような光の来る向き。影もこの向きで落ちる。
const Vec3 sun = (0.38411, 0.76822, 0.51215);

/// 暗い画面用の、後ろから輪郭を縁取る光。(向き, 強さ)
const _rims = [((4.0, 3.0, -3.5), 3.6), ((-4.0, 3.0, -3.5), 3.6), ((2.5, -3.0, -2.5), 2.4), ((-2.5, -3.0, -2.5), 2.4)];
const _rimColor = (1.0, 0.76, 0.58);

/// 映り込む部屋。原点から見た壁の位置(マイナス側、プラス側)と、天井の下の電球。React 版の部屋と同じ見え方になるように決めた
const Vec3 _low = (-7.69, -2.67, -6.48), _high = (7.35, 11.37, 6.69), _bulb = (0.27, 6.39, 0.31);

/// 壁の照明と、床に置かれた物の影(明るさがマイナス)。(向き, 明るさ, 鋭さ)
const _lamps = [
  ((-0.767, 0.513, 0.385), 7.72, 114.0), ((-0.692, 0.627, -0.358), 5.82, 119.0), ((0.864, 0.491, -0.110), 8.26, 49.0),
  ((-0.031, 0.342, 0.939), 32.2, 61.0), ((0.213, 0.518, -0.828), 4.41, 106.0), ((-0.001, 1.0, -0.008), 9.60, 260.0),
  ((-0.973, 0.072, 0.218), 0.193, 52.0), ((-0.016, 0.175, 0.984), 0.781, 10.0), ((-0.661, -0.750, -0.027), -0.181, 138.0),
  ((-0.246, -0.533, 0.810), -0.251, 61.0), ((0.373, -0.839, -0.397), -0.199, 143.0), ((-0.312, -0.653, -0.690), -0.244, 73.0), //
];

/// 部屋の明るさ全体にかける割合。
const _surround = 0.6;

/// 1つの材質の色を並べた正方形の、1辺の点の数。
const tileSize = 128;

/// 正方形の中で、向きが入る円の半径(1辺の半分に対する割合)。真後ろに近い向きは見えないので省く。
/// 指のような細い物は、画面の1点に多くの向きが入る。小さく並べて、色がちらつかないようにする。
double tileReach(bool thin) => thin ? 0.5 : 1.2;

double _linear(int c) => c <= 10 ? c / 255 / 12.92 : math.pow((c / 255 + 0.055) / 1.055, 2.4).toDouble();

/// 光の強さの平方根から、画面の明るさ(0〜255)を引く表。
final _screens = Uint8List.fromList([
  for (var i = 0; i <= 4096; i++)
    if ((i / 4096) * (i / 4096) case final c) ((c <= 0.0031308 ? c * 12.92 : 1.055 * math.pow(c, 1 / 2.4) - 0.055) * 255).round().clamp(0, 255),
]);
int _screen(double c) => _screens[(math.sqrt(c.clamp(0.0, 1.0)) * 4096).round()];
double _dot(Vec3 a, Vec3 b) => a.$1 * b.$1 + a.$2 * b.$2 + a.$3 * b.$3;
Vec3 _unit(Vec3 a) => add((0, 0, 0), a, 1 / length(a));

/// 明るすぎる色を、色味を残したまま画面に収める。
void _tone(Float64List c) {
  const toe = 0.04, start = 0.76, room = 1 - start;
  final least = math.min(c[0], math.min(c[1], c[2])), cut = least < 2 * toe ? least - least * least / (4 * toe) : toe;
  for (var k = 0; k < 3; k++) {
    c[k] -= cut;
  }
  final peak = math.max(c[0], math.max(c[1], c[2])), over = peak - start;
  if (over <= 0) return;
  final top = start + room * over / (over + room), white = 1 - 1 / (1 + 0.15 * (peak - top));
  for (var k = 0; k < 3; k++) {
    c[k] = c[k] * top / peak * (1 - white) + top * white;
  }
}

/// 1つの向きに見える、壁の明るさ。
double _wall(double x, double y, double z) {
  final a = x.abs() / (x < 0 ? -_low.$1 : _high.$1), b = y.abs() / (y < 0 ? -_low.$2 : _high.$2), c = z.abs() / (z < 0 ? -_low.$3 : _high.$3);
  final most = math.max(a, math.max(b, c)), k = 1 / most; // 一番先に当たる壁までの距離
  final dx = _bulb.$1 - x * k, dy = _bulb.$2 - y * k, dz = _bulb.$3 - z * k, far = dx * dx + dy * dy + dz * dz;
  final front = most == a ? dx : most == b ? dy : dz;
  return math.max(0, 68.4 * front.abs() / (far * math.sqrt(far)) - 0.142);
}

/// 粗さごとの映り込み。部屋の明るさを粗さの分だけぼかして、向きごとに並べた表にしておく。
class _Room {
  _Room(double rough) {
    final a = rough * rough, wide = 0.05 + 3.04 * a;
    final lamps = [
      for (final (to, power, sharp) in _lamps)
        () {
          final dull = 1 / (1 / sharp + 0.872 * a * a);
          return (_unit(to), power * dull / sharp, dull);
        }(),
    ];
    final ring = [
      for (final (reach, count, weight) in const [(0.6, 6, 0.45), (1.2, 8, 0.3)])
        for (var i = 0; i < count; i++)
          (reach * wide * math.cos(2 * math.pi * i / count), reach * wide * math.sin(2 * math.pi * i / count), weight / count),
    ];
    for (var row = 0; row <= _fine; row++) {
      for (var column = 0; column <= _fine; column++) {
        // 正方形を折って球にする(八面体の写し方)
        var x = column / _fine * 2 - 1, z = row / _fine * 2 - 1;
        final y = 1 - x.abs() - z.abs();
        if (y < 0) (x, z) = ((1 - z.abs()) * (x < 0 ? -1 : 1), (1 - x.abs()) * (z < 0 ? -1 : 1));
        final to = _unit((x, y, z)), side = _unit(to.$2.abs() < 0.9 ? (to.$3, 0, -to.$1) : (0, -to.$3, to.$2));
        final up = (to.$2 * side.$3 - to.$3 * side.$2, to.$3 * side.$1 - to.$1 * side.$3, to.$1 * side.$2 - to.$2 * side.$1);
        var sum = 0.25 * _wall(to.$1, to.$2, to.$3);
        for (final (across, along, weight) in ring) {
          sum += weight * _wall(to.$1 + side.$1 * across + up.$1 * along, to.$2 + side.$2 * across + up.$2 * along, to.$3 + side.$3 * across + up.$3 * along);
        }
        for (final (at, power, sharp) in lamps) {
          sum += power * math.exp(-sharp * (1 - _dot(to, at)));
        }
        _light[row * (_fine + 1) + column] = math.max(0, sum);
      }
    }
  }
  static const _fine = 64;
  static final _made = <double, _Room>{};
  static _Room of(double rough) => _made[rough] ??= _Room(rough);
  final _light = Float32List((_fine + 1) * (_fine + 1));

  double at(double x, double y, double z) {
    final sum = x.abs() + y.abs() + z.abs();
    var u = x / sum, v = z / sum;
    if (y < 0) (u, v) = ((1 - v.abs()) * (u < 0 ? -1 : 1), (1 - u.abs()) * (v < 0 ? -1 : 1));
    u = ((u + 1) / 2 * _fine).clamp(0, _fine - 1e-3);
    v = ((v + 1) / 2 * _fine).clamp(0, _fine - 1e-3);
    final i = u.toInt(), j = v.toInt(), a = u - i, b = v - j, o = j * (_fine + 1) + i, p = o + _fine + 1;
    return (_light[o] * (1 - a) + _light[o + 1] * a) * (1 - b) + (_light[p] * (1 - a) + _light[p + 1] * a) * b;
  }
}

/// 部屋じゅうから面に届く光。面の向きだけで決まる。
double _ambient(double x, double y, double z) =>
    1.077 + 0.085 * x + 0.561 * y + 0.515 * z - 0.138 * (x * x - z * z) - 0.039 * y * y + 0.069 * x * y + 0.246 * y * z - 0.092 * x * z;

/// 材質1つ分の色を pixels の x 列目から書く。thin は細い物用で、少し粗い面として塗る。shade には、太陽が隠れたときに残る明るさの割合を、赤、緑、青の順に書く。
/// right、up、back はカメラの右、上、手前の向き。
void bake(int color, Finish finish, bool thin, bool dark, (Vec3, Vec3, Vec3) camera, Uint8List pixels, Float32List shade, int x, int stride) {
  final base = [_linear(color >> 16 & 255), _linear(color >> 8 & 255), _linear(color & 255)];
  final metal = finish.metalness, rough = thin ? math.min(1.0, finish.rough + 0.1) : finish.rough;
  final wide = tileReach(thin), a = math.max(0.002, rough * rough), a2 = a * a;
  final mirror = [for (final b in base) 0.04 * (1 - metal) + b * metal], flat = [for (final b in base) b * (1 - metal)];
  // 粗いほど、正面の映り込みも、ふちで強まる映り込みも弱くなる
  final t = math.max(0.0, (rough - 0.25) / 0.55), face = 1 - 0.43 * t, rim = 0.85 * math.pow(0.065, t), bow = 5 - 2.5 * t;
  final room = _Room.of(rough), lean = math.pow(rough, 4).toDouble();
  final (right, up, back) = camera;
  // カメラから見た光の向き、光とカメラの真ん中の向き、地の色と映り込みに回る光の強さ
  final lights = [
    for (final (at, power, (tr, tg, tb)) in [
      (sun, dark ? 1.4 : 2.0, const (1.0, 1.0, 1.0)),
      if (dark)
        for (final (at, power) in _rims) (_unit(at), power, _rimColor),
    ])
      () {
        final to = (_dot(at, right), _dot(at, up), _dot(at, back)), h = _unit(add(to, (0, 0, 1))), bend = math.pow(1 - h.$3, 5);
        final f = [for (final m in mirror) m + (1 - m) * bend], light = [tr * power, tg * power, tb * power];
        return (to, h, [for (var c = 0; c < 3; c++) (1 - f[c]) * flat[c] / math.pi * light[c]], [for (var c = 0; c < 3; c++) f[c] * light[c]]);
      }(),
  ];
  final all = Float64List(3), hidden = Float64List(3);
  for (var row = 0; row < tileSize; row++) {
    for (var column = 0; column < tileSize; column++) {
      // 正方形の中の位置から、面の向きを求める(どの向きも同じ広さになる写し方)
      final u = ((column + 0.5) / tileSize * 2 - 1) / wide, v = (1 - (row + 0.5) / tileSize * 2) / wide;
      final d = u * u + v * v;
      if (d > 0.68) continue; // 裏を向いた向きは使わない
      final side = 2 * math.sqrt(1 - d), x0 = u * side, y0 = v * side, z0 = 1 - 2 * d, nv = math.max(1e-3, z0);
      final nx = right.$1 * x0 + up.$1 * y0 + back.$1 * z0, ny = right.$2 * x0 + up.$2 * y0 + back.$2 * z0, nz = right.$3 * x0 + up.$3 * y0 + back.$3 * z0;
      // 粗い面は、映り込みを面の正面寄りから集める
      final k = 2 * z0 * (1 - lean) + lean, l = lean - 1;
      final shine = room.at(nx * k + back.$1 * l, ny * k + back.$2 * l, nz * k + back.$3 * l) * _surround;
      final soft = _ambient(nx, ny, nz) * _surround, edge = math.pow(1 - nv, bow).toDouble(), glance = rim * edge / (1 + 2.2 * edge * edge);
      for (var c = 0; c < 3; c++) {
        final f = mirror[c] * (face + (1 - face) * mirror[c]) + (1 - mirror[c]) * glance;
        all[c] = (1 - f) * flat[c] * soft + f * shine;
      }
      final round = math.sqrt(nv * nv * (1 - a2) + a2);
      for (var i = 0; i < lights.length; i++) {
        final (to, h, matte, bright) = lights[i];
        if (i == 0) hidden.setAll(0, all);
        final nl = x0 * to.$1 + y0 * to.$2 + z0 * to.$3;
        if (nl <= 0) continue;
        final nh = x0 * h.$1 + y0 * h.$2 + z0 * h.$3, q = nh * nh * (a2 - 1) + 1;
        final spread = a2 / (math.pi * q * q) * 0.5 / (nl * round + nv * math.sqrt(nl * nl * (1 - a2) + a2));
        for (var c = 0; c < 3; c++) {
          final more = (matte[c] + bright[c] * spread) * nl;
          all[c] += more;
          if (i > 0) hidden[c] += more;
        }
      }
      _tone(all);
      _tone(hidden);
      final at = row * stride + x + column;
      for (var c = 0; c < 3; c++) {
        final bright = pixels[at * 4 + c] = _screen(all[c]);
        shade[at * 3 + c] = bright == 0 ? 1 : math.min(1, _screen(hidden[c]) / bright);
      }
      pixels[at * 4 + 3] = 255;
    }
  }
}
