// モデルを三角形の並びにして、奥から順に並べる。Flutter の描画には、できた並びをそのまま渡せる
import 'dart:math' as math;
import 'dart:typed_data';
import 'core.dart';
import 'light.dart';
import 'mesh.dart';

/// 今の姿勢での、部品ごとの置き場所。root から見た3行4列の行列で、行ごとに並べる。順番は親が先。
List<Float64List> poses(Model model) {
  model.solve();
  final out = <Float64List>[];
  void visit(Part part, Float64List? up) {
    final (x, y, z, w) = part.facing;
    final (px, py, pz) = part.place;
    final a = part.scale.x.value, b = part.scale.y.value, c = part.scale.z.value;
    final own = Float64List.fromList([
      (1 - 2 * (y * y + z * z)) * a, 2 * (x * y - z * w) * b, 2 * (x * z + y * w) * c, px,
      2 * (x * y + z * w) * a, (1 - 2 * (x * x + z * z)) * b, 2 * (y * z - x * w) * c, py,
      2 * (x * z - y * w) * a, 2 * (y * z + x * w) * b, (1 - 2 * (x * x + y * y)) * c, pz, //
    ]);
    final all = up == null ? own : _times(up, own);
    out.add(all);
    for (final child in part.children) {
      visit(child, all);
    }
  }

  visit(model.root, null);
  return out;
}

Float64List _times(Float64List a, Float64List b) => Float64List.fromList([
  for (var r = 0; r < 12; r += 4)
    for (var c = 0; c < 4; c++) a[r] * b[c] + a[r + 1] * b[c + 4] + a[r + 2] * b[c + 8] + (c == 3 ? a[r + 3] : 0),
]);

/// 行列の左3列の余因子。法線を回すのに使い、逆行列にもなる。
Float64List _cofactors(Float64List m) => Float64List.fromList([
  m[5] * m[10] - m[6] * m[9], m[6] * m[8] - m[4] * m[10], m[4] * m[9] - m[5] * m[8],
  m[2] * m[9] - m[1] * m[10], m[0] * m[10] - m[2] * m[8], m[1] * m[8] - m[0] * m[9],
  m[1] * m[6] - m[2] * m[5], m[2] * m[4] - m[0] * m[6], m[0] * m[5] - m[1] * m[4], //
]);

/// カメラ。back は手前の向き。画面の縦は45度分を映す。
class Camera {
  Camera(this.eye, Vec3 lookAt, this.width, this.height) : zoom = height / 2 / math.tan(math.pi / 8) {
    Vec3 unit(Vec3 v, Vec3 other) => length(v) < 1e-9 ? other : add((0, 0, 0), v, 1 / length(v));
    Vec3 cross(Vec3 a, Vec3 b) => (a.$2 * b.$3 - a.$3 * b.$2, a.$3 * b.$1 - a.$1 * b.$3, a.$1 * b.$2 - a.$2 * b.$1);
    final back = unit(add(eye, lookAt, -1), (0, 0, 1)), right = unit(cross((0, 1, 0), back), (1, 0, 0));
    axes = (right, cross(back, right), back);
  }
  final Vec3 eye;
  final double width, height, zoom;
  late final (Vec3, Vec3, Vec3) axes;

  /// これより近い物は描かない。
  static const near = 0.1;
}

/// 描く三角形のひとかたまり。位置、色見本の中の位置、明るさ、頂点番号。
typedef Batch = ({Float32List points, Float32List samples, Int32List colors, Uint16List corners});

/// 増えていく点と三角形の置き場。
class _Pool {
  // 1点につき、世界での x y z、画面での x y、奥行き、色見本の u v、赤 緑 青の明るさ
  static const wide = 11;
  var points = Float64List(wide * 4096), corners = Int32List(3 * 8192), keys = Float32List(8192);
  int count = 0, faces = 0;
  void clear() => count = faces = 0;

  int point() {
    if ((count + 1) * wide > points.length) points = Float64List(points.length * 2)..setAll(0, points);
    return count++;
  }

  void face(int a, int b, int c, double key) {
    if (faces == keys.length) {
      corners = Int32List(corners.length * 2)..setAll(0, corners);
      keys = Float32List(keys.length * 2)..setAll(0, keys);
    }
    corners[faces * 3] = a;
    corners[faces * 3 + 1] = b;
    corners[faces * 3 + 2] = c;
    keys[faces++] = key;
  }

  void move(int from, int to) {
    corners[to * 3] = corners[from * 3];
    corners[to * 3 + 1] = corners[from * 3 + 1];
    corners[to * 3 + 2] = corners[from * 3 + 2];
    keys[to] = keys[from];
  }
}

/// 部品の形1つ。
class _Body {
  _Body(this.part, this.surface, this.pivot, this.tile, this.wide, this.gleam)
    : count = surface.points.length ~/ 3, world = Float64List(surface.points.length);
  final int part, tile, count;

  /// 映り込みのはっきりした面ほど 1 に近い。
  final double gleam;

  /// 色見本の中で使う円の半径。
  final double wide;
  final Surface surface;
  final Vec3 pivot;

  /// 今の姿勢での点の位置と、形を囲む球、形の向きから世界の向きへの行列とその逆。
  final Float64List world;
  late Float64List pose, back;
  double x = 0, y = 0, z = 0, reach = 0, grow = 1;

  /// 画面用の点の番号。まだ作っていなければ -1。
  late final Int32List made = Int32List(count);

  /// 太陽の方を向いた三角形の、faces の中の場所と数。
  late final Int32List lit = Int32List(surface.corners ~/ 3);
  int litCount = 0;
}

/// モデル1つを描くための、使い回す計算。
class Renderer {
  Renderer(this.model, {this.dark = false}) {
    final materials = <(int, Finish, bool), int>{}, parts = <Part>[];
    void visit(Part p) {
      parts.add(p);
      p.children.forEach(visit);
    }

    visit(model.root);
    // 三角形の大きさは、モデルの大きさに合わせる
    final rough = poses(model);
    final low = [double.infinity, double.infinity, double.infinity], high = [-double.infinity, -double.infinity, -double.infinity];
    for (final (i, p) in parts.indexed) {
      if (p.shape == null) continue;
      final r = _reach(p.shape!);
      for (var k = 0; k < 3; k++) {
        low[k] = math.min(low[k], rough[i][k * 4 + 3] - r);
        high[k] = math.max(high[k], rough[i][k * 4 + 3] + r);
      }
    }
    final size = math.max(1e-6, [for (var k = 0; k < 3; k++) high[k] - low[k]].reduce(math.max));
    _cell = size / 34;
    for (final (i, p) in parts.indexed) {
      final s = p.shape;
      if (s == null) continue;
      final surface = Surface(s, _cell), thin = [for (var k = 0; k < 3; k++) surface.high[k] - surface.low[k]].reduce(math.min) < _cell;
      final tile = materials.putIfAbsent((s.color, s.finish, thin), () => materials.length);
      _bodies.add(_Body(i, surface, p.pivot, tile, tileReach(thin), ((0.8 - s.finish.rough) / 0.4).clamp(0, 1)));
    }
    this.materials = materials.keys.toList();
    columns = math.max(1, math.sqrt(materials.length).ceil());
    rows = math.max(1, (materials.length / columns).ceil());
    _shade = Float32List(columns * rows * tileSize * tileSize * 3);
  }

  final Model model;
  final bool dark;
  late final List<(int, Finish, bool)> materials;

  /// 色見本を縦横に並べた数。
  late final int columns, rows;
  late Float32List _shade;
  final _bodies = <_Body>[];

  /// 三角形の辺の、およその長さ。
  late final double _cell;
  final _pool = _Pool(), _next = _Pool();
  static const _shadowSize = 128;
  final _shadow = Float32List(_shadowSize * _shadowSize);

  static double _reach(Shape s) => switch (s) {
    Box(:final size) => length(size) / 2,
    Oval(radii: (final x, final y, final z)) => math.max(x, math.max(y, z)),
    Cylinder(:final radius, :final top, :final height) => math.max(math.max(radius, top), height / 2),
    Capsule(:final height) => height / 2,
    Ring(:final radius, :final tube) => radius + tube,
    Loft(:final sections) => sections.map((s) => math.max(s[0].abs(), math.max(s[1], s[2]))).reduce(math.max),
  };

  /// 全部の材質の色見本を、1枚の画像にする。カメラの向きが変わったら作り直す。
  Uint8List samples(Camera camera) {
    final stride = columns * tileSize, pixels = Uint8List(stride * rows * tileSize * 4);
    final tile = Uint8List(tileSize * tileSize * 4), shade = Float32List(tileSize * tileSize * 3), all = Float32List(_shade.length);
    for (final (i, (color, finish, thin)) in materials.indexed) {
      bake(color, finish, thin, dark, camera.axes, tile, shade, 0, tileSize);
      for (var r = 0; r < tileSize; r++) {
        final to = ((i ~/ columns) * tileSize + r) * stride + (i % columns) * tileSize, from = r * tileSize;
        pixels.setRange(to * 4, (to + tileSize) * 4, tile, from * 4);
        all.setRange(to * 3, (to + tileSize) * 3, shade, from * 3);
      }
    }
    _shade = all;
    return pixels;
  }

  /// 今の姿勢を計算する。描く前に1回呼ぶ。
  void pose() {
    final all = poses(model);
    for (final b in _bodies) {
      final s = b.surface, m = Float64List.fromList(all[b.part]);
      final (px, py, pz) = b.pivot;
      for (var r = 0; r < 12; r += 4) {
        m[r + 3] -= m[r] * px + m[r + 1] * py + m[r + 2] * pz;
      }
      final c = _cofactors(m), det = m[0] * c[0] + m[1] * c[1] + m[2] * c[2];
      b
        ..pose = m
        ..back = c
        ..grow = det.abs() < 1e-12 ? 0 : 1 / det;
      final p = s.points, w = b.world;
      for (var i = 0; i < p.length; i += 3) {
        final x = p[i], y = p[i + 1], z = p[i + 2];
        w[i] = m[0] * x + m[1] * y + m[2] * z + m[3];
        w[i + 1] = m[4] * x + m[5] * y + m[6] * z + m[7];
        w[i + 2] = m[8] * x + m[9] * y + m[10] * z + m[11];
      }
      final x = (s.low[0] + s.high[0]) / 2, y = (s.low[1] + s.high[1]) / 2, z = (s.low[2] + s.high[2]) / 2;
      b
        ..x = m[0] * x + m[1] * y + m[2] * z + m[3]
        ..y = m[4] * x + m[5] * y + m[6] * z + m[7]
        ..z = m[8] * x + m[9] * y + m[10] * z + m[11];
      var far = 0.0;
      for (var i = 0; i < w.length; i += 3) {
        final dx = w[i] - b.x, dy = w[i + 1] - b.y, dz = w[i + 2] - b.z;
        far = math.max(far, dx * dx + dy * dy + dz * dz);
      }
      b.reach = math.sqrt(far);
    }
    _castShadow();
  }

  // ---- 太陽から見た奥行きの表。体の一部がほかの部分に落とす影に使う ----
  static final _sunRight = _norm((sun.$3, 0, -sun.$1)), _sunUp = _cross(sun, _sunRight);
  static Vec3 _norm(Vec3 v) => add((0, 0, 0), v, 1 / length(v));
  static Vec3 _cross(Vec3 a, Vec3 b) => (a.$2 * b.$3 - a.$3 * b.$2, a.$3 * b.$1 - a.$1 * b.$3, a.$1 * b.$2 - a.$2 * b.$1);
  double _left = 0, _bottom = 0, _fine = 1, _size = 1;

  void _castShadow() {
    final (rx, _, rz) = _sunRight;
    final (ux, uy, uz) = _sunUp;
    final (sx, sy, sz) = sun;
    var left = double.infinity, right = -left, bottom = left, top = -left;
    for (final b in _bodies) {
      final x = b.x * rx + b.z * rz, y = b.x * ux + b.y * uy + b.z * uz;
      left = math.min(left, x - b.reach);
      right = math.max(right, x + b.reach);
      bottom = math.min(bottom, y - b.reach);
      top = math.max(top, y + b.reach);
    }
    if (_bodies.isEmpty) return;
    _size = math.max(1e-6, math.max(right - left, top - bottom));
    _left = left;
    _bottom = bottom;
    _fine = (_shadowSize - 1) / _size;
    _shadow.fillRange(0, _shadow.length, double.negativeInfinity);
    for (final b in _bodies) {
      final w = b.world, f = b.surface.faces;
      final flip = b.grow < 0 ? -1 : 1;
      b.litCount = 0;
      for (var i = 0; i < b.surface.corners; i += 3) {
        final a = f[i] * 3, c = f[i + 1] * 3, d = f[i + 2] * 3;
        final ax = ((w[a] * rx + w[a + 2] * rz) - left) * _fine, ay = ((w[a] * ux + w[a + 1] * uy + w[a + 2] * uz) - bottom) * _fine;
        final bx = ((w[c] * rx + w[c + 2] * rz) - left) * _fine, by = ((w[c] * ux + w[c + 1] * uy + w[c + 2] * uz) - bottom) * _fine;
        final cx = ((w[d] * rx + w[d + 2] * rz) - left) * _fine, cy = ((w[d] * ux + w[d + 1] * uy + w[d + 2] * uz) - bottom) * _fine;
        final area = (bx - ax) * (cy - ay) - (by - ay) * (cx - ax);
        if (area * flip <= 1e-9) continue;
        b.lit[b.litCount++] = i;
        final x0 = math.min(ax, math.min(bx, cx)).ceil(), x1 = math.max(ax, math.max(bx, cx)).floor();
        final y0 = math.min(ay, math.min(by, cy)).ceil(), y1 = math.max(ay, math.max(by, cy)).floor();
        if (x0 > x1 || y0 > y1) continue;
        final az = w[a] * sx + w[a + 1] * sy + w[a + 2] * sz, bz = w[c] * sx + w[c + 1] * sy + w[c + 2] * sz, cz = w[d] * sx + w[d + 1] * sy + w[d + 2] * sz;
        for (var y = y0; y <= y1; y++) {
          for (var x = x0; x <= x1; x++) {
            final k = ((x - ax) * (cy - ay) - (y - ay) * (cx - ax)) / area, l = ((bx - ax) * (y - ay) - (by - ay) * (x - ax)) / area;
            if (k < 0 || l < 0 || k + l > 1) continue;
            final z = az + k * (bz - az) + l * (cz - az), at = y * _shadowSize + x;
            if (z > _shadow[at]) _shadow[at] = z;
          }
        }
      }
    }
  }

  /// 太陽が隠れている割合。0〜1。
  double _covered(double x, double y, double z) {
    final (rx, _, rz) = _sunRight;
    final (ux, uy, uz) = _sunUp;
    final (sx, sy, sz) = sun;
    final u = ((x * rx + z * rz) - _left) * _fine, v = ((x * ux + y * uy + z * uz) - _bottom) * _fine;
    final d = x * sx + y * sy + z * sz + _size * 0.01, i = u.floor(), j = v.floor(), a = u - i, b = v - j;
    double hit(int i, int j) => i < 0 || j < 0 || i >= _shadowSize || j >= _shadowSize || _shadow[j * _shadowSize + i] <= d ? 0 : 1;
    // まわりの4×4点を、近さで重みをつけてならす
    var sum = 0.0;
    for (var q = -1; q <= 2; q++) {
      final wide = q == -1 ? 1 - b : q == 2 ? b : 1.0;
      sum += wide * ((1 - a) * hit(i - 1, j + q) + hit(i, j + q) + hit(i + 1, j + q) + a * hit(i + 2, j + q));
    }
    return sum / 9;
  }

  /// 床(高さ0)に落ちる影の、画面での三角形。
  Float32List floorShadow(Camera camera) {
    final (right, up, back) = camera.axes;
    final (ex, ey, ez) = camera.eye;
    // 床に近い部分の影は、少し奥へずらす。ぼかした影が足の手前にはみ出さない
    final lift = 0.8 * _cell;
    var out = Float32List(6 * 1024), n = 0;
    for (final b in _bodies) {
      final w = b.world, f = b.surface.faces;
      face:
      for (var m = 0; m < b.litCount; m++) {
        final i = b.lit[m];
        if (n + 6 > out.length) out = Float32List(out.length * 2)..setAll(0, out);
        for (var k = 0; k < 3; k++) {
          final a = f[i + k] * 3, drop = math.max(lift, w[a + 1]) / sun.$2;
          final x = w[a] - sun.$1 * drop - ex, y = -ey, z = w[a + 2] - sun.$3 * drop - ez;
          final depth = -(x * back.$1 + y * back.$2 + z * back.$3);
          if (depth < Camera.near) continue face;
          out[n + k * 2] = camera.width / 2 + (x * right.$1 + y * right.$2 + z * right.$3) / depth * camera.zoom;
          out[n + k * 2 + 1] = camera.height / 2 - (x * up.$1 + y * up.$2 + z * up.$3) / depth * camera.zoom;
        }
        n += 6;
      }
    }
    return Float32List.sublistView(out, 0, n);
  }

  // ---- 画面に描く三角形 ----
  List<Batch> draw(Camera camera) {
    final (right, up, back) = camera.axes;
    final (ex, ey, ez) = camera.eye;
    final done = _next..clear();
    const wide = _Pool.wide, half = tileSize / 2;
    void project(Float64List p, int o) {
      final x = p[o] - ex, y = p[o + 1] - ey, z = p[o + 2] - ez;
      final depth = -(x * back.$1 + y * back.$2 + z * back.$3), k = camera.zoom / math.max(depth, 1e-6);
      p[o + 3] = camera.width / 2 + (x * right.$1 + y * right.$2 + z * right.$3) * k;
      p[o + 4] = camera.height / 2 - (x * up.$1 + y * up.$2 + z * up.$3) * k;
      p[o + 5] = depth;
    }

    final stride = columns * tileSize;
    for (final (me, b) in _bodies.indexed) {
      final pool = _pool..clear(), w = b.world, c = b.back, normals = b.surface.normals, f = b.surface.faces;
      final flip = b.grow < 0 ? -1.0 : 1.0;
      final left = (b.tile % columns) * tileSize + half, top = (b.tile ~/ columns) * tileSize + half;
      b.made.fillRange(0, b.count, -1);
      int point(int i) {
        if (b.made[i] >= 0) return b.made[i];
        final at = pool.point(), p = pool.points, o = at * wide, j = i * 3;
        final x = p[o] = w[j], y = p[o + 1] = w[j + 1], z = p[o + 2] = w[j + 2];
        project(p, o);
        final a = normals[j] * flip, d = normals[j + 1] * flip, e = normals[j + 2] * flip;
        var nx = c[0] * a + c[1] * d + c[2] * e, ny = c[3] * a + c[4] * d + c[5] * e, nz = c[6] * a + c[7] * d + c[8] * e;
        final n = 1 / math.max(1e-12, math.sqrt(nx * nx + ny * ny + nz * nz));
        nx *= n;
        ny *= n;
        nz *= n;
        // 太陽の影は本当の面の向きで決め、色は、画面の端でも映り込みがずれない向きで引く
        final off = _size * 0.01, lit = nx * sun.$1 + ny * sun.$2 + nz * sun.$3, sx = x + nx * off, sy = y + ny * off, sz = z + nz * off;
        var vx = ex - x, vy = ey - y, vz = ez - z;
        final far = 1 / math.max(1e-9, math.sqrt(vx * vx + vy * vy + vz * vz));
        vx *= far;
        vy *= far;
        vz *= far;
        // 真ん中では映り込む向きを、ふちでは見える角度を、カメラの正面から見たときとそろえる
        final nv = nx * vx + ny * vy + nz * vz, twice = 2 * math.max(0.0, nv);
        final hx = nx * twice - vx + back.$1, hy = ny * twice - vy + back.$2, hz = nz * twice - vz + back.$3;
        final edge = math.pow(1 - nv.clamp(0.0, 1.0), 4 + 4 * b.gleam).toDouble(), gleam = b.gleam * (1 - edge), own = (1 - b.gleam) * (1 - edge);
        final h = gleam / math.max(1e-9, math.sqrt(hx * hx + hy * hy + hz * hz));
        final mx = vx + back.$1, my = vy + back.$2, mz = vz + back.$3;
        final turn = -edge * (mx * nx + my * ny + mz * nz) / math.max(1e-6, 1 + vx * back.$1 + vy * back.$2 + vz * back.$3), stay = own + edge, face = 2 * nv * edge;
        nx = nx * stay + hx * h + mx * turn + back.$1 * face;
        ny = ny * stay + hy * h + my * turn + back.$2 * face;
        nz = nz * stay + hz * h + mz * turn + back.$3 * face;
        final one = 1 / math.max(1e-9, math.sqrt(nx * nx + ny * ny + nz * nz));
        nx *= one;
        ny *= one;
        nz *= one;
        final facing = nx * back.$1 + ny * back.$2 + nz * back.$3, k = half * b.wide / math.sqrt(2 * math.max(0.8, 1 + facing));
        final u = p[o + 6] = left + ((nx * right.$1 + ny * right.$2 + nz * right.$3) * k).clamp(-half + 1, half - 1);
        final v = p[o + 7] = top - ((nx * up.$1 + ny * up.$2 + nz * up.$3) * k).clamp(-half + 1, half - 1);
        p[o + 8] = p[o + 9] = p[o + 10] = 1;
        if (lit > 0) {
          final hidden = _covered(sx, sy, sz);
          if (hidden > 0) {
            final s = (v.toInt() * stride + u.toInt()) * 3;
            for (var k = 0; k < 3; k++) {
              p[o + 8 + k] = 1 - hidden * (1 - _shade[s + k]);
            }
          }
        }
        return b.made[i] = at;
      }

      for (var i = 0; i < b.surface.corners; i += 3) {
        // 裏を向いた三角形は、点を作る前に省く
        final a = f[i] * 3, d = f[i + 1] * 3, e = f[i + 2] * 3;
        final ux = w[d] - w[a], uy = w[d + 1] - w[a + 1], uz = w[d + 2] - w[a + 2];
        final vx = w[e] - w[a], vy = w[e + 1] - w[a + 1], vz = w[e + 2] - w[a + 2];
        final see = (uy * vz - uz * vy) * (ex - w[a]) + (uz * vx - ux * vz) * (ey - w[a + 1]) + (ux * vy - uy * vx) * (ez - w[a + 2]);
        if (see * flip <= 0) continue;
        pool.face(point(f[i]), point(f[i + 1]), point(f[i + 2]), 0);
      }
      for (final (other, o) in _bodies.indexed) {
        if (other != me && pool.faces > 0) _cut(pool, b, o, other < me, project);
      }
      final p = pool.points;
      _moved.fillRange(0, math.min(_moved.length, pool.count), -1);
      if (_moved.length < pool.count) _moved = Int32List(pool.count * 2)..fillRange(0, pool.count * 2, -1);
      int keep(int i) {
        if (_moved[i] >= 0) return _moved[i];
        final at = done.point(), to = done.points, o = at * wide, x = i * wide;
        for (var k = 0; k < wide; k++) {
          to[o + k] = p[x + k];
        }
        return _moved[i] = at;
      }

      for (var i = 0; i < pool.faces; i++) {
        final a = pool.corners[i * 3], d = pool.corners[i * 3 + 1], e = pool.corners[i * 3 + 2];
        final x = p[a * wide + 5], y = p[d * wide + 5], z = p[e * wide + 5];
        if (x < Camera.near || y < Camera.near || z < Camera.near) continue;
        done.face(keep(a), keep(d), keep(e), (x + y + z) / 3 + pool.keys[i]);
      }
    }
    return _batches(done);
  }

  var _outside = Float64List(4096);
  var _moved = Int32List(4096);

  /// a の三角形のうち、b の中に隠れる所を切り取る。境目はぴったりの線になる。
  void _cut(_Pool a, _Body body, _Body b, bool first, void Function(Float64List, int) project) {
    if (b.grow == 0) return;
    // 囲む球どうしと、b を囲む箱で、離れている相手を先に省く
    final dx = body.x - b.x, dy = body.y - b.y, dz = body.z - b.z, gap = body.reach + b.reach;
    if (dx * dx + dy * dy + dz * dz >= gap * gap) return;
    final m = b.pose, c = b.back, g = b.grow, s = b.surface;
    // 世界の位置を b から見た位置に直す行列
    final xx = c[0] * g, xy = c[3] * g, xz = c[6] * g, yx = c[1] * g, yy = c[4] * g, yz = c[7] * g, zx = c[2] * g, zy = c[5] * g, zz = c[8] * g;
    final ox = m[3], oy = m[7], oz = m[11];
    final lowX = s.low[0], lowY = s.low[1], lowZ = s.low[2], highX = s.high[0], highY = s.high[1], highZ = s.high[2];
    double beyond(double v, double low, double high) => v < low ? low - v : v > high ? v - high : 0;
    final bx = beyond(xx * (body.x - ox) + xy * (body.y - oy) + xz * (body.z - oz), lowX, highX) / math.sqrt(xx * xx + xy * xy + xz * xz);
    final by = beyond(yx * (body.x - ox) + yy * (body.y - oy) + yz * (body.z - oz), lowY, highY) / math.sqrt(yx * yx + yy * yy + yz * yz);
    final bz = beyond(zx * (body.x - ox) + zy * (body.y - oy) + zz * (body.z - oz), lowZ, highZ) / math.sqrt(zx * zx + zy * zy + zz * zz);
    if (math.max(bx, math.max(by, bz)) >= body.reach) return;

    const wide = _Pool.wide;
    if (_outside.length < a.count) _outside = Float64List(a.count * 2);
    var far = _outside;
    final outside = s.outside;
    // 境目の線は、2つのうち先の部品の切り口だけで決める。もう一方は少し多めに残し、わずかに奥へ置く
    final tie = first ? 1e-3 * _size : 0.0, behind = first ? math.min(0.012 * _size, 0.1 * math.min(body.reach, b.reach)) : 0.0, edge = 2 * tie;
    double measure(double wx, double wy, double wz) {
      final x = wx - ox, y = wy - oy, z = wz - oz;
      return outside(xx * x + xy * y + xz * z, yx * x + yy * y + yz * z, zx * x + zy * y + zz * z) + tie;
    }

    var inside = false, near = false;
    final shortest = math.max(0.6 * b.reach, 0.6 * _cell), small = b.reach < 2 * _cell, reach = b.reach + (small ? 1.5 * _cell : 0);
    final from = a.points, count = a.count;
    for (var i = 0, o = 0; i < count; i++, o += wide) {
      final x = from[o] - ox, y = from[o + 1] - oy, z = from[o + 2] - oz;
      final lx = xx * x + xy * y + xz * z, ly = yx * x + yy * y + yz * z, lz = zx * x + zy * y + zz * z;
      // 箱の外にある点の距離は、切るときまで計算しない
      if (lx < lowX || lx > highX || ly < lowY || ly > highY || lz < lowZ || lz > highZ) {
        final x = from[o] - b.x, y = from[o + 1] - b.y, z = from[o + 2] - b.z;
        if (x * x + y * y + z * z > reach * reach) {
          far[i] = double.infinity;
        } else {
          far[i] = _near;
          near = true;
        }
        continue;
      }
      near = true;
      if ((far[i] = outside(lx, ly, lz) + tie) < 0) inside = true;
    }
    if (!inside && !(small && near)) return;
    int middle(int i, int j, double t) {
      final at = a.point(), p = a.points, o = at * wide, x = i * wide, y = j * wide;
      if (at >= far.length) far = _outside = Float64List(at * 2)..setAll(0, far);
      for (var k = 0; k < wide; k++) {
        p[o + k] = t == 0.5 ? (p[x + k] + p[y + k]) / 2 : p[x + k] + (p[y + k] - p[x + k]) * t;
      }
      project(p, o);
      return at;
    }

    // 辺の上で、b の表面からの距離が 0 になる点を探す
    int between(int i, int j) {
      final p = a.points, x = i * wide, y = j * wide;
      if (far[i] >= _near) far[i] = math.max(0, measure(p[x], p[x + 1], p[x + 2]));
      if (far[j] >= _near) far[j] = math.max(0, measure(p[y], p[y + 1], p[y + 2]));
      var from = 0.0, to = 1.0, u = far[i], v = far[j], t = u == v ? 0.5 : u / (u - v);
      for (var n = 0; n < 4; n++) {
        final d = measure(p[x] + (p[y] - p[x]) * t, p[x + 1] + (p[y + 1] - p[x + 1]) * t, p[x + 2] + (p[y + 2] - p[x + 2]) * t);
        if (d.abs() < 1.5e-4 * _size) break;
        if ((d < 0) == (u < 0)) {
          from = t;
          u = d;
          v /= 2;
        } else {
          to = t;
          v = d;
          u /= 2;
        }
        t = from + (to - from) * u / (u - v);
      }
      final at = middle(i, j, t);
      far[at] = 0;
      return at;
    }

    // 三角形を b の表面で切り、外側を残す。
    // 切り口に背景がのぞかないよう、切れた三角形の内側は捨てずに奥へずらし、b の下に敷く
    void cut(int i, int j, int k, double key) {
      final x = far[i] >= 0, y = far[j] >= 0, z = far[k] >= 0;
      if (x && y && z) return a.face(i, j, k, key);
      if (!x && !y && !z) return;
      // 1つだけ違う側にある頂点を i に回す
      if (y != x && y != z) return cut(j, k, i, key);
      if (z != x && z != y) return cut(k, i, j, key);
      final p = between(i, j), q = between(i, k), over = key + behind, under = key + 0.05 * _size;
      a
        ..face(i, p, q, x ? over : under)
        ..face(p, j, k, x ? under : over)
        ..face(p, k, q, x ? under : over);
    }

    // b より大きな三角形は、b の丸みに沿って切れるよう、b の近くの長い辺を先に半分ずつにする。
    // 辺ごとに決めるので、となりの三角形とも同じ点で分かれる
    void halve(int i, int j, int k, double key, void Function(int, int, int, double) next) {
      final at = middle(i, j, 0.5), p = a.points, o = at * wide;
      far[at] = measure(p[o], p[o + 1], p[o + 2]);
      next(i, at, k, key);
      next(at, j, k, key);
    }

    double long(int i, int j) {
      final p = a.points, x = i * wide, y = j * wide, dx = p[x] - p[y], dy = p[x + 1] - p[y + 1], dz = p[x + 2] - p[y + 2];
      final d = math.sqrt(dx * dx + dy * dy + dz * dz);
      if (d < shortest) return 0;
      final mx = (p[x] + p[y]) / 2, my = (p[x + 1] + p[y + 1]) / 2, mz = (p[x + 2] + p[y + 2]) / 2;
      final hx = mx - b.x, hy = my - b.y, hz = mz - b.z, near = b.reach + d / 2;
      if (hx * hx + hy * hy + hz * hz >= near * near) return 0;
      return measure(mx, my, mz).abs() < d / 2 ? d : 0;
    }

    void refine(int i, int j, int k, double key) {
      final x = long(i, j), y = long(j, k), z = long(k, i);
      if (x == 0 && y == 0 && z == 0) return cut(i, j, k, key);
      if (y > x && y >= z) return halve(j, k, i, key, refine);
      if (z > x) return halve(k, i, j, key, refine);
      halve(i, j, k, key, refine);
    }

    // 触れない三角形はそのまま残し、切った三角形は最後に足して、空いた所を末尾で埋める
    var old = a.faces;
    for (var n = 0; n < old;) {
      final i = a.corners[n * 3], j = a.corners[n * 3 + 1], k = a.corners[n * 3 + 2], x = far[i], y = far[j], z = far[k];
      final apart = x >= 0 && y >= 0 && z >= 0, distant = x == double.infinity && y == double.infinity && z == double.infinity;
      if (distant || apart && !(small && (long(i, j) > 0 || long(j, k) > 0 || long(k, i) > 0))) {
        if (first && (x < edge || y < edge || z < edge)) a.keys[n] += behind;
        n++;
        continue;
      }
      final key = a.keys[n];
      a
        ..move(--old, n)
        ..move(--a.faces, old);
      if (small) {
        refine(i, j, k, key);
      } else {
        cut(i, j, k, key);
      }
    }
  }

  /// 囲む箱の外にあり、距離をまだ計算していない点の印。
  static const _near = 1e300;

  static const _steps = 1 << 15;
  final _tally = Int32List(_steps + 1);
  var _local = Int32List(0), _stamp = Int32List(0);

  /// 奥から順に並べ、一度に渡せる数(65,536点)ごとに分ける。
  List<Batch> _batches(_Pool p) {
    if (p.faces == 0) return const [];
    const wide = _Pool.wide;
    var low = double.infinity, high = -low;
    for (var i = 0; i < p.faces; i++) {
      low = math.min(low, p.keys[i]);
      high = math.max(high, p.keys[i]);
    }
    final fine = (_steps - 1) / math.max(1e-9, high - low), order = Int32List(p.faces);
    int slot(int i) => ((high - p.keys[i]) * fine).toInt();
    _tally.fillRange(0, _tally.length, 0);
    for (var i = 0; i < p.faces; i++) {
      _tally[slot(i) + 1]++;
    }
    for (var i = 1; i < _tally.length; i++) {
      _tally[i] += _tally[i - 1];
    }
    for (var i = 0; i < p.faces; i++) {
      order[_tally[slot(i)]++] = i;
    }
    if (_local.length < p.count) {
      _local = Int32List(p.count * 2);
      _stamp = Int32List(p.count * 2);
    }
    _stamp.fillRange(0, _stamp.length, -1);
    final out = <Batch>[];
    for (var from = 0; from < p.faces;) {
      final most = math.min(65536, p.count + 2), points = Float32List(most * 2), samples = Float32List(most * 2), colors = Int32List(most);
      final corners = Uint16List((p.faces - from) * 3), id = out.length;
      var n = 0, used = 0;
      while (from < p.faces && n + 3 <= most) {
        final f = order[from++] * 3;
        for (var k = 0; k < 3; k++) {
          final v = p.corners[f + k];
          if (_stamp[v] != id) {
            _stamp[v] = id;
            _local[v] = n;
            final o = v * wide;
            points[n * 2] = p.points[o + 3];
            points[n * 2 + 1] = p.points[o + 4];
            samples[n * 2] = p.points[o + 6];
            samples[n * 2 + 1] = p.points[o + 7];
            colors[n++] = 0xff000000 | (p.points[o + 8] * 255).round() << 16 | (p.points[o + 9] * 255).round() << 8 | (p.points[o + 10] * 255).round();
          }
          corners[used++] = _local[v];
        }
      }
      out.add((
        points: Float32List.sublistView(points, 0, n * 2), samples: Float32List.sublistView(samples, 0, n * 2),
        colors: Int32List.sublistView(colors, 0, n), corners: Uint16List.sublistView(corners, 0, used), //
      ));
    }
    return out;
  }
}
