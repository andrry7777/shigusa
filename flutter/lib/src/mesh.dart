// 形を三角形の集まりにする。形の内側かどうかも、式で答えられるようにする。描画には依存しない
import 'dart:math' as math;
import 'dart:typed_data';
import 'core.dart';
import 'loft.dart';

/// 点と法線(x, y, z の並び)、三角形の頂点番号(外から見て反時計回り)、形を囲む箱。
/// outside は、点が形の外なら正、中なら負を返す。値はおよその距離。
class Surface {
  Surface._(List<double> points, List<double> normals, List<int> faces, this.outside)
    : points = Float64List.fromList(points), normals = Float64List.fromList(normals), faces = Int32List.fromList(faces) {
    for (var i = 0; i < points.length; i++) {
      low[i % 3] = math.min(low[i % 3], points[i]);
      high[i % 3] = math.max(high[i % 3], points[i]);
    }
    // 法線と逆を向いた三角形を裏返し、つぶれた三角形を捨てる
    var n = 0;
    final f = this.faces;
    for (var i = 0; i < f.length; i += 3) {
      final a = f[i] * 3, b = f[i + 1] * 3, c = f[i + 2] * 3;
      final ux = points[b] - points[a], uy = points[b + 1] - points[a + 1], uz = points[b + 2] - points[a + 2];
      final vx = points[c] - points[a], vy = points[c + 1] - points[a + 1], vz = points[c + 2] - points[a + 2];
      final x = uy * vz - uz * vy, y = uz * vx - ux * vz, z = ux * vy - uy * vx;
      if (x * x + y * y + z * z < 1e-20) continue;
      double side(int k) => x * normals[k] + y * normals[k + 1] + z * normals[k + 2];
      final flip = side(a) + side(b) + side(c) < 0, from = f[i], second = f[i + 1], third = f[i + 2];
      f[n++] = from;
      f[n++] = flip ? third : second;
      f[n++] = flip ? second : third;
    }
    corners = n;
  }

  final Float64List points, normals;
  final Int32List faces;

  /// faces のうち、使う数。
  late final int corners;
  final double Function(double x, double y, double z) outside;
  final low = List.filled(3, double.infinity), high = List.filled(3, double.negativeInfinity);

  /// cell は三角形の大きさのめやす。モデルが大きいほど大きくする。
  factory Surface(Shape shape, double cell) => switch (shape) {
    Box() => _box(shape, cell),
    Oval() => _oval(shape, cell),
    Cylinder() => _cylinder(shape, cell),
    Capsule() => _capsule(shape, cell),
    Loft() => _loft(shape, cell),
    Ring() => _ring(shape, cell),
  };
}

/// 半径 r の円を分ける数。輪郭の角が目につかない細かさにする。
int _around(double r, double cell) => (8 + 19 * math.sqrt(r / cell)).round().clamp(10, 64);

double _length(double x, double y) => math.sqrt(x * x + y * y);

/// 縦と横に並んだ点を三角形でつなぐ。
List<int> _grid(int rows, int columns, [int from = 0]) => [
  for (var r = 0; r < rows; r++)
    for (var c = 0; c < columns; c++)
      ...() {
        final a = from + r * (columns + 1) + c, b = a + columns + 1;
        return [a, a + 1, b, a + 1, b + 1, b];
      }(),
];

/// 輪郭(半径, 高さ, 外向きの半径成分, 外向きの高さ成分)を、縦の軸のまわりに1周させる。
Surface _lathe(List<(double, double, double, double)> outline, int around, double Function(double, double, double) outside, [Vec3 scale = (1, 1, 1)]) {
  final points = <double>[], normals = <double>[];
  for (final (r, y, nr, ny) in outline) {
    for (var i = 0; i <= around; i++) {
      final a = i / around * 2 * math.pi, s = math.sin(a), c = math.cos(a);
      points.addAll([r * s * scale.$1, y * scale.$2, r * c * scale.$3]);
      final x = nr * s / scale.$1, up = ny / scale.$2, z = nr * c / scale.$3, n = math.sqrt(x * x + up * up + z * z);
      normals.addAll([x / n, up / n, z / n]);
    }
  }
  return Surface._(points, normals, _grid(outline.length - 1, around), outside);
}

Surface _oval(Oval s, double cell) {
  final (a, b, c) = s.radii;
  final least = math.min(a, math.min(b, c)), n = _around(math.max(a, math.max(b, c)), cell), rings = n ~/ 2;
  return _lathe([
    for (var i = 0; i <= rings; i++) (math.sin(i / rings * math.pi), math.cos(i / rings * math.pi), math.sin(i / rings * math.pi), math.cos(i / rings * math.pi)),
  ], n, (x, y, z) => (math.sqrt(x * x / (a * a) + y * y / (b * b) + z * z / (c * c)) - 1) * least, s.radii);
}

Surface _cylinder(Cylinder s, double cell) {
  final h = s.height / 2, up = (s.height / cell).ceil(), slope = s.radius - s.top, n = _length(s.height, slope);
  final across = (math.max(s.radius, s.top) / cell).ceil();
  double wide(double y) => s.radius + (s.top - s.radius) * (y + h) / s.height;
  return _lathe([
    for (var i = 0; i <= across; i++) (s.top * i / across, h, 0, 1),
    for (var i = 0; i <= up; i++) (wide(h - s.height * i / up), h - s.height * i / up, s.height / n, slope / n),
    for (var i = across; i >= 0; i--) (s.radius * i / across, -h, 0, -1),
  ], _around(math.max(s.radius, s.top), cell), (x, y, z) => math.max(_length(x, z) - wide(y.clamp(-h, h)), y.abs() - h));
}

Surface _capsule(Capsule s, double cell) {
  final r = s.radius, h = math.max(0.0, s.height / 2 - r), n = _around(r, cell), cap = math.max(3, n ~/ 4), up = (2 * h / math.min(cell, 2 * r)).ceil();
  return _lathe([
    for (var i = 0; i <= cap; i++)
      if (i / cap * math.pi / 2 case final a) (r * math.sin(a), h + r * math.cos(a), math.sin(a), math.cos(a)),
    for (var i = 1; i < up; i++) (r, h - 2 * h * i / up, 1, 0),
    for (var i = cap; i >= 0; i--)
      if (i / cap * math.pi / 2 case final a) (r * math.sin(a), -h - r * math.cos(a), math.sin(a), -math.cos(a)),
  ], n, (x, y, z) {
    final d = y - y.clamp(-h, h);
    return math.sqrt(x * x + d * d + z * z) - r;
  });
}

Surface _ring(Ring s, double cell) {
  final long = _around(s.radius + s.tube, cell), around = _around(s.tube, cell);
  final points = <double>[], normals = <double>[];
  for (var i = 0; i <= long; i++) {
    final a = i / long * 2 * math.pi;
    for (var j = 0; j <= around; j++) {
      final b = j / around * 2 * math.pi, out = math.cos(b), far = s.radius + s.tube * out;
      points.addAll([math.sin(a) * far, math.sin(b) * s.tube, math.cos(a) * far]);
      normals.addAll([math.sin(a) * out, math.sin(b), math.cos(a) * out]);
    }
  }
  return Surface._(points, normals, _grid(long, around), (x, y, z) => _length(_length(x, z) - s.radius, y) - s.tube);
}

Surface _box(Box s, double cell) {
  final (w, h, d) = s.size;
  final half = [w / 2, h / 2, d / 2], r = math.min(s.round, half.reduce(math.min));
  final inner = [for (final n in half) n - r], points = <double>[], normals = <double>[], faces = <int>[];
  final corner = r == 0 ? 0 : math.max(3, _around(r, cell) ~/ 6);
  // 1辺の点の並び。(内側の箱の上での位置, 角の丸みでの傾き -1〜1)
  List<(double, double)> line(double inner) {
    final flat = math.max(1, (2 * inner / cell).ceil());
    return [
      for (var i = 0; i < corner; i++) (-inner, math.tan((i / corner - 1) * math.pi / 4)),
      for (var i = 0; i <= flat; i++) (-inner + 2 * inner * i / flat, 0),
      for (var i = 1; i <= corner; i++) (inner, math.tan(i / corner * math.pi / 4)),
    ];
  }

  for (var axis = 0; axis < 3; axis++) {
    final u = (axis + 1) % 3, v = (axis + 2) % 3, across = line(inner[u]), up = line(inner[v]);
    for (final side in [1.0, -1.0]) {
      faces.addAll(_grid(up.length - 1, across.length - 1, points.length ~/ 3));
      for (final (pv, nv) in up) {
        for (final (pu, nu) in across) {
          final n = List.filled(3, 0.0), p = List.filled(3, 0.0), long = math.sqrt(1 + nu * nu + nv * nv);
          n[axis] = side / long;
          n[u] = nu / long;
          n[v] = nv / long;
          p[axis] = side * inner[axis];
          p[u] = pu;
          p[v] = pv;
          points.addAll([for (var k = 0; k < 3; k++) p[k] + n[k] * r]);
          normals.addAll(n);
        }
      }
    }
  }
  final [a, b, c] = inner;
  return Surface._(points, normals, faces, (x, y, z) {
    final dx = x.abs() - a, dy = y.abs() - b, dz = z.abs() - c;
    final ox = math.max(0.0, dx), oy = math.max(0.0, dy), oz = math.max(0.0, dz);
    return math.sqrt(ox * ox + oy * oy + oz * oz) + math.min(0.0, math.max(dx, math.max(dy, dz))) - r;
  });
}

Surface _loft(Loft s, double cell) {
  final Loft(:sections, :square, :bumps, :muscles) = s;
  final wide = sections.map((s) => math.max(s[1], s[2])).reduce(math.max);
  // 前後の断面を直線でつないでも形がほとんど変わらない断面は、間引く
  final fine = loftRows(sections, muscles.isNotEmpty ? 12 : bumps.isEmpty ? 5 : 9), around = muscles.isEmpty ? _around(wide, cell) : 96;
  final most = cell * (muscles.isNotEmpty ? 0.12 : bumps.isEmpty ? 1 : 0.6);
  var rows = [fine.first];
  final kept = [0];
  bool straight(int from, int to) {
    final a = fine[from], b = fine[to];
    if ((b[0] - a[0]).abs() > most) return false;
    for (var i = from + 1; i < to; i++) {
      final r = fine[i], t = (r[0] - a[0]) / (b[0] - a[0]);
      for (var k = 1; k < 5; k++) {
        if ((a[k] + (b[k] - a[k]) * t - r[k]).abs() > 0.007 * cell) return false;
      }
    }
    return true;
  }

  for (var from = 0, i = 1; i < fine.length - 1; i++) {
    if (straight(from, i + 1)) continue;
    rows.add(fine[i]);
    kept.add(i);
    from = i;
  }
  rows.add(fine.last);
  kept.add(fine.length - 1);
  // 映り込みがなめらかに流れるよう、法線は間引く前の細かい形から写す
  final smooth = loftSkin(fine, square, bumps, around, muscles);
  LoftMesh skin;
  if (muscles.isEmpty) {
    skin = loftSkin(rows, square, bumps, around);
    for (final (to, from) in kept.indexed) {
      skin.normals.setRange(to * around * 3, (to + 1) * around * 3, smooth.normals, from * around * 3);
    }
  } else {
    skin = _merge(smooth, fine, kept, around, cell);
  }
  final (:points, :normals, :faces) = skin;
  if (rows.last[0] < rows.first[0]) rows = rows.reversed.toList();
  final low = rows.first[0], high = rows.last[0], table = Float64List.fromList([for (final r in rows) ...r]), count = rows.length;
  // 盛り上がりは毎回計算すると重いので、まわりと高さで区切った表から引く
  const turns = 96, tall = 64;
  final swells = muscles.isEmpty ? null : Float32List((turns + 1) * (tall + 1));
  if (swells != null) {
    for (var i = 0; i <= tall; i++) {
      for (var j = 0; j <= turns; j++) {
        swells[i * (turns + 1) + j] = swell(muscles, (j / turns * 2 - 1) * math.pi, low + (high - low) * i / tall);
      }
    }
  }
  double swollen(double a, double y) {
    final u = (a / math.pi + 1) / 2 * turns, v = (y - low) / (high - low) * tall, j = math.min(u.toInt(), turns - 1), i = math.min(v.toInt(), tall - 1);
    final p = u - j, q = v - i, o = i * (turns + 1) + j, n = o + turns + 1;
    return (swells![o] * (1 - p) + swells[o + 1] * p) * (1 - q) + (swells[n] * (1 - p) + swells[n + 1] * p) * q;
  }

  final deep = muscles.fold(0.0, (n, m) => math.max(n, m.push.abs())) * 2; // 盛り上がりが届く範囲
  return Surface._(points, normals, faces, (x, y, z) {
    if (y <= low) return low - y;
    if (y >= high) return y - high;
    var a = 0, b = count - 1;
    while (b - a > 1) {
      final m = (a + b) >> 1;
      table[m * 5] <= y ? a = m : b = m;
    }
    final i = a * 5, j = b * 5, t = (y - table[i]) / (table[j] - table[i]);
    double at(int k) => table[i + k] + (table[j + k] - table[i + k]) * t;
    final rx = at(1), rz = at(2);
    var px = x - at(4);
    var pz = z - at(3);
    if (rx < 1e-6 || rz < 1e-6) return _length(px, pz);
    if (swells != null) {
      final r = _length(px, pz);
      if (r < math.max(rx, rz) * 1.2 + deep && r > math.min(rx, rz) - deep) {
        final k = math.max(0.0, 1 - swollen(math.atan2(px, pz), y) / r);
        px *= k;
        pz *= k;
      }
    }
    final u = (px / rx).abs(), us = square == 2 ? u * u : math.pow(u, square).toDouble();
    if (us < 1 && bumps.isNotEmpty) {
      final front = pz < 0 ? -math.sqrt(1 - us) : math.sqrt(1 - us);
      for (final [bx, by, w, tall, push] in bumps) {
        final dx = (x - bx) / w, dy = (y - by) / tall, d = dx * dx + dy * dy;
        if (d < 1) pz -= push * (1 - d) * (1 - d) * (front * push.sign * 2.5).clamp(0, 1);
      }
    }
    final v = (pz / rz).abs(), sum = us + (square == 2 ? v * v : math.pow(v, square));
    return ((square == 2 ? math.sqrt(sum) : math.pow(sum, 1 / square)) - 1) * math.min(rx, rz);
  });
}

/// 筋肉のある loft の、なだらかな所の三角形をまとめる。筋の所だけが細かく残る。
/// skin は断面 fine に1周 around 個の点を並べた細かい形で、kept はそのうち使う断面。
LoftMesh _merge(LoftMesh skin, List<List<double>> fine, List<int> kept, int around, double cell) {
  final points = Float64List.fromList(skin.points), normals = Float64List.fromList(skin.normals), last = kept.length - 1;
  int id(int r, int c) => kept[r] * around + c % around;
  final used = List.filled(points.length ~/ 3, false), blocks = <(int, int, int, int)>[];
  final far = 1 / math.pow(0.012 * cell, 2), bent = 1 / math.pow(0.12, 2);
  // 四隅から補った位置と法線との差の2乗。1 を超えたら、まとめずに分ける
  double miss(int r0, int r1, int c0, int c1, int r, int c) {
    final p = (r - r0) / (r1 - r0), q = (c - c0) / (c1 - c0), w0 = (1 - p) * (1 - q), w1 = (1 - p) * q, w2 = p * (1 - q), w3 = p * q;
    final a = id(r0, c0) * 3, b = id(r0, c1) * 3, d = id(r1, c0) * 3, e = id(r1, c1) * 3, m = id(r, c) * 3;
    double off(Float64List l) {
      final x = l[m] - l[a] * w0 - l[b] * w1 - l[d] * w2 - l[e] * w3;
      final y = l[m + 1] - l[a + 1] * w0 - l[b + 1] * w1 - l[d + 1] * w2 - l[e + 1] * w3;
      final z = l[m + 2] - l[a + 2] * w0 - l[b + 2] * w1 - l[d + 2] * w2 - l[e + 2] * w3;
      return x * x + y * y + z * z;
    }

    return math.max(off(points) * far, off(normals) * bent);
  }

  bool flat(int r0, int r1, int c0, int c1) {
    for (var r = r0; r <= r1; r++) {
      for (var c = c0; c <= c1; c++) {
        if (miss(r0, r1, c0, c1, r, c) > 1) return false;
      }
    }
    return true;
  }

  void split(int r0, int r1, int c0, int c1) {
    if ((r1 - r0 == 1 && c1 - c0 == 1) || flat(r0, r1, c0, c1)) {
      blocks.add((r0, r1, c0, c1));
      used[id(r0, c0)] = used[id(r0, c1)] = used[id(r1, c0)] = used[id(r1, c1)] = true;
      return;
    }
    // 縦とまわりのうち、差の大きい方を半分にする
    final r = (r0 + r1) >> 1, c = (c0 + c1) >> 1;
    final tall = r1 - r0 == 1 ? -1.0 : math.max(miss(r0, r1, c0, c1, r, c0), miss(r0, r1, c0, c1, r, c1));
    final wide = c1 - c0 == 1 ? -1.0 : math.max(miss(r0, r1, c0, c1, r0, c), miss(r0, r1, c0, c1, r1, c));
    if (tall > wide || (tall == wide && r1 - r0 > c1 - c0)) {
      split(r0, r, c0, c1);
      split(r, r1, c0, c1);
    } else {
      split(r0, r1, c0, c);
      split(r0, r1, c, c1);
    }
  }

  for (var r = 0; r < last; r += 8) {
    for (var c = 0; c < around; c += 8) {
      split(r, math.min(r + 8, last), c, c + 8);
    }
  }
  // となりの細かい所の点も辺に含めて、すき間なく張る。向きは Surface がそろえる
  final faces = <int>[];
  for (final (r0, r1, c0, c1) in blocks) {
    List<int> across(int r) => [for (var c = c0; c <= c1; c++) if (used[id(r, c)]) id(r, c)];
    List<int> along(int c) => [for (var r = r0; r <= r1; r++) if (used[id(r, c)]) id(r, c)];
    final top = across(r0), low = across(r1), left = along(c0), right = along(c1);
    if (r1 - r0 > 1 && c1 - c0 > 1 && top.length + low.length + left.length + right.length > 8) {
      final middle = id((r0 + r1) >> 1, (c0 + c1) >> 1), edge = [...top, ...right.skip(1), ...low.reversed.skip(1), ...left.reversed.skip(1)];
      for (var i = 0; i < edge.length - 1; i++) {
        faces.addAll([middle, edge[i], edge[i + 1]]);
      }
      continue;
    }
    // 向かい合う2本の辺の間を、交互に進みながら張る
    final (a, b) = r1 - r0 == 1 ? (top, low) : (left, right);
    for (var i = 0, j = 0; i < a.length - 1 || j < b.length - 1;) {
      if (j == b.length - 1 || (i < a.length - 1 && (i + 1) * (b.length - 1) <= (j + 1) * (a.length - 1))) {
        faces.addAll([a[i], a[++i], b[j]]);
      } else {
        faces.addAll([a[i], b[j], b[++j]]);
      }
    }
  }
  // 開いた端のふた。点は loftSkin が、中心、1周の順に足している
  var start = fine.length * around;
  for (final r in [0, last]) {
    final [_, x, z, ...] = fine[kept[r]];
    if (x * z < 1e-9) continue;
    final ring = [for (var c = 0; c < around; c++) if (used[id(r, c)]) start + 1 + c];
    for (var i = 0; i < ring.length; i++) {
      faces.addAll([start, ring[i], ring[(i + 1) % ring.length]]);
    }
    start += around + 1;
  }
  // 使わなかった点を捨てて、番号を振り直す
  final moved = Int32List(points.length ~/ 3), p = <double>[], n = <double>[];
  for (final (i, f) in faces.indexed) {
    if (moved[f] == 0) {
      p.addAll([points[f * 3], points[f * 3 + 1], points[f * 3 + 2]]);
      n.addAll([normals[f * 3], normals[f * 3 + 1], normals[f * 3 + 2]]);
      moved[f] = p.length ~/ 3;
    }
    faces[i] = moved[f] - 1;
  }
  return (points: p, normals: n, faces: faces);
}
