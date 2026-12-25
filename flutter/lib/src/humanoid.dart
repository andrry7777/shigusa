// shigusa: 人型の土台。関節、種目の再生、標準の動き。見た目は Mannequin などが付ける
import 'dart:convert';
import 'dart:math' as math;
import 'character.dart';
import 'core.dart';

/// 関節の名前と、動かす部品、軸、曲げる向き、左右で反転するか。角度は、立った姿勢を0度とする。
enum Joint {
  /// 首を前に倒す。
  neck(_head, 0, 1, false),
  neckTwist(_head, 1, 1, false),

  /// 腰から上を前に倒す。
  waist(_chest, 0, 1, false),
  waistTwist(_chest, 1, 1, false),
  waistSide(_chest, 2, 1, false),

  /// 腕を前に上げる。
  shoulders(_arms, 0, -1, false),

  /// 腕を横に開く。
  shouldersOpen(_arms, 2, 1, true),
  shouldersTwist(_arms, 1, 1, true),
  elbows(_forearms, 0, -1, false),

  /// 手を、手のひらの側へ曲げる。
  wrists(_palms, 2, -1, true),

  /// ももを前に上げる。
  hips(_thighs, 0, -1, false),

  /// ももを横に開く。
  hipsOpen(_thighs, 2, 1, true),
  knees(_shins, 0, 1, false),

  /// つま先を上げる(すねを前に倒す)。
  ankles(_ankles, 0, -1, false);

  const Joint(this._parts, this._axis, this._sign, this._mirror);
  final List<Part> Function(Humanoid p) _parts;
  final int _axis, _sign;
  final bool _mirror;
  AnimatedNumber _of(Part part) => switch (_axis) { 0 => part.rotation.x, 1 => part.rotation.y, _ => part.rotation.z };

  static List<Part> _head(Humanoid p) => [p.head];
  static List<Part> _chest(Humanoid p) => [p.chest];
  static List<Part> _arms(Humanoid p) => p.arms;
  static List<Part> _forearms(Humanoid p) => [for (final h in p.hands) h.lower];
  static List<Part> _palms(Humanoid p) => [for (final h in p.hands) h.end];
  static List<Part> _thighs(Humanoid p) => [for (final f in p.feet) f.upper];
  static List<Part> _shins(Humanoid p) => [for (final f in p.feet) f.lower];
  static List<Part> _ankles(Humanoid p) => [for (final f in p.feet) f.end];
}

/// 姿勢。関節の角度(度)を書く。left と right を使うと左右で変えられる。
class Pose {
  const Pose({
    this.neck, this.neckTwist, this.waist, this.waistTwist, this.waistSide, this.shoulders, this.shouldersOpen, this.shouldersTwist,
    this.elbows, this.wrists, this.hips, this.hipsOpen, this.knees, this.ankles, this.left, this.right, this.lean, //
  });

  /// 首を前に倒す。
  final double? neck;

  /// 顔を本人の左へ向ける。
  final double? neckTwist;

  /// 腰から上を前に倒す。
  final double? waist;

  /// 腰から上を本人の左へひねる。
  final double? waistTwist;

  /// 腰から上を本人の右へ倒す。
  final double? waistSide;

  /// 腕を前に上げる。180 で真上。
  final double? shoulders;

  /// 腕を横に開く。90 で水平、180 で真上。
  final double? shouldersOpen;

  /// 腕全体を、縦の軸のまわりに外へ回す。下げた腕でひじを曲げていれば手が外を向き、横に開いた腕なら後ろへ動く。
  final double? shouldersTwist;

  /// ひじを曲げる。
  final double? elbows;

  /// 手を、手のひらの側へ曲げる。
  final double? wrists;

  /// ももを前に上げる。
  final double? hips;

  /// ももを横に開く。足を固定する種目では、start に書いた値だけが足の幅になる。
  final double? hipsOpen;

  /// ひざを曲げる。
  final double? knees;

  /// つま先を上げる(足が床にあれば、すねを前に倒す)。
  final double? ankles;

  /// 左右で変える角度。
  final Pose? left, right;

  /// 体の傾き。0 で立ち、-90 であおむけ、90 でうつぶせ。fix が hands か hips の種目だけで使う。
  final double? lean;

  /// JSON から読む。間違いがあれば、場所と直し方を書いた [FormatException] になる。
  factory Pose.fromJson(Map<String, Object?> json) => Pose._read(json, '姿勢');
  factory Pose._read(Object? value, String where, {bool side = false}) {
    if (value is! Map) throw FormatException('$where は { "knees": 90 } のような形で書いてください(受け取った値: ${jsonEncode(value)})。');
    final names = [for (final j in Joint.values) j.name];
    for (final MapEntry(:key, value: v) in value.entries) {
      if (v == null || (!side && (key == 'left' || key == 'right'))) continue;
      if (!names.contains(key) && (side || key != 'lean')) {
        throw FormatException('$where の「$key」という関節はありません。使える名前: ${names.join(', ')}');
      }
      _number(v, '$where.$key');
    }
    double? n(String key) => (value[key] as num?)?.toDouble();
    Pose? half(String key) => side || value[key] == null ? null : Pose._read(value[key], '$where.$key', side: true);
    return Pose(
      neck: n('neck'), neckTwist: n('neckTwist'), waist: n('waist'), waistTwist: n('waistTwist'), waistSide: n('waistSide'),
      shoulders: n('shoulders'), shouldersOpen: n('shouldersOpen'), shouldersTwist: n('shouldersTwist'), elbows: n('elbows'), wrists: n('wrists'),
      hips: n('hips'), hipsOpen: n('hipsOpen'), knees: n('knees'), ankles: n('ankles'), left: half('left'), right: half('right'), lean: n('lean'), //
    );
  }

  /// JSON にできる形へ変える。
  Map<String, Object?> toJson() => {
    for (final j in Joint.values)
      if (_angle(j) case final v?) j.name: v,
    if (left case final p?) 'left': p.toJson(),
    if (right case final p?) 'right': p.toJson(),
    if (lean case final v?) 'lean': v,
  };

  /// Dart で書いた姿勢を確かめる。
  void _check(String where, {bool side = false}) {
    for (final MapEntry(:key, :value) in toJson().entries) {
      if (value is double && !value.isFinite) throw ArgumentError('$where.$key は数で書いてください(受け取った値: $value)。');
    }
    if (side && (left != null || right != null || lean != null)) throw ArgumentError('$where に left、right、lean は書けません。');
    left?._check('$where.left', side: true);
    right?._check('$where.right', side: true);
  }

  double? _angle(Joint j) => switch (j) {
    Joint.neck => neck,
    Joint.neckTwist => neckTwist,
    Joint.waist => waist,
    Joint.waistTwist => waistTwist,
    Joint.waistSide => waistSide,
    Joint.shoulders => shoulders,
    Joint.shouldersOpen => shouldersOpen,
    Joint.shouldersTwist => shouldersTwist,
    Joint.elbows => elbows,
    Joint.wrists => wrists,
    Joint.hips => hips,
    Joint.hipsOpen => hipsOpen,
    Joint.knees => knees,
    Joint.ankles => ankles,
  };
}

/// 動かさない場所。
enum Fix {
  feet('feet'),
  leftFoot('left foot'),
  rightFoot('right foot'),
  hands('hands'),
  hips('hips'),
  handsAndFeet('hands and feet');

  const Fix(this.json);
  final String json;
}

double _number(Object? value, String where) =>
    value is num && value.isFinite ? value.toDouble() : throw FormatException('$where は数で書いてください(受け取った値: ${jsonEncode(value)})。');

/// 大文字、単数形などの書き間違いを見つける。知らない項目でも、似た名前がなければアプリのデータとして許す。
void _checkKeys(Map<Object?, Object?> value, List<String> known, String where) {
  String plain(Object? key) => '$key'.toLowerCase().replaceFirst(RegExp(r'(ed|s)$'), '');
  for (final key in value.keys) {
    if (known.contains(key)) continue;
    for (final near in known) {
      if (plain(near) == plain(key)) throw FormatException('$where「$key」は「$near」の書き間違いではありませんか。');
    }
  }
}

/// 1区間。seconds 秒かけて pose の姿勢になる。pose を省くと、その秒数だけ止まる。書かなかった関節は start の角度に戻る。
class Move {
  const Move(this.seconds, [this.pose]) : _start = false;

  /// 構えに戻る。
  const Move.start(this.seconds) : pose = null, _start = true;
  final double seconds;
  final Pose? pose;
  final bool _start;

  factory Move._read(Object? value, String where) {
    if (value is! Map) {
      throw FormatException('$where は { "seconds": 1, "pose": {...} } のような形で書いてください(受け取った値: ${jsonEncode(value)})。');
    }
    _checkKeys(value, const ['seconds', 'pose'], '$where の');
    final seconds = _number(value['seconds'], '$where.seconds'), pose = value['pose'];
    return pose == 'start' ? Move.start(seconds) : Move(seconds, pose == null ? null : Pose._read(pose, '$where.pose'));
  }
}

/// 種目。ただのデータなので、JSON で保存して React と Flutter で同じものを使える。
class Exercise {
  const Exercise({this.fix = Fix.feet, this.start = const Pose(), required this.steps, this.height = 1, this.turn = 0});

  /// 動かさない場所。
  final Fix fix;

  /// 構えの姿勢。
  final Pose start;

  /// 1回分の動き。
  final List<Move> steps;

  /// 手か腰を固定する高さと、見せる向き(度。90 で真横)。
  final double height, turn;

  /// JSON から読む。間違いがあれば、場所と直し方を書いた [FormatException] になる。
  factory Exercise.fromJson(Map<String, Object?> json) {
    _checkKeys(json, const ['fix', 'start', 'steps', 'height', 'turn'], '種目の');
    final name = json['fix'] ?? 'feet', steps = json['steps'];
    final fix = Fix.values.where((f) => f.json == name).firstOrNull ??
        (throw FormatException('fix に ${jsonEncode(name)} は使えません。使える値: ${Fix.values.map((f) => f.json).join(', ')}'));
    if (steps is! List || steps.isEmpty) {
      throw FormatException('steps に、1回分の動きを1つ以上書いてください(受け取った値: ${jsonEncode(steps)})。');
    }
    final exercise = Exercise(
      fix: fix,
      start: json['start'] == null ? const Pose() : Pose._read(json['start'], 'start'),
      steps: [for (final (i, s) in steps.indexed) Move._read(s, 'steps[$i]')],
      height: json['height'] == null ? 1 : _number(json['height'], 'height'),
      turn: json['turn'] == null ? 0 : _number(json['turn'], 'turn'),
    );
    try {
      exercise._check();
    } on ArgumentError catch (e) {
      throw FormatException('${e.message}');
    }
    return exercise;
  }

  /// JSON にできる形へ変える。
  Map<String, Object?> toJson() => {
    'fix': fix.json,
    'start': start.toJson(),
    'steps': [
      for (final s in steps) {'seconds': s.seconds, if (s._start) 'pose': 'start' else if (s.pose case final p?) 'pose': p.toJson()},
    ],
    'height': height,
    'turn': turn,
  };

  /// Dart で書いた種目を確かめる。
  void _check() {
    if (steps.isEmpty) throw ArgumentError('steps に、1回分の動きを1つ以上書いてください。');
    if (!height.isFinite || !turn.isFinite) throw ArgumentError('height と turn は数で書いてください(受け取った値: $height、$turn)。');
    final poses = [('start', start)];
    for (final (i, s) in steps.indexed) {
      if (!s.seconds.isFinite || s.seconds < 0) throw ArgumentError('steps[$i].seconds は 0 以上で書いてください(受け取った値: ${s.seconds})。');
      if (s.pose case final p?) poses.add(('steps[$i].pose', p));
    }
    for (final (where, pose) in poses) {
      pose._check(where);
      if ((pose.lean ?? 0) != 0 && fix != Fix.hands && fix != Fix.hips) {
        throw ArgumentError('$where.lean は、fix が hands か hips のときだけ使えます。足を固定した種目の体の傾きは、hips、knees、ankles から決まります。');
      }
    }
  }
}

/// legs は体を支える足。0 が左、1 が右。
typedef _Ground = ({Vec3? feet, List<int> legs, Vec3? hands, bool toes, double lean, double height});

/// 骨組みの寸法。関節の位置はここだけで決まるので、見た目を替えても動きは変わらない。
class Frame {
  const Frame({
    required this.ankle, required this.thigh, required this.shin, required this.upper, required this.fore, required this.hip, required this.wide,
    required this.waist, required this.shoulder, required this.neck, required this.head, required this.toe, required this.palm, //
  });

  /// 足首の高さ、ももとすねの長さ、上腕と前腕の長さ、中心から股関節と肩までの幅。
  final double ankle, thigh, shin, upper, fore, hip, wide;

  /// 腰から背中の関節まで、そこから肩と首までの高さ。
  final double waist, shoulder, neck;

  /// 首から頭の関節まで。
  final Vec3 head;

  /// つま先で立ったときの足首の高さと、手をついたときの手首の高さ。
  final double toe, palm;

  /// 立ったときの腰の高さ。ひざが伸びきらないよう、脚の長さより少し低く置く。
  double get leg => ankle + (thigh + shin) / 1.004;
}

abstract class Humanoid extends Character {
  Humanoid(this.frame, {super.energy}) {
    final Frame(:ankle, :thigh, :shin, :upper, :fore, :hip, :wide) = frame;
    // どの部品も、関節の位置が中心になる
    body = part(null, at: (0, frame.leg, 0));
    chest = body.part(null, at: (0, frame.waist, 0));
    neck = chest.part(null, at: (0, frame.neck, 0));
    head = neck.part(null, at: frame.head);
    arms = [
      for (final s in [1.0, -1.0]) chest.part(null, at: (s * wide, frame.shoulder, 0), turn: (0, 0, s * 7)),
    ];
    hands = [
      for (final (i, arm) in arms.indexed)
        () {
          final elbow = arm.part(null, at: (0, -upper, 0));
          return limb(arm, elbow, elbow.part(null, at: (0, -fore, 0)), bend: (i == 0 ? 0.4 : -0.4, -0.6, -0.6));
        }(),
    ];
    feet = [
      for (final s in [1.0, -1.0])
        () {
          final top = body.part(null, at: (s * hip, 0, 0)), knee = top.part(null, at: (0, -thigh, 0));
          // ひざは、つま先と同じ少し外側へ向ける。まっすぐ前だと、体を倒してしゃがんだときに内側へ入る
          return limb(top, knee, knee.part(null, at: (0, -shin, 0)), bend: (s * 0.42, 0, 1), home: (s * (hip + 0.045), ankle, 0), hold: 1);
        }(),
    ];
  }

  /// 体の寸法。
  final Frame frame;

  /// 腰と、頭の関節。頭の形は、head の子の部品として付ける。
  @override
  late final Part body, head;

  /// 胸。腰から上を曲げるときに回す。
  late final Part chest;

  /// 待っている間の小さな動きだけに使う首。種目の neck とは混ざらない。
  late final Part neck;

  /// 左腕と右腕。中心は肩の関節。
  @override
  late final List<Part> arms;

  /// 左手と右手。hold を 1 にすると、置いた場所から動かなくなる。
  late final List<Limb> hands;

  /// 左足と右足。最初から床に固定されていて、腰を下げるとひざが曲がる。
  late final List<Limb> feet;

  /// 種目を動かす。構え、くり返し、元の姿勢に戻る、まで続ける。
  /// 動いている種目があれば、その種目は止まり、新しい種目に滑らかに移る。
  /// times は回数で、null にすると止めるまで続く。speed は速さの倍率。
  /// onRep は1回終わるたびに何回目かを、onStep は段階が始まるたびに steps の何番目か(0 から)と何回目か(1 から)を知らせる。
  Motion play(Exercise exercise, {int? times = 1, double speed = 1, void Function(int count)? onRep, void Function(int step, int rep)? onStep}) {
    exercise._check();
    if (times != null) checkTimes(times);
    final Exercise(:fix, :start, :steps, :height, :turn) = exercise;
    final k = 1 / math.max(0.1, checkSpeed(speed)), t = ease(0.8, easeInOut), ground = _plan(fix, start, height);
    final (feet: footAt, hands: handAt, :legs, :toes, lean: _, height: _) = ground;
    final open = math.sin((start.hipsOpen ?? 0) * math.pi / 180) * (frame.leg - frame.ankle);
    // 手とつま先をつく種目は、しゃがんで手をついてから足を引く。終わりは逆にたどる
    final low = ease(0.6, easeInOut);
    return Lead(
      this,
      sequence([
        if (toes && !((_ground?.toes ?? false) && _grounded.value > 0.5)) _crouch(ground, low),
        run(() => _change(ground)),
        together([
          ..._bend(start, start, t),
          body.position.to(all: 0, timing: t),
          _grounded.to(1, t),
          root.rotation.to(y: turn, timing: t),
          for (final (i, f) in feet.indexed) ...[
            f.hold.to(footAt != null && legs.contains(i) ? 1 : 0, t),
            if (footAt != null) f.reach.to(x: f.home.$1.sign * open, y: footAt.$2 - f.home.$2, z: footAt.$3 - f.home.$3, timing: t),
            f.turn.to(x: toes ? 65 : 0, timing: t),
          ],
          for (final h in hands) ...[
            h.hold.to(handAt == null ? 0 : 1, t),
            if (handAt != null) h.reach.to(x: _shoulderX(h) - h.home.$1, y: handAt.$2 - h.home.$2, z: handAt.$3 - h.home.$3, timing: t),
            _palm(h, x: handAt == null ? 0 : toes ? -90 : 180, y: toes ? -90 * h.home.$1.sign : 0, t: t),
          ],
        ]),
        repeatIndexed((i) => sequence([
          for (final (n, s) in steps.indexed) ...[
            run(() => onStep?.call(n, i + 1)),
            s._start || s.pose != null ? together(_bend(s.pose ?? start, start, ease(s.seconds * k, easeInOut))) : wait(s.seconds * k),
          ],
          run(() => onRep?.call(i + 1)),
        ]), times: times),
        if (toes) _crouch(ground, low),
        _home(),
      ]),
      loop: true,
      essential: true,
    );
  }

  /// 上半身の関節を、名前と角度で動かす。書いた関節だけが動き、その姿勢で止まる。戻すときは rest()。
  /// 角度の向きは種目と同じ。脚は床に付いているので、動かすときは play() を使う。
  Motion pose(Pose angles, {Timing? timing}) {
    angles._check('pose');
    for (final part in [angles, ?angles.left, ?angles.right]) {
      for (final j in const [Joint.hips, Joint.hipsOpen, Joint.knees, Joint.ankles]) {
        if (part._angle(j) != null) throw ArgumentError('pose() で動かせるのは上半身の関節だけです。「${j.name}」は play() で動かしてください。');
      }
      if (part.lean != null) throw ArgumentError('pose() で動かせるのは上半身の関節だけです。「lean」は play() で動かしてください。');
    }
    return together(_bend(angles, null, timing ?? ease(0.5, easeInOut)));
  }

  /// どんな姿勢からでも、立った姿勢に戻る。動いている種目は止まる。体に付けた部品には触れない。
  @override
  Motion rest({double speed = 1}) => Lead(this, _home(speed));

  /// 画面から消えたら、種目を止めて立った姿勢に戻す。
  @override
  void whenHidden() {
    if (_grounded.value > 0 || (lead?.essential ?? false)) rest();
  }

  Motion _home([double speed = 1]) {
    final t = ease(0.5 * tempo(speed).beat, easeInOut);
    return together([
      _grounded.to(0, t),
      for (final p in [root, body, chest, head, for (final l in limbs) ...[l.upper, l.lower, l.end]]) ...[
        p.position.to(all: 0, timing: t),
        p.rotation.to(all: 0, timing: t),
      ],
      for (final l in limbs) ...[l.reach.to(all: 0, timing: t), l.turn.to(all: 0, timing: t), l.hold.to(l.held, t)],
    ]);
  }

  double _shoulderX(Limb h) => h.home.$1.sign * h.upper.home.$1.abs();

  /// 手のひらの向き。床につくときは手のひらを下に、つかまるときは指を上にする。
  Motion _palm(Limb h, {required double x, required double y, required Timing t}) => h.turn.to(x: x, y: y, z: 0, timing: t);

  /// しゃがんで、手を床につく。
  Motion _crouch(_Ground ground, Timing t) {
    final long = frame.thigh + frame.shin;
    return together([
      _grounded.to(0, t),
      body.position.to(x: 0, y: -0.62 * long, z: -0.22 * long, timing: t),
      body.rotation.to(x: 66, y: 0, z: 0, timing: t),
      chest.rotation.to(all: 0, timing: t),
      head.rotation.to(x: -20, y: 0, z: 0, timing: t),
      for (final f in feet) ...[f.hold.to(1, t), f.reach.to(all: 0, timing: t), f.turn.to(x: 20, timing: t)],
      for (final h in hands) ...[
        h.hold.to(1, t),
        _palm(h, x: -90, y: -90 * h.home.$1.sign, t: t),
        h.reach.to(x: _shoulderX(h) - h.home.$1, y: frame.palm - h.home.$2, z: ground.hands!.$3 * 0.75 - h.home.$3, timing: t),
      ],
    ]);
  }

  /// 関節を、書かれた角度へ動かす。書かれていない関節は base の角度になる。base が null なら動かさない。
  List<Motion> _bend(Pose pose, Pose? base, Timing t) => [
    for (final j in Joint.values)
      for (final (i, part) in j._parts(this).indexed)
        if ((i == 0 ? pose.left : pose.right)?._angle(j) ?? pose._angle(j) ??
                (base == null ? null : (i == 0 ? base.left : base.right)?._angle(j) ?? base._angle(j) ?? 0)
            case final angle?)
          j._of(part).to(angle * j._sign * (j._mirror && i == 1 ? -1 : 1), t),
    if (base != null) _leaning.to(pose.lean ?? base.lean ?? 0, t),
  ];

  // ---- 固定した場所から、体の位置と傾きを決める ----
  late final _grounded = AnimatedNumber(root, 0);

  /// 足を固定しない種目での、体の傾き。
  late final _leaning = AnimatedNumber(root, 0);
  _Ground? _ground;

  /// 別の種目に変わるとき、今の姿勢から続ける。
  void _change(_Ground next) {
    final (:p, :pitch) = _standing(_grounded.value);
    body.position.x.write(p.$1 - body.home.$1, 0);
    body.position.y.write(p.$2 - body.home.$2 - breath.value, 0);
    body.position.z.write(p.$3 - body.home.$3, 0);
    body.rotation.x.write(pitch, 0);
    _grounded.write(0, 0);
    _leaning.write(next.lean, 0);
    _ground = next;
  }

  static Vec3 _middle(List<Part> parts) {
    final a = parts.first.joint.p, b = parts.last.joint.p;
    return (0, (a.$2 + b.$2) / 2, (a.$3 + b.$3) / 2);
  }

  static Vec3 _target(Limb l) => (0, l.home.$2 + l.reach.y.value, l.home.$3 + l.reach.z.value);
  double _angleOf(Joint j, List<int> legs) {
    final p = j._parts(this);
    return legs.fold(0.0, (sum, i) => sum + j._of(p[i]).value) / legs.length * j._sign;
  }

  /// 腰の位置と前後の傾き。k は、固定した場所から決めた姿勢をどれだけ使うか。
  ({Vec3 p, double pitch}) _standing(double k) {
    body.aim = null;
    body.put = null;
    final own = body.place, lean = body.rotation.x.value, from = add(own, (0, breath.value, 0)), g = _ground;
    if (g == null || k <= 0) return (p: from, pitch: lean);
    // 腰を原点に置いたときの、足、手、肩の位置
    for (final l in limbs) {
      l.upper.aim = l.lower.aim = l.end.aim = null;
    }
    body.aim = (0, 0, 0, 1);
    body.put = (0, 0, 0);
    // 足を横に開いて立つと、その分だけ腰が下がる
    final legs = [for (final i in g.legs) feet[i]], f = legs.first;
    final hip = _middle([for (final f in legs) f.upper]), step = add(_middle([for (final f in legs) f.end]), hip, -1);
    final side = f.home.$1 + f.reach.x.value - f.upper.joint.p.$1, far = length(add(f.end.joint.p, f.upper.joint.p, -1));
    final foot = add(hip, step, math.sqrt(math.max(0, far * far - side * side)) / length(step));
    var pitch = _leaning.value;
    Vec3 p = (0, g.height, 0);
    if (g.feet != null && g.hands != null) {
      // 足と手の両方: 肩が、足から long、手から reach の距離になる傾きを求める
      final shoulder = _middle(arms), hand = _middle([for (final h in hands) h.end]), foothold = _target(feet[0]), grip = _target(hands[0]);
      final line = add(shoulder, foot, -1), base = add(grip, foothold, -1);
      final long = length(line), reach = length(add(hand, shoulder, -1)), wide = length(base);
      final open = math.acos(((long * long + wide * wide - reach * reach) / (2 * long * wide)).clamp(-1, 1));
      pitch = (math.atan2(line.$2, line.$3) - math.atan2(base.$2, base.$3) - open) * 180 / math.pi;
      p = add(foothold, spin(degrees(pitch, 0, 0), foot), -1);
    } else if (g.feet != null) {
      pitch = _angleOf(Joint.hips, g.legs) + _angleOf(Joint.ankles, g.legs) - _angleOf(Joint.knees, g.legs);
      p = add(_target(feet[0]), spin(degrees(pitch, 0, 0), foot), -1);
    } else if (g.hands != null) {
      p = add(_target(hands[0]), spin(degrees(pitch, 0, 0), _middle([for (final h in hands) h.end])), -1);
    }
    return (p: add(from, add(p, from, -1), k), pitch: lean + (pitch - lean) * k);
  }

  @override
  void solve() {
    final (:p, :pitch) = _standing(_grounded.value);
    body.put = p;
    body.aim = degrees(pitch, body.rotation.y.value, body.rotation.z.value);
    solveLimbs();
  }

  /// 固定する場所を、体型と構えの姿勢に合わせて決める。
  _Ground _plan(Fix fix, Pose start, double height) {
    final lean = start.lean ?? 0;
    final legs = switch (fix) { Fix.leftFoot => const [0], Fix.rightFoot => const [1], _ => const [0, 1] };
    switch (fix) {
      case Fix.feet || Fix.leftFoot || Fix.rightFoot:
        return (feet: (0, frame.ankle, 0), legs: legs, hands: null, toes: false, lean: lean, height: height);
      case Fix.hips:
        return (feet: null, legs: legs, hands: null, toes: false, lean: lean, height: height);
      case Fix.hands:
        return (feet: null, legs: legs, hands: (0, height, 0), toes: false, lean: lean, height: height);
      case Fix.handsAndFeet:
        // 手とつま先: 構えの姿勢で、手が肩の真下に来るように置く
        final Frame(:thigh, :shin, :upper, :fore, :toe, :palm) = frame;
        final long = thigh + shin + frame.waist + frame.shoulder;
        final reach = math.sqrt(upper * upper + fore * fore + 2 * upper * fore * math.cos((start.elbows ?? 0) * math.pi / 180));
        final half = math.sqrt(long * long - (palm + reach - toe) * (palm + reach - toe)) / 2;
        return (feet: (0, toe, -half), legs: legs, hands: (0, palm, half), toes: true, lean: lean, height: height);
    }
  }

  // ---- 標準の動きを、関節のある体に合わせて書き直したもの ----

  /// 息をして、少し首を動かす。足が床に付いているので、上ではなく下へ沈む。
  @override
  Motion idle() {
    final beat = tempo(1).beat, t = ease(1.5 * beat, easeInOut), slow = ease(2.6 * beat, easeInOut), y = neck.rotation.y;
    return together([
      repeat(() => sequence([breath.to(-0.012 * big, t), breath.to(0, t)])),
      repeat(() => sequence([y.to(3, slow), wait(0.6), y.to(-3, slow), wait(0.4), y.to(0, slow)])),
    ]);
  }

  /// ひじから先を振る。
  @override
  Motion greet({int times = 2, double speed = 1}) {
    final (beat: _, :quick, :soft) = _pace(speed);
    final b = big, arm = arms[0].rotation, fore = hands[0].lower.rotation;
    return sequence([
      together([
        arm.to(z: 74, x: -14, timing: soft), fore.to(z: 92, timing: soft), head.rotation.to(z: -9 * b, timing: soft),
        body.rotation.to(z: 3 * b, timing: soft), body.position.to(x: -0.022 * b, timing: soft), //
      ]),
      ...again(times, (_) => sequence([fore.to(z: 58, timing: quick(1.1)), fore.to(z: 100, timing: quick(1.1))])),
      together([
        arm.to(z: 0, x: 0, timing: soft), fore.to(z: 0, timing: soft), head.rotation.to(z: 0, timing: soft),
        body.rotation.to(z: 0, timing: soft), body.position.to(x: 0, timing: soft), //
      ]),
    ]);
  }

  @override
  Motion nod({int times = 2, double speed = 1}) {
    final (beat: _, :quick, :soft) = _pace(speed);
    Motion tip(double x) => together([
      head.rotation.to(x: x * big, timing: quick(1.1)),
      body.rotation.to(x: math.max(0, x) * 0.2 * big, timing: quick(1.1)),
    ]);
    return sequence([
      ...again(times, (_) => sequence([tip(20), tip(-4)])),
      together([head.rotation.to(x: 0, timing: soft), body.rotation.to(x: 0, timing: soft)]),
    ]);
  }

  /// おじぎ。
  Motion bow({int times = 1, double speed = 1}) {
    final (:beat, :quick, soft: _) = _pace(speed);
    final b = math.min(big, 1.15);
    Motion bend(double k, double n) => together([
      body.rotation.to(x: 34 * b * k, timing: quick(n)),
      body.position.to(z: -0.05 * b * k, timing: quick(n)),
      head.rotation.to(x: 14 * b * k, timing: quick(n * 1.15)),
      for (final a in arms) a.rotation.to(x: -18 * b * k, timing: quick(n)),
    ]);
    return sequence(again(times, (_) => sequence([bend(1, 2.6), wait(0.35 * beat), bend(0, 3)])));
  }

  /// いやいや、と首を振る。
  Motion refuse({int times = 2, double speed = 1}) {
    final quick = _pace(speed).quick;
    Motion turn(double y) => together([
      head.rotation.to(y: y * big, timing: quick(1.1)),
      chest.rotation.to(y: -y * 0.25 * big, timing: quick(1.1)),
    ]);
    return sequence([...again(times, (_) => sequence([turn(28), turn(-28)])), turn(0)]);
  }

  @override
  Motion jump({int times = 1, double speed = 1}) => sequence(again(times, (_) => _hop(speed, 70)));

  @override
  Motion cheer({int times = 2, double speed = 1}) {
    final soft = _pace(speed).soft;
    return sequence([
      ...again(times, (i) => together([_hop(speed, 158), head.rotation.to(z: (i.isOdd ? 9 : -9) * big, timing: soft)])),
      head.rotation.to(z: 0, timing: soft),
    ]);
  }

  @override
  Motion sad({double speed = 1}) {
    final (:beat, :quick, :soft) = _pace(speed);
    final b = math.min(big, 1.2);
    Motion slump(double k, Timing t) => together([
      head.rotation.to(x: 24 * b * k, timing: t),
      body.rotation.to(x: 9 * b * k, timing: t),
      _sit(0.1 * k, t),
      for (final a in arms) a.rotation.to(x: -14 * b * k, timing: t),
    ]);
    return sequence([slump(1, quick(4.5)), wait(1.2 * beat), slump(0, soft)]);
  }

  /// 1回跳ねる。up は腕を上げる角度。
  Motion _hop(double speed, double up) {
    final (:beat, :quick, :soft) = _pace(speed);
    final b = big;
    Timing out(double n) => ease(0.14 * n * beat);
    Timing fall(double n) => ease(0.14 * n * beat, easeIn);
    Motion swing(double z, double x, Timing t) => together([
      for (final (i, a) in arms.indexed) a.rotation.to(z: i == 1 ? -z : z, x: x, timing: t),
    ]);
    Motion toes(double x, Timing t) => together([for (final f in feet) f.turn.x.to(x, t)]);
    return sequence([
      together([_sit(0.42 * b, quick(1.9)), body.rotation.to(x: 18 * b, timing: quick(1.9)), swing(4, 34 * b, quick(1.9))]),
      together([_sit(0, out(1)), body.rotation.to(x: -3, timing: out(1.2)), swing(up, 0, out(1.7))]),
      together([
        sequence([root.position.y.to(0.36 * b, out(1.6)), root.position.y.to(0, fall(1.5))]),
        sequence([toes(36, out(1.6)), toes(0, fall(1.5))]),
      ]),
      together([_sit(0.32 * b, out(1.1)), body.rotation.to(x: 13 * b, timing: out(1.1))]),
      together([_sit(0, soft), body.rotation.to(x: 0, timing: soft), swing(0, 0, soft)]),
    ]);
  }

  /// 腰を下ろす。1 で、ももが床と平行になる。
  Motion _sit(double depth, Timing t) {
    final long = frame.thigh + frame.shin;
    return body.position.to(y: -0.57 * long * depth, z: -0.28 * long * depth, timing: t);
  }

  ({double beat, Timing Function([double n]) quick, Timing soft}) _pace(double speed) {
    final beat = tempo(speed).beat;
    return (
      beat: beat,
      quick: ([n = 1]) => ease(0.14 * n * beat, easeInOut),
      soft: spring(duration: 0.45 * beat, bounce: switch (energy) { Energy.calm => 0.1, Energy.normal => 0.2, Energy.lively => 0.3 }),
    );
  }
}
