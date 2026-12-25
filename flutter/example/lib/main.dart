import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:shigusa/shigusa.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 種目はアプリのデータ。React 版と同じ JSON をそのまま読む
  final json = jsonDecode(await rootBundle.loadString('assets/exercises.json')) as Map<String, Object?>;
  final exercises = {for (final e in json.entries) e.key: Exercise.fromJson(e.value! as Map<String, Object?>)};
  runApp(MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xffff7a1a), brightness: Brightness.dark)),
    home: Demo(exercises: exercises),
  ));
}

/// 実機で試すための画面。キャラクターを選び、ボタンか本体のタップで動かす。
class Demo extends StatefulWidget {
  const Demo({super.key, required this.exercises});
  final Map<String, Exercise> exercises;
  @override
  State<Demo> createState() => _DemoState();
}

class _DemoState extends State<Demo> {
  static const labels = {'squat': 'スクワット', 'pushup': '腕立て伏せ', 'pullup': '懸垂', 'situp': '腹筋', 'lunge': 'ランジ'};
  final models = <String, Character>{'マネキン': shape(Build.man), 'ロボット': Robot(), 'うさぎ': Rabbit()};
  late String name = models.keys.first;
  Build body = Build.man;
  int count = 0;

  static Mannequin shape(Build b) => Mannequin(build: b, color: 0x26272c, joint: 0xff7a1a);
  void nextBody() => setState(() {
    body = Build.values[(body.index + 1) % Build.values.length];
    models['マネキン'] = shape(body);
    count = 0;
  });

  @override
  Widget build(BuildContext context) {
    final c = models[name]!;
    final motions = {'あいさつ': c.greet, 'ゆっくり5回': () => c.greet(times: 5, speed: 0.5), 'うなずく': c.nod, 'ジャンプ': c.jump, '喜ぶ': c.cheer, '悲しむ': c.sad};
    return Scaffold(
      backgroundColor: const Color(0xff101012),
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: SegmentedButton<String>(
              showSelectedIcon: false,
              segments: [for (final n in models.keys) ButtonSegment(value: n, label: Text(n))],
              selected: {name},
              onSelectionChanged: (s) => setState(() => name = s.first),
            ),
          ),
          Expanded(child: GestureDetector(onTap: c.greet, child: ModelView(key: ValueKey(c), model: c, dark: true, semanticLabel: name))),
          if (c is Mannequin) Text(count == 0 ? '種目を選んでください' : '$count 回目が終わりました'),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Wrap(spacing: 8, runSpacing: 4, alignment: WrapAlignment.center, children: [
              if (c is Mannequin) ...[
                for (final e in widget.exercises.entries)
                  FilledButton(
                    onPressed: () {
                      setState(() => count = 0);
                      c.play(e.value, times: 3, onRep: (n) => setState(() => count = n));
                    },
                    child: Text(labels[e.key] ?? e.key),
                  ),
                OutlinedButton(onPressed: nextBody, child: const Text('別の体型')),
              ],
              for (final m in motions.entries) FilledButton.tonal(onPressed: () => m.value(), child: Text(m.key)),
            ]),
          ),
        ]),
      ),
    );
  }
}
