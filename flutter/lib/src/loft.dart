// loft(高さごとのだ円をつないだ形)の点と面を計算する。描画ライブラリに依存しない
import 'dart:math' as math;
import 'core.dart' show Bump, Section;

/// 点の位置と法線(どちらも x, y, z の並び)、三角形の頂点番号。すべて数の配列なので、言語が違っても比べられる。
typedef LoftMesh = ({List<double> points, List<double> normals, List<int> faces});

/// 断面の間を、なめらかな曲線(Catmull-Rom)で補う。
List<List<double>> loftRows(List<Section> sections, int steps) {
  double at(int i, int k) {
    final s = sections[i.clamp(0, sections.length - 1)];
    return k < s.length ? s[k] : 0;
  }

  return [
    for (var i = 0; i < sections.length - 1; i++)
      for (var j = 0; j < steps; j++)
        [
          for (var k = 0; k < 5; k++)
            () {
              final t = j / steps, a = at(i - 1, k), b = at(i, k), c = at(i + 1, k), d = at(i + 2, k);
              final n = b + 0.5 * t * (c - a + t * (2 * a - 5 * b + 4 * c - d + t * (3 * (b - c) + d - a)));
              return k == 1 || k == 2 ? math.max(0.0, n) : n;
            }(),
        ],
    [for (var k = 0; k < 5; k++) at(sections.length - 1, k)],
  ];
}

LoftMesh loftMesh(List<Section> sections, [double square = 2, List<Bump> bumps = const []]) =>
    loftSkin(loftRows(sections, bumps.isEmpty ? 5 : 9), square, bumps, 48);

/// 補い終えた断面 rows に、面を張る。around は1周の点の数。
LoftMesh loftSkin(List<List<double>> rows, double square, List<Bump> bumps, int around) {
  final points = <double>[], faces = <int>[];
  double bend(double n) => n.sign * math.pow(n.abs(), 2 / square);
  for (final [y, x, z, shift, side] in rows) {
    for (var i = 0; i < around; i++) {
      final a = i / around * 2 * math.pi, front = math.cos(a), px = side + x * bend(math.sin(a));
      var pz = shift + z * bend(front);
      for (final [bx, by, wide, tall, push] in bumps) {
        final dx = (px - bx) / wide, dy = (y - by) / tall, d = dx * dx + dy * dy;
        if (d < 1) pz += push * (1 - d) * (1 - d) * (front * push.sign * 2.5).clamp(0, 1);
      }
      points.addAll([px, y, pz]);
    }
  }
  // 断面は下から上、または上から下に並ぶ。どちらでも外側が表になるようにする
  final up = rows.last[0] > rows.first[0];
  void face(int a, int b, int c) => faces.addAll(up ? [a, b, c] : [a, c, b]);
  for (var r = 0; r < rows.length - 1; r++) {
    for (var i = 0; i < around; i++) {
      final a = r * around + i, b = r * around + (i + 1) % around;
      face(a, b, a + around);
      face(b, b + around, a + around);
    }
  }
  // 端が開いているときは、平らにふさぐ
  for (final r in [0, rows.length - 1]) {
    final [y, x, z, shift, side] = rows[r];
    if (x * z < 1e-9) continue;
    final start = points.length ~/ 3;
    points
      ..addAll([side, y, shift])
      ..addAll(points.sublist(r * around * 3, (r + 1) * around * 3));
    for (var i = 0; i < around; i++) {
      final a = start + 1 + i, b = start + 1 + (i + 1) % around;
      r > 0 ? face(start, a, b) : face(start, b, a);
    }
  }
  return (points: points, normals: _normals(points, faces, around, rows.length), faces: faces);
}

/// 面の向きを、面積に応じて足し合わせて、点ごとの法線にする。
List<double> _normals(List<double> points, List<int> faces, int around, int rows) {
  final out = List.filled(points.length, 0.0);
  double p(int i, int k) => points[i * 3 + k];
  for (var f = 0; f < faces.length; f += 3) {
    final a = faces[f], b = faces[f + 1], c = faces[f + 2];
    final u = [for (var k = 0; k < 3; k++) p(b, k) - p(a, k)], v = [for (var k = 0; k < 3; k++) p(c, k) - p(a, k)];
    final n = [u[1] * v[2] - u[2] * v[1], u[2] * v[0] - u[0] * v[2], u[0] * v[1] - u[1] * v[0]];
    for (final i in [a, b, c]) {
      for (var k = 0; k < 3; k++) {
        out[i * 3 + k] += n[k];
      }
    }
  }
  // 1点にすぼまった端は、同じ場所に重なる点の法線をそろえる
  for (final r in [0, rows - 1]) {
    final from = r * around;
    if ([0, 1, 2].any((k) => (p(from, k) - p(from + 1, k)).abs() > 1e-12)) continue;
    for (var k = 0; k < 3; k++) {
      var sum = 0.0;
      for (var i = 0; i < around; i++) {
        sum += out[(from + i) * 3 + k];
      }
      for (var i = 0; i < around; i++) {
        out[(from + i) * 3 + k] = sum;
      }
    }
  }
  for (var i = 0; i < out.length; i += 3) {
    final n = math.sqrt(out[i] * out[i] + out[i + 1] * out[i + 1] + out[i + 2] * out[i + 2]);
    if (n == 0) continue;
    for (var k = 0; k < 3; k++) {
      out[i + k] /= n;
    }
  }
  return out;
}
