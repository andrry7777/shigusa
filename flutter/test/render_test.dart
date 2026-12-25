import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shigusa/shigusa.dart';
import 'package:shigusa/src/mesh.dart';

class Shapes extends Model {
  Shapes(List<(Shape, Vec3)> shapes) {
    for (final (shape, at) in shapes) {
      part(shape, at: at);
    }
  }
}

/// 200×200 の画面に描いて、(横, 縦) の色を答える関数を返す。
Future<Color Function(int x, int y)> draw(WidgetTester t, Model model, {bool floor = false, Vec3 eye = (0, 0, 4), Vec3 lookAt = (0, 0, 0)}) async {
  t.view
    ..physicalSize = const Size(200, 200)
    ..devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final key = GlobalKey();
  late final ByteData data;
  await t.runAsync(() async {
    await t.pumpWidget(RepaintBoundary(
      key: key,
      child: Directionality(textDirection: TextDirection.ltr, child: ColoredBox(color: const Color(0xffffffff), child: ModelView(model: model, floor: floor, eye: eye, lookAt: lookAt))),
    ));
    await Future<void>.delayed(const Duration(milliseconds: 300)); // 色見本の画像ができるのを待つ
    await t.pump();
    final image = await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage();
    data = (await image.toByteData())!;
  });
  return (x, y) {
    final at = (y * 200 + x) * 4;
    return Color.fromARGB(data.getUint8(at + 3), data.getUint8(at), data.getUint8(at + 1), data.getUint8(at + 2));
  };
}

final red = isA<Color>().having((c) => c.r - math.max(c.g, c.b), '赤さ', greaterThan(0.2));
final blue = isA<Color>().having((c) => c.b - math.max(c.r, c.g), '青さ', greaterThan(0.2));
const white = Color(0xffffffff);

void main() {
  testWidgets('金属には、明るい照明と暗い壁がはっきり映り込む。つやのない面は、なめらかに明るさが変わる', (t) async {
    Future<(double, double)> range(Finish finish) async {
      final at = await draw(t, Shapes([(Oval((1, 1, 1), color: 0xc0c0c0, finish: finish), (0, 0, 0))]));
      final light = [
        for (var y = 60; y <= 140; y += 4)
          for (var x = 60; x <= 140; x += 4) at(x, y).computeLuminance(),
      ];
      return (light.reduce(math.min), light.reduce(math.max));
    }

    final (metalDark, metalBright) = await range(Finish.metal);
    final (softDark, softBright) = await range(Finish.soft);
    expect(metalBright, greaterThan(0.75));
    expect(metalDark, lessThan(0.15));
    expect(softBright - softDark, lessThan(metalBright - metalDark - 0.2));
  });

  tearDown(engine.stopAll);

  const body = [[0.0, 0.0, 0.0], [0.1, 0.3, 0.2], [0.6, 0.4, 0.3, 0.05], [1.0, 0.2, 0.2]];
  final shapes = <String, Shape>{
    '箱': const Box((1, 0.6, 0.4)),
    '丸い箱': const Box((1, 0.6, 0.4), round: 0.1),
    '球': const Oval((0.5, 0.3, 0.4)),
    '円すい': const Cylinder(0.4, 1, top: 0),
    'カプセル': const Capsule(0.2, 1),
    '輪': const Ring(0.5, 0.1),
    'loft': const Loft([[0, 0, 0], [0.1, 0.3, 0.2], [0.6, 0.4, 0.3, 0.05], [1, 0.2, 0.2]], square: 2.4, bumps: [[0.1, 0.5, 0.2, 0.2, 0.05]]),
    '筋肉のある loft': const Loft(body, muscles: [Muscle(30, 0.5, 40, 0.2, 0.05), Muscle(180, 0.5, 12, 0.3, -0.03)]),
  };
  for (final MapEntry(key: name, value: shape) in shapes.entries) {
    test('$name: 点は表面にあり、三角形は外を向いてすき間なく閉じる', () {
      final s = Surface(shape, 0.08), p = s.points, edges = <(String, String), int>{};
      String place(int i) => [for (var k = 0; k < 3; k++) (p[i * 3 + k] * 1e6).round()].join(',');
      for (var i = 0; i < p.length; i += 3) {
        expect(s.outside(p[i], p[i + 1], p[i + 2]).abs(), lessThan(0.004));
      }
      for (var i = 0; i < s.corners; i += 3) {
        final [a, b, c] = [for (var k = 0; k < 3; k++) s.faces[i + k]];
        for (final (from, to) in [(a, b), (b, c), (c, a)]) {
          edges.update((place(from), place(to)), (n) => n + 1, ifAbsent: () => 1);
        }
        double middle(int k) => (p[a * 3 + k] + p[b * 3 + k] + p[c * 3 + k]) / 3;
        double normal(int k) => s.normals[a * 3 + k] + s.normals[b * 3 + k] + s.normals[c * 3 + k];
        double at(double d) => s.outside(middle(0) + normal(0) * d, middle(1) + normal(1) * d, middle(2) + normal(2) * d);
        expect(at(0.01), greaterThan(at(-0.01)));
      }
      // どの辺も、となりの三角形が逆向きに1回ずつ使う
      for (final (from, to) in edges.keys) {
        expect(edges[(to, from)], edges[(from, to)]);
      }
    });
  }

  testWidgets('手前の部品が奥の部品を隠す', (t) async {
    final parts = [(const Box((1, 1, 0.2), color: 0xd02020), (0.0, 0.0, 0.6)), (const Box((1.8, 0.4, 0.2), color: 0x2030d0), (0.0, 0.0, 0.0))];
    final front = await draw(t, Shapes(parts));
    expect(front(100, 100), red);
    expect(front(155, 100), blue);
    expect(front(100, 20), white);
    final back = await draw(t, Shapes(parts), eye: (0, 0, -4));
    expect(back(100, 100), blue);
    expect(back(100, 125), red);
  });

  testWidgets('重なった部品は、外に出ている所だけが見える', (t) async {
    // 大きな面から、小さな球が少しだけ出ている
    final color = await draw(t, Shapes([(const Box((2, 2, 1), color: 0x2030d0), (0, 0, 0)), (const Sphere(0.2, color: 0xd02020), (0, 0, 0.42))]));
    expect(color(100, 100), red);
    for (final (x, y) in [(75, 100), (125, 100), (100, 75), (100, 125), (82, 82), (118, 118)]) {
      expect(color(x, y), blue);
    }
    // 球が全部うまっていれば、何も見えない
    final hidden = await draw(t, Shapes([(const Box((2, 2, 1), color: 0x2030d0), (0, 0, 0)), (const Sphere(0.2, color: 0xd02020), (0, 0, 0.2))]));
    expect(hidden(100, 100), blue);
  });

  testWidgets('床に影が落ちる', (t) async {
    final shape = [(const Box((0.6, 0.6, 0.6), color: 0x2030d0), (0.0, 0.8, 0.0))];
    const eye = (0.0, 3.0, 3.0);
    // 光は右上の手前から来るので、影は左の奥に落ちる
    final with_ = await draw(t, Shapes(shape), floor: true, eye: eye), without = await draw(t, Shapes(shape), eye: eye);
    expect(with_(76, 90).r, lessThan(0.85));
    expect(without(76, 90), white);
    expect(with_(140, 150), white);
  });

  testWidgets('いくつ表示しても、1フレームの計算は1回だけ', (t) async {
    var frames = 0;
    final robot = Shapes([(const Sphere(1), (0, 0, 0))]);
    Widget view(bool shown) => Directionality(textDirection: TextDirection.ltr, child: Row(children: [if (shown) for (var i = 0; i < 3; i++) Expanded(child: ModelView(model: robot))]));
    for (var i = 0; i < 5; i++) {
      await t.pumpWidget(view(true));
      await t.pumpWidget(view(false));
    }
    await t.pumpWidget(view(true));
    robot.addListener(() => frames++);
    robot.root.position.to(x: 1, timing: ease(10));
    await t.pump();
    frames = 0;
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 16));
    }
    expect(frames, 10);
    engine.stopAll();
    await t.pump();
  });

  testWidgets('隠れている間は時間が止まり、閉じると種目も止まる', (t) async {
    final m = Mannequin(build: Build.man), other = Mannequin(build: Build.woman);
    Widget view(Model model, bool on) => Expanded(child: TickerMode(enabled: on, child: ModelView(model: model)));
    Widget page(List<Widget> views) => Directionality(textDirection: TextDirection.ltr, child: Column(children: views));
    Future<void> pass(double seconds) async {
      for (var i = 0; i < seconds * 50; i++) {
        await t.pump(const Duration(milliseconds: 20));
      }
    }

    var reps = 0;
    await t.pumpWidget(page([view(m, true)]));
    m.play(const Exercise(fix: Fix.feet, steps: [Move(0.5, Pose(knees: 90, hips: 90)), Move.start(0.5)]), times: 100, onRep: (_) => reps++);
    await pass(3);
    expect(reps, greaterThan(0));

    // 隠れると止まり、フレームも頼まない。ほかのモデルが見えていても、隠れた方の種目は進まない
    final before = reps;
    await t.pumpWidget(page([view(m, false)]));
    await pass(3);
    expect(reps, before);
    expect(t.binding.hasScheduledFrame, isFalse);
    await t.pumpWidget(page([view(m, false), view(other, true)]));
    await pass(3);
    expect(reps, before);

    // 戻ると続きから動く
    await t.pumpWidget(page([view(m, true)]));
    await pass(3);
    expect(reps, inInclusiveRange(before + 2, before + 4));

    // 閉じると止まる。動いたままのフレームを残さない
    final last = reps;
    await t.pumpWidget(const SizedBox());
    await pass(3);
    expect(reps, last);
    expect(t.binding.transientCallbackCount, 0);
  });

  testWidgets('高さが決まらないときは、直し方を伝える', (t) async {
    final errors = <String>[], report = FlutterError.onError;
    FlutterError.onError = (e) => errors.add(e.exceptionAsString());
    await t.pumpWidget(Directionality(textDirection: TextDirection.ltr, child: ListView(children: [ModelView(model: Shapes(const []))])));
    FlutterError.onError = report;
    expect(errors.first, contains('ModelView の高さが決まりません'));
  });
}
