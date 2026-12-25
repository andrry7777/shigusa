// shigusa: Flutter 接続層
import 'package:flutter/rendering.dart';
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
  late Stage stage = _stage();
  late void Function() hide = widget.model.show();
  bool visible = false;
  Stage _stage() => Stage(widget.model, floor: widget.floor, dark: widget.dark);

  // ---- 時計。見えている ModelView が1つもなければ、フレームを頼まずに待つ ----
  static int _seen = 0;
  static int? _waiting;
  static void Function(double seconds)? _held;
  static void _requestFrame(void Function(double seconds) frame) {
    if (_seen == 0) {
      _held = frame;
      return;
    }
    if (_waiting case final id?) SchedulerBinding.instance.cancelFrameCallbackWithId(id);
    _waiting = SchedulerBinding.instance.scheduleFrameCallback((t) {
      _waiting = null;
      frame(t.inMicroseconds / 1e6);
    });
  }

  /// モデルごとの、見えている数と、隠れている間だけ止めた動き。
  static final _views = Expando<int>(), _paused = Expando<Motion>();

  /// ほかの画面の下に隠れたら時間を止め、戻ったら続きから動かす。
  void _look(Model model, bool on) {
    _seen += on ? 1 : -1;
    final count = _views[model] = (_views[model] ?? 0) + (on ? 1 : -1);
    if (on && count == 1) {
      _paused[model]?.resume();
      _paused[model] = null;
    } else if (count == 0) {
      if (model.lead case final lead? when !lead.paused) _paused[model] = lead..pause();
    }
    if (_held case final frame? when _seen > 0) {
      _held = null;
      _requestFrame(frame);
    }
  }

  @override
  void initState() {
    super.initState();
    hide;
    engine.requestFrame = _requestFrame;
    _requestFrame(engine.frame); // 表示より先に始めた動きを動かし始める
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    engine.reducedMotion = MediaQuery.disableAnimationsOf(context);
    final now = TickerMode.valuesOf(context).enabled;
    if (now == visible) return;
    visible = now;
    _look(widget.model, now);
  }

  @override
  void didUpdateWidget(ModelView old) {
    super.didUpdateWidget(old);
    if (old.model == widget.model && old.floor == widget.floor && old.dark == widget.dark) return;
    stage.dispose();
    stage = _stage();
    if (old.model == widget.model) return;
    hide();
    hide = widget.model.show();
    if (!visible) return;
    _look(old.model, false);
    _look(widget.model, true);
  }

  @override
  void dispose() {
    if (visible) _look(widget.model, false);
    hide();
    stage.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    image: true,
    label: widget.semanticLabel,
    child: _Fill(child: stage.view(widget.eye, widget.lookAt)),
  );
}

/// 使える場所いっぱいに広げる。広さが決まらないときは、直し方を伝える。
class _Fill extends SingleChildRenderObjectWidget {
  const _Fill({super.child});
  @override
  RenderObject createRenderObject(BuildContext context) => _RenderFill();
}

class _RenderFill extends RenderProxyBox {
  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  void performLayout() {
    if (!constraints.hasBoundedWidth || !constraints.hasBoundedHeight) {
      final side = constraints.hasBoundedHeight ? '幅' : '高さ';
      throw FlutterError.fromParts([
        ErrorSummary('ModelView の$sideが決まりません。'),
        ErrorDescription('ModelView は使える場所いっぱいに広がるので、ListView や Column の中では大きさを決める必要があります。'),
        ErrorHint('SizedBox(height: 300, child: ModelView(...)) のように囲むか、Column の中なら Expanded で囲んでください。'),
      ]);
    }
    size = constraints.biggest;
    child?.layout(BoxConstraints.tight(size));
  }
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
