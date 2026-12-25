// shigusa: すぐ使えるキャラクターと、その標準の動き
import 'core.dart';

/// 元気さ。動きの大きさと速さがまとめて変わる。
enum Energy {
  calm(0.6, 1.35, 0.1),
  normal(1, 1, 0.35),
  lively(1.4, 0.8, 0.5);

  const Energy(this.big, this.beat, this.bounce);
  final double big, beat, bounce;
}

/// キャラクターの土台。形を作って body、head、arms を割り当てれば、下の動きがすべて使える。
/// 高さは約2、足元は高さ0にそろえる。
abstract class Character extends Model {
  Character({this.energy = Energy.normal});
  Energy energy;
  Part get body;
  Part? get head => null;
  List<Part> get arms => const [];

  /// 息による体の上下。ほかの動きと取り合わないよう、体の位置とは別に持つ。
  late final breath = AnimatedNumber(root, 0);

  @override
  void solve() {
    body.put = null;
    body.put = add(body.place, (0, breath.value, 0));
    super.solve();
  }

  @override
  Motion? whenShown() => idle();

  /// 待っている間の、息をするような動き。
  Motion idle() {
    final t = ease(1.1 * energy.beat, easeInOut);
    return repeat(() => sequence([breath.to(0.04 * big, t), breath.to(0, t)]));
  }

  /// あいさつ。腕があれば手を振り、なければ体をゆらす。
  /// times は振る回数、speed は速さの倍率(0.5 は半分の速さ)。
  Motion greet({int times = 2, double speed = 1}) {
    final (:beat, :bouncy) = tempo(speed);
    if (arms.isEmpty) return _sway(head ?? body, times, beat);
    final arm = arms.first, t = ease(0.16 * beat, easeInOut);
    Motion turn(double deg, [Timing? how]) => arm.rotation.to(z: _side(arm) * deg, timing: how);
    return together([
      sequence([turn(150, bouncy), ...again(times, (_) => sequence([turn(120, t), turn(155, t)])), turn(0)]),
      _sway(head, times, beat),
    ]);
  }

  /// うなずく。
  Motion nod({int times = 2, double speed = 1}) {
    final p = head ?? body, t = ease(0.18 * tempo(speed).beat, easeInOut);
    return sequence(again(times, (_) => sequence([p.rotation.to(x: 22 * big, timing: t), p.rotation.to(x: 0, timing: t)])));
  }

  /// 縮んでから跳ねる。
  Motion jump({int times = 1, double speed = 1}) {
    final Part(:position, :scale) = root;
    final (:beat, :bouncy) = tempo(speed);
    final up = 0.22 * beat;
    return sequence(again(times, (_) => sequence([
      scale.to(x: 1.12, y: 0.82, z: 1.12, timing: ease(0.14 * beat)),
      together([
        scale.to(all: 1, timing: bouncy),
        sequence([position.to(y: 0.5 * big, timing: ease(up)), position.to(y: 0, timing: ease(up, easeIn))]),
      ]),
    ])));
  }

  /// 両手を上げて跳ねる。
  Motion cheer({int times = 2, double speed = 1}) {
    final (beat: _, :bouncy) = tempo(speed);
    Motion raise(double deg) => together([for (final a in arms) a.rotation.to(z: _side(a) * deg, timing: bouncy)]);
    return sequence([together([raise(155), jump(times: times, speed: speed)]), raise(0)]);
  }

  /// うつむいて、しばらくして戻る。
  Motion sad({double speed = 1}) {
    final p = head ?? body, beat = tempo(speed).beat, t = ease(0.6 * beat, easeInOut);
    return sequence([
      together([p.rotation.to(x: 28, timing: t), root.scale.to(y: 0.94, timing: t)]),
      p.rotation.to(x: 24, timing: ease(0.9 * beat)),
      together([p.rotation.to(x: 0), root.scale.to(y: 1)]),
    ]);
  }

  /// どんな姿勢からでも、最初の姿勢に戻る。
  /// 大きさは、標準の動きが変える部品だけを戻すので、隠した部品は隠れたまま。
  Motion rest({double speed = 1}) {
    final t = ease(0.5 * tempo(speed).beat, easeInOut), back = <Motion>[], sized = {root, body, head, ...arms};
    void visit(Part p) {
      back.addAll([p.position.to(all: 0, timing: t), p.rotation.to(all: 0, timing: t)]);
      if (sized.contains(p)) back.add(p.scale.to(all: 1, timing: t));
      p.children.forEach(visit);
    }

    visit(root);
    for (final l in limbs) {
      back.addAll([l.reach.to(all: 0, timing: t), l.turn.to(all: 0, timing: t), l.hold.to(l.held, t)]);
    }
    return Lead(this, together(back));
  }

  /// 元気さから決まる、動きの大きさ。
  double get big => energy.big;

  /// 元気さから決まる、弾むばね。
  Timing get bouncy => tempo(1).bouncy;

  /// 元気さと speed から決まる、1拍の長さと弾むばね。
  ({double beat, Timing bouncy}) tempo(double speed) {
    final beat = energy.beat / (checkSpeed(speed) < 0.1 ? 0.1 : speed);
    return (beat: beat, bouncy: spring(duration: 0.45 * beat, bounce: energy.bounce));
  }

  double _side(Part arm) => arm.home.$1 < 0 ? -1 : 1;
  Motion _sway(Part? p, int times, double beat) {
    if (p == null) return sequence([]);
    final t = ease(0.22 * beat, easeInOut), z = 12 * big;
    return sequence([...again(times, (i) => p.rotation.to(z: i.isOdd ? z : -z, timing: t)), p.rotation.to(z: 0)]);
  }
}

/// make を times 回呼んで、動きを並べる。
List<Motion> again(int times, Motion Function(int i) make) => [for (var i = 0; i < checkTimes(times); i++) make(i)];

class Robot extends Character {
  Robot({int color = 0x4f7cff, super.energy}) {
    const steel = 0xc9d1dc;
    body = part(Box((0.9, 0.8, 0.6), round: 0.16, color: color, finish: Finish.gloss), at: (0, 0.75, 0));
    head = body.part(Box((0.8, 0.6, 0.6), round: 0.2, color: color, finish: Finish.gloss), at: (0, 0.78, 0), pivot: (0, -0.3, 0));
    head.part(Box((0.6, 0.34, 0.1), round: 0.05, color: 0x1b2333, finish: Finish.gloss), at: (0, 0, 0.28));
    for (final x in [-0.14, 0.14]) {
      head.part(Sphere(0.055, color: 0x8ff0ff, finish: Finish.gloss), at: (x, 0, 0.33));
    }
    head.part(Capsule(0.03, 0.24, color: steel, finish: Finish.metal), at: (0, 0.38, 0));
    head.part(Sphere(0.07, color: 0xffb020, finish: Finish.gloss), at: (0, 0.52, 0));
    arms = [
      for (final s in [1.0, -1.0])
        body.part(Capsule(0.1, 0.62, color: steel, finish: Finish.metal), at: (s * 0.57, 0, 0), pivot: (0, 0.22, 0)),
    ];
    for (final x in [-0.22, 0.22]) {
      part(Capsule(0.12, 0.44, color: steel, finish: Finish.metal), at: (x, 0.22, 0));
    }
  }
  @override
  late final Part body, head;
  @override
  late final List<Part> arms;
}

class Rabbit extends Character {
  Rabbit({int color = 0xf4efe6, super.energy}) {
    const pink = 0xf3a6b4;
    body = part(Oval((0.42, 0.46, 0.38), color: color), at: (0, 0.48, 0));
    head = body.part(Oval((0.42, 0.36, 0.36), color: color), at: (0, 0.68, 0.06), pivot: (0, -0.28, 0));
    for (final x in [-0.16, 0.16]) {
      head.part(Sphere(0.05, color: 0x2a2230, finish: Finish.gloss), at: (x, 0.05, 0.32));
    }
    head.part(Oval((0.05, 0.035, 0.04), color: pink), at: (0, -0.06, 0.36));
    ears = [
      for (final s in [1.0, -1.0])
        head.part(Oval((0.1, 0.34, 0.07), color: color), at: (s * 0.17, 0.56, 0), pivot: (0, -0.3, 0))
          ..part(Oval((0.055, 0.25, 0.03), color: pink), at: (0, 0, 0.055)),
    ];
    for (final x in [-0.2, 0.2]) {
      part(Oval((0.14, 0.09, 0.24), color: color), at: (x, 0.09, 0.16));
    }
    body.part(Sphere(0.13, color: color), at: (0, -0.18, -0.38));
  }
  @override
  late final Part body, head;
  late final List<Part> ears;

  // 腕がないので、標準のあいさつに耳の動きを足す
  @override
  Motion greet({int times = 2, double speed = 1}) {
    final (:beat, :bouncy) = tempo(speed);
    final t = ease(0.16 * beat, easeInOut);
    return together([
      super.greet(times: times, speed: speed),
      for (final e in ears)
        sequence(again(times, (_) => sequence([e.rotation.to(x: 35, timing: t), e.rotation.to(x: 0, timing: bouncy)]))),
    ]);
  }
}
