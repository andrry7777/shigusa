// shigusa: Flutter 接続層
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'core.dart';
import 'scene.dart';

/// モデルを表示する。動いている間は3Dの絵だけを描き直し、build は呼ばれない。
/// eye はカメラの位置、lookAt は見る点、floor は高さ0に影を受ける見えない床を置くか、
/// dark は暗い画面でも輪郭が見える光にするか。
class ModelView extends StatefulWidget {
  const ModelView({super.key, required this.model, this.eye = (1.6, 1.8, 4.4), this.lookAt = (0, 1, 0), this.floor = true, this.dark = false, this.semanticLabel});
  final Model model;
  final Vec3 eye, lookAt;
  final bool floor, dark;
  final String? semanticLabel;
  @override
  State<ModelView> createState() => _ModelViewState();
}

class _ModelViewState extends State<ModelView> {
  late Stage stage = Stage(widget.model, floor: widget.floor, dark: widget.dark);
  late Motion? shown = widget.model.whenShown();

  @override
  void initState() {
    super.initState();
    shown;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    engine.requestFrame = (cb) {
      SchedulerBinding.instance.scheduleFrameCallback((t) => cb(t.inMicroseconds / 1e6));
    };
    engine.reducedMotion = MediaQuery.disableAnimationsOf(context);
    engine.requestFrame(engine.frame); // 表示より先に始めた動きを動かし始める
  }

  @override
  void didUpdateWidget(ModelView old) {
    super.didUpdateWidget(old);
    if (old.model == widget.model && old.floor == widget.floor && old.dark == widget.dark) return;
    stage.dispose();
    stage = Stage(widget.model, floor: widget.floor, dark: widget.dark);
    if (old.model != widget.model) {
      shown?.stop();
      shown = widget.model.whenShown();
    }
  }

  @override
  void dispose() {
    shown?.stop();
    stage.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    image: true,
    label: widget.semanticLabel,
    child: stage.view(widget.eye, widget.lookAt),
  );
}

/// 状態を読む。変わったときだけ作り直される。
class StateBuilder<T> extends StatefulWidget {
  const StateBuilder(this.state, {super.key, required this.builder});
  final ModelState<T> state;
  final Widget Function(BuildContext context, T value) builder;
  @override
  State<StateBuilder<T>> createState() => _StateBuilderState<T>();
}

class _StateBuilderState<T> extends State<StateBuilder<T>> {
  void _changed() => setState(() {});
  @override
  void initState() {
    super.initState();
    widget.state.addListener(_changed);
  }

  @override
  void didUpdateWidget(StateBuilder<T> old) {
    super.didUpdateWidget(old);
    old.state.removeListener(_changed);
    widget.state.addListener(_changed);
  }

  @override
  void dispose() {
    widget.state.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, widget.state.value);
}
