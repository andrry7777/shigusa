import 'package:shigusa/src/core.dart';

final bouncy = spring(duration: 0.5, bounce: 0.4);

class RobotModel extends Model {
  late final Part body, head, arm;

  // 形: 部品を作って、親にくっつける
  RobotModel() {
    body = part(Box((1, 1.2, 0.7), round: 0.15, color: 0x4f7cff, finish: Finish.gloss), at: (0, 0.6, 0));
    head = body.part(Sphere(0.4, color: 0xffd166, finish: Finish.metal), at: (0, 1, 0));
    arm = body.part(
      Capsule(0.12, 0.8, color: 0xef476f),
      at: (0.65, 0.1, 0),
      pivot: (0, 0.3, 0), // 肩を中心に回る
    );
  }

  // 状態: たまに変わるもの
  final greeting = ModelState(false);

  // 動き: メソッドで書く
  Motion idle() => repeat(() => sequence([
    body.position.to(y: 0.08, timing: ease(1, easeInOut)),
    body.position.to(y: 0, timing: ease(1, easeInOut)),
  ]));

  Motion greet() {
    greeting.value = true;
    return sequence([
      together([arm.rotation.to(z: 150, timing: bouncy), head.rotation.to(z: -12)]),
      arm.rotation.to(z: 120, timing: ease(0.15)),
      arm.rotation.to(z: 150, timing: ease(0.15)),
    ]);
  }

  // 縮んでから跳ねる
  Motion jump() {
    final Part(:position, :scale) = root;
    return sequence([
      scale.to(x: 1.15, y: 0.8, z: 1.15, timing: ease(0.15)),
      together([scale.to(all: 1, timing: bouncy), position.to(y: 0.6, timing: ease(0.25))]),
      position.to(y: 0, timing: ease(0.25, easeIn)),
    ]);
  }

  Motion rest() {
    greeting.value = false;
    return together([arm.rotation.to(z: 0), head.rotation.to(z: 0)]);
  }
}
