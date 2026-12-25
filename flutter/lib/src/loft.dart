// loft(高さごとのだ円をつないだ形)の点と面を計算する。描画ライブラリに依存しない
import 'dart:math' as math;
import 'core.dart' show Bump, Muscle, Section;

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

LoftMesh loftMesh(List<Section> sections, [double square = 2, List<Bump> bumps = const [], List<Muscle> muscles = const []]) =>
    loftSkin(loftRows(sections, muscles.isNotEmpty ? 12 : bumps.isEmpty ? 5 : 9), square, bumps, muscles.isEmpty ? 48 : 96, muscles);

/// 筋肉の盛り上がりの量。a はまわりの向き(ラジアン)。
double swell(List<Muscle> muscles, double a, double y) {
  var high = 0.0, low = 0.0;
  final angle = a * 180 / math.pi;
  for (final m in muscles) {
    final v = (y - m.y) / m.tall;
    if (v.abs() >= 1) continue;
    final turn = angle - m.angle, u = (turn - 360 * (turn / 360).round()) / m.wide, d = u * u + v * v;
    if (d >= 1) continue;
    final n = m.push * math.pow(1 - d, m.soft);
    n > 0 ? high = math.max(high, n) : low += n;
  }
  return high + low;
}

/// 補い終えた断面 rows に、面を張る。around は1周の点の数。
LoftMesh loftSkin(List<List<double>> rows, double square, List<Bump> bumps, int around, [List<Muscle> muscles = const []]) {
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
      if (muscles.isEmpty || x * z < 1e-9) {
        points.addAll([px, y, pz]);
        continue;
      }
      final dx = px - side, dz = pz - shift, k = 1 + swell(muscles, math.atan2(dx, dz), y) / math.sqrt(dx * dx + dz * dz);
      points.addAll([side + dx * k, y, shift + dz * k]);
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
    final a = faces[f] * 3, b = faces[f + 1] * 3, c = faces[f + 2] * 3;
    final ux = points[b] - points[a], uy = points[b + 1] - points[a + 1], uz = points[b + 2] - points[a + 2];
    final vx = points[c] - points[a], vy = points[c + 1] - points[a + 1], vz = points[c + 2] - points[a + 2];
    final x = uy * vz - uz * vy, y = uz * vx - ux * vz, z = ux * vy - uy * vx;
    for (var k = 0; k < 3; k++) {
      final i = faces[f + k] * 3;
      out[i] += x;
      out[i + 1] += y;
      out[i + 2] += z;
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
