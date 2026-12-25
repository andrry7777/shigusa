import 'package:shigusa/src/character.dart';
import 'package:shigusa/src/core.dart';

// 自分で作るキャラクター: 形を組み、body と head を決めれば、標準の動きがすべて使える
class Snowman extends Character {
  @override
  late final Part body, head;
  late final Part nose, hat;

  Snowman({super.energy}) {
    body = part(Sphere(0.55, color: 0xffffff), at: (0, 0.5, 0));
    head = body.part(
      Sphere(0.38, color: 0xffffff),
      at: (0, 0.8, 0),
      pivot: (0, -0.38, 0), // 首を中心に回る
    );
    nose = head.part(Cylinder(0.07, 0.3, top: 0, color: 0xff8a3d), at: (0, 0, 0.48), turn: (90, 0, 0));
    hat = head.part(Cylinder(0.24, 0.36, color: 0x2b3a67), at: (0, 0.48, 0));
  }

  // 自分だけの動き: 帽子を取って会釈する
  Motion bow() => sequence([
    together([hat.position.to(y: 0.35, timing: bouncy), head.rotation.to(x: 18, timing: ease(0.3))]),
    together([hat.position.to(y: 0), head.rotation.to(x: 0)]),
  ]);
}
