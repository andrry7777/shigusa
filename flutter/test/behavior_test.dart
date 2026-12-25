// 利用者が画面を作るときに頼る約束を確かめる。React 版の js/test/behavior.ts と対になる
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:shigusa/shigusa.dart';

final all = {
  for (final e in (jsonDecode(File('../shared/exercises.json').readAsStringSync()) as Map<String, Object?>).entries) e.key: Exercise.fromJson(e.value! as Map<String, Object?>),
};
final squat = all['squat']!, pushup = all['pushup']!;
double t = 0;
void go(double seconds) {
  for (var i = 0; i < (seconds * 60).round(); i++) {
    engine.frame(t += 1 / 60);
  }
}

List<double> snap(Humanoid p) {
  p.solve();
  return [
    for (final x in [p.body, p.chest, p.head, for (final l in p.limbs) ...[l.upper, l.lower, l.end]])
      ...switch (x.joint) { (:final p, :final q) => [p.$1, p.$2, p.$3, q.$1, q.$2, q.$3, q.$4] },
  ];
}

void near(List<double> a, List<double> b, double limit, String name) {
  for (final (i, v) in a.indexed) {
    expect((v - b[i]).abs(), lessThan(limit), reason: name);
  }
}

class Plant extends Character {
  Plant() {
    lid.scale.set(all: 0);
  }
  @override
  late final Part body = part(const Box((1, 1, 1)), at: (0, 0.5, 0));
  @override
  late final Part head = body.part(const Sphere(0.4), at: (0, 0.9, 0));
  late final Part lid = head.part(const Sphere(0.1));
  @override
  Motion idle() => repeat(() => sequence([head.rotation.to(z: 8, timing: ease(0.5)), head.rotation.to(z: -8, timing: ease(0.5))]));
}

void main() {
  final failures = <Object>[];
  setUp(() {
    engine.stopAll();
    engine.reducedMotion = false;
    engine.onError = (e, _) => failures.add(e);
    failures.clear();
    go(0.1);
  });

  test('種目を切り替えると、前の種目の回数は届かない', () async {
    final p = Mannequin(), log = <String>[];
    final first = p.play(squat, times: 10, onRep: (n) => log.add('old$n'));
    go(4);
    p.play(squat, times: 2, onRep: (n) => log.add('new$n'));
    go(12);
    expect(log, ['old1', 'new1', 'new2']);
    expect(await first.finished, false);
  });

  test('腕立ての途中のどこから切り替えても、スクワットの姿勢は崩れない', () {
    final plain = Mannequin()..play(squat);
    go(2.4);
    final want = snap(plain);
    for (final at in [0.1, 0.3, 0.8, 1.6, 2.5]) {
      final p = Mannequin()..play(pushup, times: 3);
      go(at);
      p.play(squat);
      go(2.4);
      near(snap(p), want, 1e-6, '腕立ての $at 秒後');
    }
  });

  test('rest() は種目を止め、くり返しの中の種目も勝手に始まらない', () {
    final p = Mannequin(), still = snap(p);
    var reps = 0;
    repeat(() => p.play(squat, onRep: (_) => reps++));
    go(8);
    expect(reps, greaterThan(0));
    final before = reps;
    p.rest();
    go(8);
    expect(reps, before);
    near(snap(p), still, 1e-9, 'rest');
  });

  test('途中でうなずいても、首は種目の角度に戻って完了になる', () async {
    final a = Mannequin(), m = a.play(squat, times: 3);
    go(1);
    a.nod(times: 1);
    go(4);
    final got = snap(a), b = Mannequin()..play(squat, times: 3);
    go(5);
    near(got, snap(b), 1e-6, 'うなずいたあと');
    go(12);
    expect(await m.finished, true);
  });

  test('一時停止、再開、終わりのないくり返し、段階の知らせ', () {
    final p = Mannequin(), log = <String>[];
    final m = p.play(squat, times: null, onRep: (n) => log.add('$n回'), onStep: (s, r) => log.add('$r-$s'));
    go(1.5);
    m.pause();
    final held = snap(p);
    go(10);
    near(snap(p), held, 1e-9, '一時停止');
    expect(m.paused, true);
    m.resume();
    go(30);
    expect(log.take(5), ['1-0', '1-1', '1-2', '1回', '2-0']);
    expect(log.length, greaterThan(30));
    m.stop();
    final n = log.length;
    go(5);
    expect(log.length, n);
  });

  test('渡した処理が失敗しても、種目もほかのモデルも止まらない', () {
    final p = Mannequin(), other = Mannequin();
    p.play(squat, times: 3, onRep: (_) => throw StateError('アプリの失敗'));
    go(5);
    other.greet();
    go(0.5);
    expect(other.arms.first.rotation.z.value, isNot(0));
    go(8);
    expect(failures.length, 3);
  });

  test('「動きを減らす」設定でも、種目は見せる', () async {
    engine.reducedMotion = true;
    final p = Mannequin();
    var reps = 0;
    p.play(squat, times: 2, onRep: (_) => reps++);
    go(2);
    expect((reps, p.feet.first.lower.rotation.x.value > 50), (0, true));
    go(8);
    expect(reps, 2);
    final g = p.greet();
    go(1 / 60);
    expect(await g.finished, true);
  });

  test('裏に回って戻っても、回数がまとめて進まない', () {
    var reps = 0;
    Mannequin().play(squat, times: 10, onRep: (_) => reps++);
    go(1);
    t += 60;
    go(1 / 60);
    expect(reps, 0);
  });

  test('どの画面からも消えたら止まる', () async {
    final p = Mannequin(), a = p.show(), b = p.show();
    var reps = 0;
    p.play(squat, times: 9, onRep: (_) => reps++);
    a();
    await Future<void>.value();
    go(4);
    expect(reps, 1);
    b();
    await Future<void>.value();
    go(5);
    expect(reps, 1);
  });

  test('frame() を直接呼ばれても、頼んだフレームが重ならない', () {
    final asked = <void Function(double)>[], old = engine.requestFrame;
    engine.requestFrame = asked.add;
    addTearDown(() => engine.requestFrame = old);
    final p = Mannequin()..play(squat);
    var drawn = 0;
    p.addListener(() => drawn++);
    for (var i = 0; i < 5; i++) {
      engine.frame(t += 1 / 60);
    }
    for (var i = 0; i < 10; i++) {
      final now = [...asked];
      asked.clear();
      drawn = 0;
      t += 1 / 60;
      for (final f in now) {
        f(t);
      }
      expect(drawn, 1);
    }
  });

  test('自分で作ったモデルの、くり返しと順番と隠した部品', () {
    final p = Plant()..idle();
    go(1);
    p.greet();
    go(4);
    var least = 9.0, most = -9.0;
    for (var i = 0; i < 90; i++) {
      go(1 / 60);
      final z = p.head.rotation.z.value;
      least = z < least ? z : least;
      most = z > most ? z : most;
    }
    expect((least < -7, most > 7), (true, true));
    p.rest();
    go(2);
    expect(p.lid.scale.x.value, 0);
    final once = p.nod();
    expect(() => sequence([once, once]), throwsStateError);
  });

  test('上半身の関節を名前で動かす', () {
    final p = Mannequin()..pose(const Pose(elbows: 90, right: Pose(shouldersOpen: 90)));
    go(1);
    expect(p.hands.first.lower.rotation.x.value, closeTo(-90, 1e-6));
    expect(() => p.pose(const Pose(knees: 90)), throwsArgumentError);
  });

  test('JSON を読んで書き戻しても同じ', () {
    for (final e in all.values) {
      expect(jsonEncode(Exercise.fromJson(jsonDecode(jsonEncode(e.toJson())) as Map<String, Object?>).toJson()), jsonEncode(e.toJson()));
    }
  });

  test('間違ったデータは、場所と直し方の分かるエラーになる', () {
    const step = {'seconds': 1, 'pose': {'knees': 90}};
    for (final (bad, message) in <(Map<String, Object?>, String)>[
      ({}, 'steps に'),
      ({'steps': <Object>[]}, '1つ以上'),
      ({'steps': [{'pose': <String, Object>{}}]}, 'steps[0].seconds は数で'),
      ({'steps': [step, {'seconds': -1}]}, 'steps[1].seconds は 0 以上'),
      ({'steps': [{'seconds': '1'}]}, '受け取った値: "1"'),
      ({'steps': [{'seconds': 1, 'pose': {'knees': '90deg'}}]}, 'steps[0].pose.knees は数で'),
      ({'steps': [{'seconds': 1, 'pose': {'knee': 90}}]}, '「knee」という関節はありません'),
      ({'steps': [{'seconds': 1, 'pose': 'end'}]}, 'steps[0].pose は'),
      ({'fix': 'foot', 'steps': [step]}, '使える値: feet, left foot'),
      ({'start': {'left': {'lean': 3}}, 'steps': [step]}, 'start.left の「lean」'),
      ({'start': {'lean': -90}, 'steps': [step]}, 'start.lean は、fix が hands か hips'),
      ({'steps': [{'seconds': 1, 'poses': <String, Object>{}}]}, '「poses」は「pose」'),
      ({'height': 'high', 'steps': [step]}, 'height は数で'),
    ]) {
      expect(() => Exercise.fromJson(bad), throwsA(isA<FormatException>().having((e) => e.message, 'message', contains(message))));
    }
    expect(Exercise.fromJson({'name': 'スクワット', 'steps': [{...step, 'label': '下げる'}]}).steps.length, 1);
    final p = Mannequin();
    expect(() => p.play(const Exercise(steps: [])), throwsArgumentError);
    expect(() => p.play(squat, times: 0), throwsArgumentError);
    expect(() => p.play(squat, speed: 0), throwsArgumentError);
    expect(() => p.greet(times: 0), throwsArgumentError);
  });
}
