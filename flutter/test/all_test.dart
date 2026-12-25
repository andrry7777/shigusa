import 'dart:convert';
import 'dart:io';
import 'package:shigusa/src/character.dart';
import 'package:shigusa/src/core.dart';
import 'package:shigusa/src/humanoid.dart';
import 'package:shigusa/src/loft.dart';
import 'package:shigusa/src/mannequin.dart';
import 'models/snowman.dart';
import 'package:shigusa/src/scene.dart';
import 'models/robot.dart';
import 'package:flutter/physics.dart';
import 'package:flutter_scene/scene.dart' show Node;
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('TypeScript 版と全フレームが一致する', () {
    final data = jsonDecode(File('../shared/golden.json').readAsStringSync()) as Map;
    final exercises = {
      for (final MapEntry(:key, :value) in (jsonDecode(File('../shared/exercises.json').readAsStringSync()) as Map<String, Object?>).entries)
        key: Exercise.fromJson(value! as Map<String, Object?>),
    };
    var worst = 0.0, compared = 0, frames = 0;
    for (final scene in data['scenes'] as List) {
      final Model model = switch (scene['model']) {
        'RobotModel' => RobotModel(),
        'Robot' => Robot(),
        'Snowman' => Snowman(),
        'Robot lively' => Robot(energy: Energy.lively),
        final String s when s.startsWith('Mannequin user-') => Mannequin(seed: s.substring(10)),
        final String s when s.startsWith('Mannequin ') => Mannequin(build: Build.values.byName(s.substring(10))),
        _ => Rabbit(energy: Energy.calm),
      };
      final (:node, :update) = toNode(model, mesh: false);
      for (final f in scene['frames'] as List) {
        final call = f['call'];
        switch (model) {
          case RobotModel():
            ({'idle': model.idle, 'greet': model.greet, 'rest': model.rest, 'jump': model.jump})[call]?.call();
          case Snowman() when call == 'bow':
            model.bow();
          case Humanoid() when exercises.containsKey(call):
            model.play(exercises[call]!, times: 2);
          case Character() when call == 'slow5':
            model.greet(times: 5, speed: 0.5);
          case Character() when call == 'hop3':
            model.jump(times: 3, speed: 1.6);
          case Character():
            ({'idle': model.idle, 'greet': model.greet, 'jump': model.jump, 'nod': model.nod, 'cheer': model.cheer, 'sad': model.sad})[call]?.call();
        }
        engine.frame((f['t'] as num).toDouble());
        frames++;
        update();
        if (f['parts'] == null) continue;
        final mine = <List<double>>[];
        void visit(Node n) {
          mine.add(n.globalTransform.storage.toList());
          n.children.forEach(visit);
        }
        visit(node);
        final theirs = f['parts'] as List;
        expect(mine.length, theirs.length);
        for (var i = 0; i < mine.length; i++) {
          for (var k = 0; k < 16; k++) {
            final e = (mine[i][k] - (theirs[i][k] as num)).abs();
            if (e > worst) worst = e;
            compared++;
          }
        }
      }
      engine.stopAll();
    }
    expect(worst, lessThan(1e-6));
    // 同じ文字列からは、どちらの言語でも同じ見た目ができる
    String css(int c) => '#${c.toRadixString(16).padLeft(6, '0')}';
    for (final (palette, name) in [(MannequinPalette.basic, 'looks'), (MannequinPalette.blackOrange, 'orange')])
    for (final MapEntry(:key, :value) in (data[name] as Map).entries) {
      final p = Mannequin(seed: key as String, palette: palette);
      expect({
        'build': p.build.name, 'finish': {Finish.soft: 'matte', Finish.gloss: 'gloss', Finish.metal: 'metal'}[p.finish], 'color': css(p.color),
        'joint': p.joint == null ? 'same' : css(p.joint!), 'outfit': p.outfit.name, 'outfitColor': css(p.outfitColor), //
      }, value);
    }
    // 部品の形も一致する。面は点が多いので、場所ごとに重みを変えて足した数で比べる
    double sum(List<num> list) => list.indexed.fold(0, (s, e) => s + e.$2 * (1 + e.$1 % 97));
    List<num> numbers(Shape s) => [
      s.color, s.finish.metalness, s.finish.rough,
      ...switch (s) {
        Loft() => switch (loftMesh(s.sections, s.square, s.bumps)) {
          final m => [m.points.length, sum(m.points), sum(m.normals), sum(m.faces)],
        },
        Capsule() => [s.radius, s.height],
        Oval(radii: (final x, final y, final z)) => [x, y, z],
        _ => throw UnsupportedError('$s'),
      }, //
    ];
    var shapes = 0, off = 0.0;
    for (final MapEntry(:key, :value) in (data['bodies'] as Map).entries) {
      final [build, outfit] = (key as String).split(' ');
      final mine = <List<num>>[];
      void visit(Part p) {
        if (p.shape case final s?) mine.add(numbers(s));
        p.children.forEach(visit);
      }

      visit(Mannequin(build: Build.values.byName(build), outfit: Outfit.values.byName(outfit)).root);
      expect(mine.length, (value as List).length);
      for (final (i, row) in mine.indexed) {
        expect(row.length, (value[i] as List).length);
        for (final (k, v) in row.indexed) {
          final e = (v - (value[i][k] as num)).abs() / (1 + v.abs());
          if (e > off) off = e;
        }
        shapes++;
      }
    }
    expect(off, lessThan(1e-9));
    // ignore: avoid_print
    print('shapes $shapes, worst relative difference $off');
    expect(() => Pose.fromJson({'knee': 90}), throwsFormatException);
    // ignore: avoid_print
    print('frames $frames, numbers $compared, worst difference $worst');
  });

  test('見本アプリの種目が shared と同じ', () {
    expect(File('example/assets/exercises.json').readAsStringSync(), File('../shared/exercises.json').readAsStringSync());
  });

  test('ばねが Flutter 標準の SpringSimulation と一致する', () {
    var worst = 0.0;
    for (final (d, b) in [(0.5, 0.0), (0.5, 0.4), (0.8, 0.7)]) {
      final sim = SpringSimulation(
        SpringDescription.withDurationAndBounce(duration: Duration(milliseconds: (d * 1000).round()), bounce: b), 0, 100, 250);
      final mine = spring(duration: d, bounce: b);
      for (var t = 0.0; t < d; t += 0.01) {
        final e = (sim.x(t) - mine.at(t, 0, 100, 250).x).abs();
        if (e > worst) worst = e;
      }
    }
    // ignore: avoid_print
    print('spring worst difference $worst');
    expect(worst, lessThan(1e-6));
  });
}
