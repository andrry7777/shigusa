// shigusa: コア(Flutter に依存しない部分)。
import 'dart:async';
import 'dart:math' as math;

/// 位置 x、速度 v、次へ進んでよければ余った秒数(まだなら -1)、完全に止まったか。
typedef Sample = ({double x, double v, double left, bool still});

/// 時間 t 秒の時点での位置と速度を答える「動き方」。
abstract interface class Timing {
  Sample at(double t, double from, double to, double v0);
}

/// ばね。duration 秒たつと次の動きへ進み、残りの小さな揺れは裏で続く。bounce は跳ね具合(0〜0.95)。
Timing spring({double duration = 0.5, double bounce = 0}) {
  final d = math.max(0.001, _finite(duration, 'spring の duration'));
  return _Spring(d, 2 * math.pi / d, 1 - _finite(bounce, 'spring の bounce').clamp(0, 0.95).toDouble());
}

/// 数でない値を、その場で断る。黙って通すと、部品が画面から消えて原因が分からなくなる。
double _finite(double value, String name) =>
    value.isFinite ? value : throw ArgumentError('$name は数で書いてください(受け取った値: $value)。');

/// 回数を確かめる。
int checkTimes(int times) => times >= 1 ? times : throw ArgumentError('times は 1 以上の整数で書いてください(受け取った値: $times)。');

/// 速さの倍率を確かめる。
double checkSpeed(double speed) =>
    speed.isFinite && speed > 0 ? speed : throw ArgumentError('speed は 0 より大きい数で書いてください(受け取った値: $speed)。');

class _Spring implements Timing {
  const _Spring(this.duration, this.w, this.z);
  final double duration, w, z;
  @override
  Sample at(double t, double from, double to, double v0) {
    if (t == double.infinity) return (x: to, v: 0, left: t, still: true);
    final d = from - to;
    final e = math.exp(-z * w * t);
    double x, v;
    if (z == 1) {
      final b = v0 + w * d;
      x = (d + b * t) * e;
      v = b * e - w * x;
    } else {
      final wd = w * math.sqrt(1 - z * z);
      final b = (v0 + z * w * d) / wd;
      final c = math.cos(wd * t), s = math.sin(wd * t);
      x = e * (d * c + b * s);
      v = e * wd * (b * c - d * s) - z * w * x;
    }
    final rest = 0.0005 * math.max(d.abs(), v0.abs() / w);
    final left = t >= duration ? t - duration : -1.0;
    return left >= 0 && x.abs() <= rest && v.abs() <= rest * w
        ? (x: to, v: 0, left: left, still: true)
        : (x: to + x, v: v, left: left, still: false);
  }
}

/// 進み具合 0〜1 を、動きの割合に変える関数。
typedef EaseCurve = double Function(double p);
double linear(double p) => p;
double easeIn(double p) => math.pow(p, 3).toDouble();
double easeOut(double p) => 1 - math.pow(1 - p, 3).toDouble();
double easeInOut(double p) =>
    p < 0.5 ? 4 * math.pow(p, 3).toDouble() : 1 - math.pow(2 - 2 * p, 3) / 2;

/// 決まった秒数で終わる動き方。
Timing ease(double duration, [EaseCurve curve = easeOut]) => _Ease(_finite(duration, 'ease の秒数'), curve);

class _Ease implements Timing {
  const _Ease(this.duration, this.curve);
  final double duration;
  final EaseCurve curve;
  @override
  Sample at(double t, double from, double to, double v0) {
    if (t >= duration) return (x: to, v: 0, left: t - duration, still: true);
    final p = t / duration;
    const h = 1e-4;
    final slope = (curve(p + h) - curve(p - h)) / (2 * h);
    return (x: from + (to - from) * curve(p), v: (to - from) * slope / duration, left: -1, still: false);
  }
}

/// 動きそのものを表すオブジェクト。親に渡されなければ、次のフレームで自動的に始まる。
abstract class Motion {
  Motion([List<Motion> children = const []]) {
    for (final c in children) {
      if (c._taken) throw StateError('同じ動きは1回しか使えません。使うたびに作り直してください(例: () => guide.greet())。');
      c._taken = true;
      engine._pending.remove(c);
      _essential |= c._essential;
    }
    engine._pending.add(this);
    engine._wake();
  }
  final _done = Completer<bool>();
  int _order = 0;
  bool _complete = true;

  /// 「動きを減らす」設定でも省かない動き。
  bool _essential = false;

  /// 始まったか、親に渡されたか。
  bool _taken = false;
  bool _halted = false;

  /// 最後まで動けば true、途中で止まるか別の動きに譲れば false。
  Future<bool> get finished => _done.future;

  /// 今の姿勢で止める。止めた動きは再開できない。
  void stop() {
    if (_done.isCompleted) return;
    _complete = false;
    // 済んだ手順に残っている、ばねの小さな揺れも止める
    if (engine._active.contains(this)) {
      for (final t in engine._tails) {
        if (t._order == _order) t._release();
      }
    }
    _release();
    _settle(false);
  }

  /// 一時停止する。resume() で続きから動く。
  void pause() => _halted = true;

  /// 一時停止したところから続ける。
  void resume() {
    _halted = false;
    engine._wake();
  }

  /// 一時停止しているか。
  bool get paused => _halted;

  void _settle(bool ok) {
    if (_done.isCompleted) return;
    engine._pending.remove(this);
    engine._active.remove(this);
    _done.complete(ok);
  }

  /// 時間を進める。続くなら -1、終わったら余った秒数。
  double _tick(double dt) {
    if (_done.isCompleted) return dt;
    if (_halted) return -1;
    final left = _advance(dt);
    if (left >= 0) _settle(_complete);
    return left;
  }

  /// loop は、くり返しの中か。くり返しは、あとから来た動きが終われば続きに戻る。
  void _begin(int order, bool loop);
  double _advance(double dt);
  void _release();
}

class _To extends Motion {
  _To(this.n, this.to, this.timing, {this.relative = false});
  final AnimatedNumber n;
  double to;
  final Timing timing;
  final bool relative;
  double t = 0, from = 0, v0 = 0;
  bool lost = false;
  @override
  void _begin(int order, bool loop) {
    _order = order;
    from = n.value;
    if (n._order > order && !(loop && !n._placed && !engine._running(n._order))) {
      lost = true;
      return;
    }
    n._order = order;
    n._placed = false;
    n._driver = this;
    v0 = n.velocity;
    if (relative) to += n._goal;
    n._goal = to;
  }

  @override
  double _advance(double dt) {
    t += dt;
    if (lost || n._driver != this) {
      _complete = n._order == _order; // 同じ動きの中の別の手順に譲ったときは、中断とは数えない
      return timing.at(t, from, to, 0).left; // 譲っても、残りの手順が早まらないように自分の時間は使う
    }
    final s = timing.at(t, from, to, v0);
    n.write(s.x, s.v);
    if (s.still) {
      n._driver = null;
    } else if (s.left >= 0) {
      engine._tails.add(this);
    }
    return s.left;
  }

  /// 次へ進んだあとの小さな揺れを続ける。止まるか、譲ったら true。
  bool _tail(double dt) {
    if (n._driver == this) _advance(dt);
    return n._driver != this;
  }

  @override
  void _release() {
    if (n._driver != this) return;
    n._driver = null;
    n._velocity = 0;
    n._goal = n._value;
  }
}

class _Sequence extends Motion {
  _Sequence(this.steps) : super(steps);
  final List<Motion> steps;
  int i = 0;
  bool loop = false;
  @override
  void _begin(int order, bool loop) {
    _order = order;
    this.loop = loop;
    if (steps.isNotEmpty) steps[0]._begin(order, loop);
  }

  @override
  double _advance(double dt) {
    while (i < steps.length) {
      final left = steps[i]._tick(dt);
      if (left < 0) return -1;
      _complete &= steps[i]._complete;
      dt = left;
      if (++i < steps.length) steps[i]._begin(_order, loop);
    }
    return dt;
  }

  @override
  void _release() {
    for (final m in steps.skip(i)) {
      m.stop();
    }
  }
}

class _Together extends Motion {
  _Together(this.parts) : super(parts);
  final List<Motion> parts;
  final done = <Motion>{};
  @override
  void _begin(int order, bool loop) {
    _order = order;
    for (final m in parts) {
      m._begin(order, loop);
    }
  }

  @override
  double _advance(double dt) {
    var left = parts.isEmpty ? dt : double.infinity;
    for (final m in parts) {
      if (done.contains(m)) continue;
      final l = m._tick(dt);
      if (l >= 0) {
        done.add(m);
        _complete &= m._complete;
      }
      left = math.min(left, l);
    }
    return left;
  }

  @override
  void _release() {
    for (final m in parts) {
      if (!done.contains(m)) m.stop();
    }
  }
}

class _Wait extends Motion {
  _Wait(this.seconds);
  final double seconds;
  double t = 0;
  @override
  void _begin(int order, bool loop) {}
  @override
  double _advance(double dt) => (t += dt) >= seconds ? t - seconds : -1;
  @override
  void _release() {}
}

class _Run extends Motion {
  _Run(this.fn);
  final void Function() fn;
  @override
  void _begin(int order, bool loop) {}
  @override
  double _advance(double dt) {
    try {
      fn();
    } catch (e, stack) {
      engine.onError(e, stack); // アプリの処理が失敗しても、動きは続ける
    }
    return dt;
  }

  @override
  void _release() {}
}

class _Repeat extends Motion {
  _Repeat(this.make, this.times);
  final Motion Function(int i) make;
  final int? times;
  Motion? now;
  int i = 0;
  @override
  void _begin(int order, bool loop) => _order = order;
  @override
  double _advance(double dt) {
    while (true) {
      if (now == null) {
        final next = make(i);
        if (next._taken) throw StateError('repeat には、呼ぶたびに新しい動きを作る関数を渡してください(例: repeat(() => guide.nod()))。');
        next._taken = true;
        engine._pending.remove(next);
        // 動きを減らす設定では、終わりのない飾りの動きを始めない
        if (dt == double.infinity && times == null) {
          if (!next._essential) return dt;
          dt = 0;
        }
        now = next;
        next._begin(_order, true);
      }
      final m = now!, left = m._tick(dt);
      if (left < 0) return -1;
      final stuck = left == dt && dt > 0 && times == null; // 時間を使わない動きの無限ループを防ぐ
      _complete &= m._complete;
      now = null;
      if (++i == times || stuck) return left;
      if (left == 0) return -1;
      dt = left;
    }
  }

  @override
  void _release() => now?.stop();
}

/// モデルに1つだけの主役の動き。新しい主役が始まると、前の主役は止まる。
/// 主役を譲った古い動きの続きが、あとから主役に戻ることはない。
class Lead extends Motion {
  Lead(this._model, this._inner, {bool loop = false, bool essential = false}) : _loop = loop, super([_inner]) {
    _essential = essential;
  }
  final Model _model;
  final Motion _inner;
  final bool _loop;
  Lead? _before;
  bool _lost = false;

  /// 種目のように、見せるための動きか。
  bool get essential => _essential;
  @override
  void _begin(int order, bool loop) {
    _order = order;
    final now = _model.lead;
    if (now != null && now._order > order) {
      _lost = true;
      return;
    }
    _before = now;
    _model.lead = this;
    _inner._begin(order, _loop);
  }

  @override
  double _advance(double dt) {
    if (_lost) {
      _complete = false;
      return dt;
    }
    final left = _inner._tick(dt);
    // 新しい動きが勢いを引き継いでから、前の動きを止める
    _before?.stop();
    _before = null;
    // くり返す種目は、途中で腕などを別の動きに譲っても、最後まで進めば完了と数える
    if (left >= 0) _complete = _loop || _inner._complete;
    return left;
  }

  @override
  void _release() {
    _before?.stop();
    _inner.stop();
  }
}

/// 順番に動かす。
Motion sequence(List<Motion> steps) => _Sequence(steps);

/// 同時に動かす。
Motion together(List<Motion> parts) => _Together(parts);

/// 何もせず待つ。
Motion wait(double seconds) => _Wait(_finite(seconds, 'wait の秒数'));

/// くり返す。times を省くと stop() するまで続く。1回ごとに動きを作り直すので、関数で渡す。
Motion repeat(Motion Function() make, {int? times}) => repeatIndexed((_) => make(), times: times);

/// repeat と同じで、make に 0 から数えた回を渡す。
Motion repeatIndexed(Motion Function(int i) make, {int? times}) => _Repeat(make, times == null ? null : checkTimes(times));

/// 動きの途中で処理を1つ挟む。
Motion run(void Function() fn) => _Run(fn);

/// 毎フレーム変わる数値。
class AnimatedNumber {
  AnimatedNumber(this._owner, this._value) : _goal = _value;
  final Part _owner;
  double _value;
  double _velocity = 0;
  double _goal; // 向かっている先
  int _order = 0;
  bool _placed = false; // set() で置いた値か。くり返しの動きも、これは取り返さない
  Motion? _driver;
  double get value => _value;
  double get velocity => _velocity;
  Motion to(double target, [Timing? timing]) => _To(this, _finite(target, '動かす先の値'), timing ?? spring());

  /// 向かっている先から、さらに amount だけ動かす(止まっていれば今の値から)。
  Motion by(double amount, [Timing? timing]) => _To(this, _finite(amount, '動かす量'), timing ?? spring(), relative: true);

  /// 動かさずに今すぐ変える(ドラッグなど)。velocity を渡すと次の動きに勢いが乗る。
  void set(double value, {double velocity = 0}) {
    _finite(value, '置く値');
    _driver = null;
    _order = ++engine._order;
    _placed = true;
    _goal = value;
    write(value, velocity);
    engine._wake();
  }

  void write(double value, double velocity) {
    _value = value;
    _velocity = velocity;
    engine._dirty.add(_owner.model);
  }
}

/// たまにしか変わらない状態(あいさつ中か、など)。
class ModelState<T> {
  ModelState(this._value);
  T _value;
  final _listeners = <void Function()>{};
  T get value => _value;
  set value(T next) {
    if (next == _value) return;
    _value = next;
    for (final l in [..._listeners]) {
      l();
    }
  }

  void addListener(void Function() l) => _listeners.add(l);
  void removeListener(void Function() l) => _listeners.remove(l);
}

/// x, y, z の3つの数値をまとめたもの。軸ごとにも動かせる。
class AnimatedVector {
  AnimatedVector._(Part owner, double initial)
    : x = AnimatedNumber(owner, initial),
      y = AnimatedNumber(owner, initial),
      z = AnimatedNumber(owner, initial);
  final AnimatedNumber x, y, z;
  Motion to({double? x, double? y, double? z, double? all, Timing? timing}) => together([
    if (x ?? all case final v?) this.x.to(v, timing),
    if (y ?? all case final v?) this.y.to(v, timing),
    if (z ?? all case final v?) this.z.to(v, timing),
  ]);

  /// 動かさずに今すぐ変える。
  void set({double? x, double? y, double? z, double? all}) {
    if (x ?? all case final v?) this.x.set(v);
    if (y ?? all case final v?) this.y.set(v);
    if (z ?? all case final v?) this.z.set(v);
  }

  /// 向かっている先から、さらに動かす。
  Motion by({double? x, double? y, double? z, double? all, Timing? timing}) => together([
    if (x ?? all case final v?) this.x.by(v, timing),
    if (y ?? all case final v?) this.y.by(v, timing),
    if (z ?? all case final v?) this.z.by(v, timing),
  ]);
}

typedef Vec3 = (double, double, double);

/// 向き(四元数)。x, y, z, w の順。
typedef Quat = (double, double, double, double);
Quat _mul(Quat p, Quat q) {
  final (a, b, c, d) = p;
  final (x, y, z, w) = q;
  return (d * x + a * w + b * z - c * y, d * y - a * z + b * w + c * x, d * z + a * y - b * x + c * w, d * w - a * x - b * y - c * z);
}

Quat _inverse(Quat q) => (-q.$1, -q.$2, -q.$3, q.$4);
Vec3 _cross(Vec3 a, Vec3 b) => (a.$2 * b.$3 - a.$3 * b.$2, a.$3 * b.$1 - a.$1 * b.$3, a.$1 * b.$2 - a.$2 * b.$1);
double _dot(Vec3 a, Vec3 b) => a.$1 * b.$1 + a.$2 * b.$2 + a.$3 * b.$3;
double length(Vec3 a) => math.sqrt(_dot(a, a));

/// a + b × k
Vec3 add(Vec3 a, Vec3 b, [double k = 1]) => (a.$1 + b.$1 * k, a.$2 + b.$2 * k, a.$3 + b.$3 * k);
Vec3 _times(Vec3 a, double k) => (a.$1 * k, a.$2 * k, a.$3 * k);
Vec3 _unit(Vec3 a) {
  final n = length(a);
  return n == 0 ? a : _times(a, 1 / n);
}

Vec3 spin(Quat q, Vec3 v) {
  final u = (q.$1, q.$2, q.$3), t = _cross(u, v);
  return add(add(v, t, 2 * q.$4), _cross(u, t), 2);
}

/// 度で書いた回転。X、Y、Z の順にかける。
Quat degrees(double x, double y, double z) {
  const k = math.pi / 360;
  return _mul(_mul((math.sin(x * k), 0, 0, math.cos(x * k)), (0, math.sin(y * k), 0, math.cos(y * k))), (0, 0, math.sin(z * k), math.cos(z * k)));
}

/// 3本の軸から向きを作る。
Quat _facing(Vec3 x, Vec3 y, Vec3 z) {
  final w = 1 + x.$1 + y.$2 + z.$3;
  final Quat q = w > 0.01
      ? (y.$3 - z.$2, z.$1 - x.$3, x.$2 - y.$1, w)
      : x.$1 > y.$2 && x.$1 > z.$3
      ? (1 + x.$1 - y.$2 - z.$3, y.$1 + x.$2, z.$1 + x.$3, y.$3 - z.$2)
      : y.$2 > z.$3
      ? (y.$1 + x.$2, 1 + y.$2 - x.$1 - z.$3, z.$2 + y.$3, z.$1 - x.$3)
      : (z.$1 + x.$3, z.$2 + y.$3, 1 + z.$3 - x.$1 - y.$2, x.$2 - y.$1);
  return _blend(q, q, 0);
}

Quat _blend(Quat a, Quat b, double k) {
  final m = a.$1 * b.$1 + a.$2 * b.$2 + a.$3 * b.$3 + a.$4 * b.$4 < 0 ? -k : k, j = 1 - k;
  final x = a.$1 * j + b.$1 * m, y = a.$2 * j + b.$2 * m, z = a.$3 * j + b.$3 * m, w = a.$4 * j + b.$4 * m;
  final n = math.sqrt(x * x + y * y + z * z + w * w);
  return (x / n, y / n, z / n, w / n);
}

/// 表面の仕上げ。metal は金属らしさ、rough はざらつき(どちらも 0〜1)。
class Finish {
  const Finish({this.metalness = 0, this.rough = 0.5});
  final double metalness, rough;
  static const soft = Finish(rough: 0.8);
  static const satin = Finish(rough: 0.5);
  static const gloss = Finish(rough: 0.25);
  static const metal = Finish(metalness: 1, rough: 0.25);
}

/// 形。描画ライブラリに依存しない、ただのデータ。color は 0xRRGGBB。
sealed class Shape {
  const Shape({this.color = 0xcccccc, this.finish = Finish.soft});
  final int color;
  final Finish finish;
}

/// 箱。round は角の丸み。
class Box extends Shape {
  const Box(this.size, {this.round = 0, super.color, super.finish});
  final Vec3 size;
  final double round;
}

/// つぶした球。x, y, z それぞれの半径を渡す。
class Oval extends Shape {
  const Oval(this.radii, {super.color, super.finish});
  final Vec3 radii;
}

/// 球。
class Sphere extends Oval {
  const Sphere(double radius, {super.color, super.finish}) : super((radius, radius, radius));
}

/// 円柱。top は上の半径で、0 にすると円すいになる。
class Cylinder extends Shape {
  const Cylinder(this.radius, this.height, {double? top, super.color, super.finish}) : top = top ?? radius;
  final double radius, height, top;
}

/// 両端の丸い棒。height は丸みを含む全長。
class Capsule extends Shape {
  const Capsule(this.radius, this.height, {super.color, super.finish});
  final double radius, height;
}

/// loft の断面。[高さ, 横の半径, 前後の半径, 前へのずれ, 横へのずれ]。ずれは省ける。
typedef Section = List<double>;

/// loft のなだらかなふくらみ。[横の位置, 高さ, 横の広がり, 縦の広がり, 押し出す量]。量が負なら後ろへふくらむ。
typedef Bump = List<double>;

/// loft の筋肉のような盛り上がり。まわりの向き(度。0 が前、90 が左)と高さを中心に、外へ押し出す。push が負なら溝になる。
/// 重なった所は高い方が残るので、間に筋が入る。
class Muscle {
  const Muscle(this.angle, this.y, this.wide, this.tall, this.push, {this.soft = 1.5});
  final double angle, y;

  /// 広がり。wide はまわり(度)、tall は縦。
  final double wide, tall;
  final double push;

  /// 1 で縁がくっきり、2 でなだらか。
  final double soft;
}

/// 高さごとのだ円を、なめらかにつないだ形。体や手足の輪郭に使う。square を 2 より大きくすると角ばる。
class Loft extends Shape {
  const Loft(this.sections, {this.square = 2, this.bumps = const [], this.muscles = const [], super.color, super.finish});
  final List<Section> sections;
  final double square;
  final List<Bump> bumps;
  final List<Muscle> muscles;
}

/// 輪。床に平らに置いた向き。tube は輪の太さ(半径)。
class Ring extends Shape {
  const Ring(this.radius, this.tube, {super.color, super.finish});
  final double radius, tube;
}

/// 3Dモデルの部品。値はどれも「最初に置いた姿勢からの差」。
class Part {
  Part._(this.model, this.shape, Vec3 at, this.pivot, Vec3 turn, this.parent)
    : home = add(add(at, pivot), parent?.pivot ?? (0, 0, 0), -1),
      _tilt = degrees(turn.$1, turn.$2, turn.$3);
  final Model model;
  final Shape? shape;
  final Vec3 pivot, home;
  final Part? parent;
  final Quat _tilt;

  /// solve() が決めた向きと位置(接続層とテンプレート用)。
  Quat? aim;
  Vec3? put;
  final children = <Part>[];
  late final position = AnimatedVector._(this, 0);

  /// 度数法。
  late final rotation = AnimatedVector._(this, 0);
  late final scale = AnimatedVector._(this, 1);

  /// 今の向き。親から見た値。
  Quat get facing => aim ?? _mul(_tilt, degrees(rotation.x.value, rotation.y.value, rotation.z.value));

  /// root から見た関節の位置と向き。途中の部品の拡大は考えない。
  ({Vec3 p, Quat q}) get joint {
    final up = parent;
    if (up == null) return (p: (0, 0, 0), q: (0, 0, 0, 1));
    final (:p, :q) = up.joint;
    return (p: add(p, spin(q, place)), q: _mul(q, facing));
  }

  /// 今の関節の位置。親から見た値。
  Vec3 get place => put ?? add(home, (position.x.value, position.y.value, position.z.value));

  /// この部品にくっついて動く子の部品を作る。
  /// at は親の中心から見た位置、pivot は回転の中心(腕なら肩)。
  /// turn は最初の傾き(度)。pivot を中心に傾け、子の部品もいっしょに傾く。
  Part part(Shape? shape, {Vec3 at = (0, 0, 0), Vec3 pivot = (0, 0, 0), Vec3 turn = (0, 0, 0)}) {
    final child = Part._(model, shape, at, pivot, turn, this);
    children.add(child);
    return child;
  }
}

/// 2本の骨(ももとすね、上腕と前腕)と先端(足、手)。
/// 先端の置き場所を決めると、ひざやひじの角度は自動で決まる。
class Limb {
  Limb._(this.upper, this.lower, this.end, this.home, this._bend, this.held)
    : reach = AnimatedVector._(upper, 0),
      turn = AnimatedVector._(upper, 0),
      hold = AnimatedNumber(upper, held);
  final Part upper, lower, end;

  /// 先端の最初の置き場所。
  final Vec3 home;
  final Vec3 _bend;
  final double held;

  /// 先端の置き場所(home からの差)と、先端の向き(度)。
  final AnimatedVector reach, turn;

  /// 1 なら置き場所に固定する。0 なら固定せず、部品の回転どおりに動く。
  final AnimatedNumber hold;

  /// つかんでいる部品。決めると、置き場所はその部品の中心になり、部品についていく。
  Part? grip;

  void _solve() {
    final k = hold.value;
    upper.aim = lower.aim = end.aim = null;
    if (k <= 0) return;
    final a = length(lower.home), b = length(end.home), from = upper.joint.p, base = upper.parent!.joint.q;
    final to = add(grip?.joint.p ?? home, (reach.x.value, reach.y.value, reach.z.value));
    final gap = add(to, from, -1), far = math.min(math.max(length(gap), (a - b).abs() + 1e-4), (a + b) * 0.9999), u = _unit(gap);
    final side = _bend.$3 < 0 ? -1.0 : 1.0, pole = spin(base, _bend), w = _unit(add(pole, u, -_dot(pole, u)));
    final cos = (a * a + far * far - b * b) / (2 * a * far), sin = math.sqrt(math.max(0, 1 - cos * cos));
    final first = add(_times(u, cos), w, sin), second = _unit(add(_times(u, far), first, -a));
    final x = _times(_unit(_cross(u, w)), -side); // 曲げ伸ばしの軸
    Quat aimed(Vec3 d) {
      final y = _times(d, -1);
      return _facing(x, y, _cross(x, y));
    }

    final q1 = aimed(first), q2 = aimed(second), q3 = degrees(turn.x.value, turn.y.value, turn.z.value);
    upper.aim = _blend(upper.facing, _mul(_inverse(base), q1), k);
    lower.aim = _blend(lower.facing, _mul(_inverse(q1), q2), k);
    end.aim = _blend(end.facing, _mul(_inverse(q2), q3), k);
  }
}

/// デザインモデルの土台。継承して、部品・状態・動きを書く。
abstract class Model {
  final _listeners = <void Function()>{};

  /// モデル全体。これを動かすと全部の部品がついてくる。
  late final root = Part._(this, null, (0, 0, 0), (0, 0, 0), (0, 0, 0), null);
  Part part(Shape? shape, {Vec3 at = (0, 0, 0), Vec3 pivot = (0, 0, 0), Vec3 turn = (0, 0, 0)}) =>
      root.part(shape, at: at, pivot: pivot, turn: turn);

  final limbs = <Limb>[];

  /// 関節が2つある腕や足を作る。bend はひざやひじが向く方向、hold は最初から先端を固定するなら 1。
  Limb limb(Part upper, Part lower, Part end, {required Vec3 bend, Vec3? home, double hold = 0}) {
    final l = Limb._(upper, lower, end, home ?? end.joint.p, bend, hold);
    limbs.add(l);
    return l;
  }

  /// 描く直前に、固定した手足の関節の角度を決める。
  void solve() => solveLimbs();
  void solveLimbs() {
    for (final l in limbs) {
      l._solve();
    }
  }

  /// 今の主役の動き(テンプレート用)。
  Lead? lead;
  int _views = 0;
  bool _visible = false;
  Motion? _shown;

  /// 画面に出ている間の動き。表示が始まると動き、どの画面からも消えると止まる。
  Motion? whenShown() => null;

  /// どの画面からも消えたときに呼ばれる。
  void whenHidden() {}

  /// 表示を始めたことを知らせる。戻り値の関数を、表示をやめるときに呼ぶ。
  void Function() show() {
    _views++;
    if (!_visible) {
      _visible = true;
      _shown = whenShown();
    }
    var on = true;
    return () {
      if (!on) return;
      on = false;
      _views--;
      // すぐに出し直されたとき(画面の組み替えなど)は、止めずに続ける
      scheduleMicrotask(() {
        if (_views > 0 || !_visible) return;
        _visible = false;
        _shown?.stop();
        _shown = null;
        whenHidden();
      });
    };
  }

  /// 見た目が変わったフレームごとに1回だけ呼ばれる。
  void addListener(void Function() l) => _listeners.add(l);
  void removeListener(void Function() l) => _listeners.remove(l);
}

/// 全モデル共通の時計。フレームの知らせ方だけを外から差し替える。
class Engine {
  /// true なら、名前で呼ぶ動きを一瞬で終わらせる。種目は見せるための動きなので、設定に関係なく動く。
  bool reducedMotion = false;

  /// 1フレームで進める時間の上限(秒)。重いフレームのあとや、裏に回っていたアプリに戻ったときに、動きが飛ばないようにする。
  double maxStep = 0.1;

  /// onRep や run に渡した処理が失敗したときに呼ばれる。ほかの動きは止まらない。
  void Function(Object error, StackTrace stack) onError = (error, stack) => Zone.current.handleUncaughtError(error, stack);
  int _order = 0;
  final _pending = <Motion>{}, _active = <Motion>{};
  final _tails = <_To>{};
  final _dirty = <Model>{};
  double? _last;
  bool _asked = false;
  int _ticket = 0;

  /// 次のフレームを頼む方法。渡された関数を、秒で表した時刻を付けて1回呼ぶ。
  void Function(void Function(double seconds)) requestFrame = (_) {};

  void _wake() {
    if (_asked) return;
    _asked = true;
    final ticket = ++_ticket;
    // 直接 frame() を呼ばれても、頼んだフレームが重ならない
    requestFrame((s) {
      if (ticket == _ticket) frame(s);
    });
  }

  /// 時計を now 秒まで進める。ふつうは自動で呼ばれる。テストから進めるときに使う。
  void frame(double now) {
    _asked = false;
    _ticket++;
    final dt = _last == null ? 0.0 : math.min(math.max(0.0, now - _last!), maxStep);
    for (final m in [..._tails]) {
      if (m._tail(dt)) _tails.remove(m);
    }
    for (final m in [..._active]) {
      _step(m, () => m._tick(dt));
    }
    for (final m in [..._pending]) {
      if (!_pending.remove(m)) continue;
      _active.add(m);
      m
        .._taken = true
        .._order = ++_order;
      _step(m, () {
        m._begin(m._order, false);
        m._tick(reducedMotion && !m._essential ? double.infinity : 0);
      });
    }
    final dirty = [..._dirty];
    _dirty.clear();
    for (final model in dirty) {
      for (final l in [...model._listeners]) {
        try {
          l();
        } catch (e, stack) {
          onError(e, stack);
        }
      }
    }
    final busy = _active.isNotEmpty || _pending.isNotEmpty || _tails.isNotEmpty;
    _last = busy ? now : null;
    if (busy) _wake();
  }

  /// 動いているものをすべて止める(テスト用)。
  void stopAll() {
    for (final m in [..._active, ..._pending]) {
      m.stop();
    }
    _tails.clear();
    _last = null;
    _asked = false;
  }

  bool _running(int order) => _active.any((m) => m._order == order);

  /// 1つの動きが失敗しても、ほかの動きと次のフレームに影響させない。
  void _step(Motion m, void Function() go) {
    if (!_active.contains(m)) return;
    try {
      go();
    } catch (e, stack) {
      m.stop();
      onError(e, stack);
    }
  }
}

final engine = Engine();
