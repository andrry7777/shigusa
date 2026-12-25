// 光の当たり方を、向きごとの色として前もって計算する。描くときは、面の向きからこの色を引くだけで済む
import 'dart:math' as math;
import 'dart:typed_data';
import 'core.dart';

/// 太陽のような光の来る向き。影もこの向きで落ちる。
const Vec3 sun = (0.38411, 0.76822, 0.51215);

/// 暗い画面用の、後ろから輪郭を縁取る光。(向き, 強さ)
const _rims = [((4.0, 3.0, -3.5), 3.6), ((-4.0, 3.0, -3.5), 3.6), ((2.5, -3.0, -2.5), 2.4), ((-2.5, -3.0, -2.5), 2.4)];
const _rimColor = (1.0, 0.76, 0.58);

/// 周りの明るい所。(向き, 明るさ, 鋭さ)。React 版と同じくらいの映り込みになるように決めた
const _lamps = [((0.037, 0.999, 0.031), -1.055, 6.8), ((0.466, 0.488, 0.738), 0.697, 23.0)];

/// 1つの材質の色を並べた正方形の、1辺の点の数。
const tileSize = 96;

/// 正方形の中で、向きが入る円の半径(1辺の半分に対する割合)。真後ろに近い向きは見えないので省く。
const tileReach = 1.2;

double _linear(int c) => c <= 10 ? c / 255 / 12.92 : math.pow((c / 255 + 0.055) / 1.055, 2.4).toDouble();
int _screen(double c) =>
    ((c <= 0.0031308 ? c * 12.92 : 1.055 * math.pow(math.min(c, 1), 1 / 2.4) - 0.055) * 255).round().clamp(0, 255);
double _dot(Vec3 a, Vec3 b) => a.$1 * b.$1 + a.$2 * b.$2 + a.$3 * b.$3;
Vec3 _unit(Vec3 a) => add((0, 0, 0), a, 1 / length(a));

/// 明るすぎる色を、色味を残したまま画面に収める。
void _tone(Float64List c) {
  const toe = 0.039, start = 0.756, room = 1 - start;
  final least = math.min(c[0], math.min(c[1], c[2])), cut = least < 2 * toe ? least - least * least / (4 * toe) : toe;
  for (var k = 0; k < 3; k++) {
    c[k] -= cut;
  }
  final peak = math.max(c[0], math.max(c[1], c[2])), over = peak - start;
  if (over <= 0) return;
  final top = start + room * over / (over + room), white = 1 - 1 / (1 + 0.125 * over);
  for (var k = 0; k < 3; k++) {
    c[k] = c[k] * top / peak * (1 - white) + top * white;
  }
}

/// 材質1つ分の色を pixels の x 列目から書く。shade には、太陽が隠れたときに残る明るさの割合を書く。
/// right、up、back はカメラの右、上、手前の向き。
void bake(int color, Finish finish, bool dark, (Vec3, Vec3, Vec3) camera, Uint8List pixels, Float32List shade, int x, int stride) {
  final base = [_linear(color >> 16 & 255), _linear(color >> 8 & 255), _linear(color & 255)];
  final metal = finish.metalness, rough = finish.rough, gloss = 1 - rough, a = math.max(0.002, rough * rough), a2 = a * a, k = a / 2;
  final mirror = [for (final b in base) 0.04 * (1 - metal) + b * metal], flat = [for (final b in base) b * (1 - metal)];
  final blur = ((rough - 0.25) * 1.6).clamp(0.0, 1.0);
  final (right, up, back) = camera;
  final lights = [
    (sun, dark ? 1.4 : 2.0, const (1.0, 1.0, 1.0)),
    if (dark)
      for (final (to, power) in _rims) (_unit(to), power, _rimColor),
  ];
  final lamps = [for (final (to, power, sharp) in _lamps) (_unit(to), power, sharp)];
  final all = Float64List(3), hidden = Float64List(3);
  for (var row = 0; row < tileSize; row++) {
    for (var column = 0; column < tileSize; column++) {
      // 正方形の中の位置から、面の向きを求める(どの向きも同じ広さになる写し方)
      var u = ((column + 0.5) / tileSize * 2 - 1) / tileReach, v = (1 - (row + 0.5) / tileSize * 2) / tileReach;
      final far = u * u + v * v;
      if (far > 0.98) {
        final s = math.sqrt(0.98 / far);
        u *= s;
        v *= s;
      }
      final d = math.min(far, 0.98), side = 2 * math.sqrt(1 - d), facing = 1 - 2 * d;
      final n = add(add(add((0, 0, 0), right, u * side), up, v * side), back, facing);
      final nv = facing.clamp(1e-3, 1.0), r = add(add((0, 0, 0), back, -1), n, 2 * facing);
      double soft(double y) => 0.824 + 0.442 * y + 0.019 * y * y;
      var shine = 1.425 + r.$2 * (1.182 + r.$2 * (0.606 + r.$2 * 0.337));
      for (final (to, power, sharp) in lamps) {
        shine += power * math.exp(-sharp * (1 - _dot(r, to)));
      }
      shine = math.max(0, shine) * (1 - blur) + soft(r.$2) * blur;
      final glance = math.pow(1 - nv, 5) * 1.079;
      for (var c = 0; c < 3; c++) {
        final f = mirror[c] + (math.max(gloss, mirror[c]) - mirror[c]) * glance;
        all[c] = (1 - f) * flat[c] * soft(n.$2) + f * 0.522 * shine;
      }
      for (final (i, (to, power, tint)) in lights.indexed) {
        final nl = _dot(n, to);
        if (i == 0) hidden.setAll(0, all);
        if (nl <= 0) continue;
        final h = _unit(add(to, back)), nh = _dot(n, h), bend = math.pow(1 - _dot(back, h), 5);
        final q = nh * nh * (a2 - 1) + 1, spread = a2 / (math.pi * q * q) * 0.25 / ((nl * (1 - k) + k) * (nv * (1 - k) + k));
        for (var c = 0; c < 3; c++) {
          final f = mirror[c] + (1 - mirror[c]) * bend, t = c == 0 ? tint.$1 : c == 1 ? tint.$2 : tint.$3;
          final add = ((1 - f) * flat[c] / math.pi + f * spread) * nl * power * t;
          all[c] += add;
          if (i > 0) hidden[c] += add;
        }
      }
      _tone(all);
      _tone(hidden);
      final at = row * stride + x + column;
      var bright = 0, dim = 0;
      for (var c = 0; c < 3; c++) {
        bright += pixels[at * 4 + c] = _screen(all[c]);
        dim += _screen(hidden[c]);
      }
      pixels[at * 4 + 3] = 255;
      shade[at] = bright == 0 ? 1 : math.min(1, dim / bright);
    }
  }
}
