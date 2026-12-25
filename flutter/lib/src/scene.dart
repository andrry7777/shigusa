// shigusa: flutter_scene 接続層。flutter_scene に触れるのはこのファイルだけ。
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/widgets.dart' as w;
import 'package:flutter_scene/scene.dart';
import 'package:vector_math/vector_math.dart' as vm;
import 'core.dart' as core;
import 'loft.dart';

vm.Vector3 _v(core.Vec3 v) => vm.Vector3(v.$1, v.$2, v.$3);

Geometry _geometry(core.Shape s) => switch (s) {
  core.Box(:final size, :final round) =>
    round > 0 ? RoundedBoxGeometry(_v(size), radius: round, segments: 6) : CuboidGeometry(_v(size)),
  core.Oval() => SphereGeometry(radius: 1, segments: 48, rings: 24),
  core.Cylinder(:final radius, :final top, :final height) =>
    CylinderGeometry(bottomRadius: radius, topRadius: top, height: height, radialSegments: 48),
  core.Capsule(:final radius, :final height) =>
    CapsuleGeometry(radius: radius, height: math.max(0, height - 2 * radius), capRings: 12),
  core.Loft(:final sections, :final square, :final bumps) => _loft(loftMesh(sections, square, bumps)),
  core.Ring(:final radius, :final tube) =>
    TorusGeometry(radius: radius, tubeRadius: tube, radialSegments: 64, tubularSegments: 20),
};

Geometry _loft(LoftMesh m) => MeshGeometry.fromArrays(
  positions: Float32List.fromList(m.points),
  normals: Float32List.fromList(m.normals),
  indices: m.faces,
);

/// モデルから flutter_scene の Node を作る。update を呼ぶとモデルの今の姿になる。
/// mesh を false にすると形を作らず、位置だけを確かめられる(テスト用)。
({Node node, void Function() update}) toNode(core.Model model, {bool mesh = true}) {
  final updates = <void Function()>[];
  Node build(core.Part part) {
    final node = Node();
    final core.Part(:shape, :pivot, scale: s) = part;
    if (shape != null && mesh) {
      final c = shape.color;
      final material = PhysicallyBasedMaterial()
        ..setBaseColor(Rgba((c >> 16 & 255) / 255, (c >> 8 & 255) / 255, (c & 255) / 255, 1))
        ..metallicFactor = shape.finish.metalness
        ..roughnessFactor = shape.finish.rough;
      final body = Node(mesh: Mesh(_geometry(shape), material))..position = -_v(pivot);
      if (shape is core.Oval) body.scale = _v(shape.radii);
      node.add(body);
    }
    for (final child in part.children) {
      node.add(build(child));
    }
    updates.add(() {
      node.position = _v(part.place);
      final (x, y, z, q) = part.facing;
      node.rotation = vm.Quaternion(x, y, z, q);
      node.scale = vm.Vector3(s.x.value, s.y.value, s.z.value);
    });
    return node;
  }

  final node = build(model.root);
  void update() {
    model.solve();
    for (final u in updates) {
      u();
    }
  }

  update();
  return (node: node, update: update);
}

/// 暗い画面用の、足もとの明かり。中心から外へ向かって消える円。
Node _pool() {
  const rings = 12, around = 48;
  final points = <double>[0, 0, 0], colors = <double>[1, 0.84, 0.72, 0.34], faces = <int>[];
  for (var r = 1; r <= rings; r++) {
    for (var i = 0; i < around; i++) {
      final a = i / around * 2 * math.pi, far = 1.2 * r / rings;
      points.addAll([math.sin(a) * far, 0, math.cos(a) * far]);
      colors.addAll([1, 0.84, 0.72, 0.34 * (0.5 + 0.5 * math.cos(r / rings * math.pi))]);
      final here = 1 + (r - 1) * around + i, next = 1 + (r - 1) * around + (i + 1) % around;
      faces.addAll(r == 1 ? [0, here, next] : [here - around, here, next, here - around, next, next - around]);
    }
  }
  return Node(
    mesh: Mesh(
      MeshGeometry.fromArrays(positions: Float32List.fromList(points), colors: Float32List.fromList(colors), indices: faces),
      UnlitMaterial()..alphaMode = AlphaMode.blend,
    ),
  )..position = vm.Vector3(0, -0.002, 0);
}

/// 光・影・映り込みを用意して、モデルを映す。動いたときだけ描く。
/// dark は暗い画面用で、後ろからの光で体の輪郭を縁取り、足もとを明るくする。
class Stage {
  Stage(this.model, {required bool floor, bool dark = false}) {
    ready = Scene.initializeStaticResources().then((_) {
      if (_disposed) return;
      final (:node, :update) = toNode(model);
      _update = update;
      scene
        ..add(node)
        ..toneMapping = ToneMappingMode.pbrNeutral
        ..environmentIntensity = 1.4
        ..directionalLight = DirectionalLight(
          direction: vm.Vector3(-3, -6, -4), intensity: dark ? 1.4 : 2, castsShadow: true, shadowMaxDistance: 30);
      if (floor) {
        scene.add(Node(mesh: Mesh(PlaneGeometry(width: 40, depth: 40), ShadowCatcherMaterial(shadowIntensity: 0.3, aoStrength: 0))));
      }
      if (dark) {
        if (floor) scene.add(_pool());
        for (final (x, y, z, power) in const [(4.0, 3.0, -3.5, 3.6), (-4.0, 3.0, -3.5, 3.6), (2.5, -3.0, -2.5, 2.4), (-2.5, -3.0, -2.5, 2.4)]) {
          final rim = DirectionalLight(color: vm.Vector3(1, 0.76, 0.58), intensity: power);
          scene.add(Node()..addComponent(DirectionalLightComponent.aimed(rim, vm.Vector3(-x, -y, -z))));
        }
      }
      model.addListener(_changed);
    });
  }
  final core.Model model;
  final scene = Scene();
  final _controller = SceneViewController();
  late final Future<void> ready;
  void Function()? _update;
  bool _disposed = false;

  void _changed() {
    _update?.call();
    if (_controller.isAttached) _controller.requestFrame();
  }

  w.Widget view(core.Vec3 eye, core.Vec3 lookAt) => w.FutureBuilder(
    future: ready,
    builder: (context, done) => done.connectionState != w.ConnectionState.done
        ? const w.SizedBox.expand()
        : SceneView(
            scene,
            controller: _controller,
            renderMode: SceneRenderMode.onDemand,
            camera: PerspectiveCamera(position: _v(eye), target: _v(lookAt)),
          ),
  );

  void dispose() {
    _disposed = true;
    model.removeListener(_changed);
  }
}
