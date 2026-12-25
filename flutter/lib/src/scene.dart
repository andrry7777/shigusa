// shigusa: 計算した三角形を、Flutter の Canvas で画面に描く
import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/widgets.dart';
import 'core.dart';
import 'light.dart' show tileSize;
import 'render.dart';

/// 光・影・映り込みを用意して、モデルを映す。動いたときだけ描く。
/// dark は暗い画面用で、後ろからの光で体の輪郭を縁取り、足もとを明るくする。
class Stage extends ChangeNotifier {
  Stage(this.model, {required this.floor, this.dark = false}) : _renderer = Renderer(model, dark: dark) {
    model.addListener(_changed);
  }
  final Model model;
  final bool floor, dark;
  final Renderer _renderer;
  ui.Image? _samples;
  (Vec3, Vec3, Vec3)? _baked, _wanted;
  bool _busy = false, _disposed = false, _moved = true;

  void _changed() {
    _moved = true;
    notifyListeners();
  }

  Widget view(Vec3 eye, Vec3 lookAt) =>
      RepaintBoundary(child: CustomPaint(painter: _Painter(this, eye, lookAt), size: Size.infinite));

  /// 色見本の画像を作る。できるまでは、前のカメラの向きの色で描く。
  Future<void> _bake(Camera camera) async {
    _wanted = camera.axes;
    if (_busy) return;
    _busy = true;
    while (_wanted != _baked && !_disposed) {
      final axes = _wanted, done = Completer<ui.Image>();
      ui.decodeImageFromPixels(
        _renderer.samples(camera), _renderer.columns * tileSize, _renderer.rows * tileSize, ui.PixelFormat.rgba8888, done.complete);
      final image = await done.future;
      if (_disposed) return image.dispose();
      _samples?.dispose();
      _samples = image;
      _baked = axes;
    }
    _busy = false;
    if (!_disposed) notifyListeners();
  }

  void _paint(Canvas canvas, Size size, Vec3 eye, Vec3 lookAt) {
    if (size.isEmpty) return;
    final camera = Camera(eye, lookAt, size.width, size.height);
    if (camera.axes != _baked) _bake(camera);
    final samples = _samples;
    if (samples == null) return;
    if (_moved) _renderer.pose();
    _moved = false;
    canvas
      ..save()
      ..clipRect(Offset.zero & size);
    if (floor && eye.$2 > 0) {
      if (dark) _glow(canvas, camera);
      final shadow = _renderer.floorShadow(camera);
      if (shadow.isNotEmpty) {
        // 重なっても濃くならないよう、1枚に描いてから薄くする。ふちは、部屋の広い光でぼける分だけぼかす
        final soft = 0.022 * camera.zoom / math.max(0.1, length(add(eye, lookAt, -1)));
        canvas
          ..saveLayer(null, Paint()..color = const Color(0x4d000000)..imageFilter = ui.ImageFilter.blur(sigmaX: soft, sigmaY: soft, tileMode: TileMode.decal))
          ..drawVertices(ui.Vertices.raw(VertexMode.triangles, shadow), BlendMode.dst, Paint()..color = const Color(0xff000000))
          ..restore();
      }
    }
    final paint = Paint()
      ..shader = ImageShader(samples, TileMode.clamp, TileMode.clamp, Matrix4.identity().storage, filterQuality: FilterQuality.low);
    for (final (:points, samples: uv, :colors, :corners) in _renderer.draw(camera)) {
      final vertices = ui.Vertices.raw(VertexMode.triangles, points, textureCoordinates: uv, colors: colors, indices: corners);
      canvas.drawVertices(vertices, BlendMode.modulate, paint);
      vertices.dispose();
    }
    canvas.restore();
  }

  @override
  void dispose() {
    _disposed = true;
    model.removeListener(_changed);
    _samples?.dispose();
    _samples = null;
    super.dispose();
  }
}

/// 暗い画面用の、足もとの明かり。中心から外へ向かって消える円。
void _glow(Canvas canvas, Camera camera) {
  const rings = 12, around = 48;
  final points = <double>[], colors = <int>[], corners = <int>[];
  final (right, up, back) = camera.axes;
  for (var r = 0; r <= rings; r++) {
    for (var i = 0; i < around; i++) {
      final a = i / around * 2 * math.pi, far = 1.2 * r / rings, p = add((math.sin(a) * far, 0, math.cos(a) * far), camera.eye, -1);
      double along(Vec3 v) => p.$1 * v.$1 + p.$2 * v.$2 + p.$3 * v.$3;
      final depth = -along(back);
      if (depth < Camera.near) return; // 明かりの中にカメラがある
      points.addAll([camera.width / 2 + along(right) / depth * camera.zoom, camera.height / 2 - along(up) / depth * camera.zoom]);
      colors.add(Color.from(alpha: 0.34 * (0.5 + 0.5 * math.cos(r / rings * math.pi)), red: 0.94, green: 0.88, blue: 0.83).toARGB32());
      if (r == rings) continue;
      final here = r * around + i, next = r * around + (i + 1) % around;
      corners.addAll([here, here + around, next + around, here, next + around, next]);
    }
  }
  final vertices = ui.Vertices.raw(
    VertexMode.triangles, Float32List.fromList(points), colors: Int32List.fromList(colors), indices: Uint16List.fromList(corners));
  canvas.drawVertices(vertices, BlendMode.dst, Paint());
  vertices.dispose();
}

class _Painter extends CustomPainter {
  _Painter(this.stage, this.eye, this.lookAt) : super(repaint: stage);
  final Stage stage;
  final Vec3 eye, lookAt;
  @override
  void paint(Canvas canvas, Size size) => stage._paint(canvas, size, eye, lookAt);
  @override
  bool shouldRepaint(_Painter old) => old.stage != stage || old.eye != eye || old.lookAt != lookAt;
}
