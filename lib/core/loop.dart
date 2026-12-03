import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'perf.dart';

enum GamePhase { countdown, play, over }

/// أساس كل لعبة: حلقة إطارات ثابتة (60/120 إطار) مع إيقاف مؤقت.
abstract class LoopState<T extends StatefulWidget> extends State<T>
    with SingleTickerProviderStateMixin<T> {
  late final Ticker _ticker;

  /// يتغير كل إطار حتى يعيد الرسام الرسم.
  final ValueNotifier<int> frame = ValueNotifier<int>(0);
  Duration _last = Duration.zero;

  /// الوقت بالثواني منذ بداية اللعبة (لا يحسب وقت الإيقاف).
  double time = 0;
  bool paused = false;

  /// أونلاين: وصلت أول حالة من السيرفر؟ (كل لعبة تحددها)
  bool get ready => true;
  bool? _wasReady;

  AppLifecycleListener? _life;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick)..start();
    // التطبيق راح للخلفية: اللعبة تتجمد (ما تكمل والتلفون بالجيب)، ولمّن يرجع تكمل وحدها بدون نافذة
    _life = AppLifecycleListener(onHide: _onHide, onShow: _onShow);
  }

  bool _frozen = false;

  void _onHide() {
    if (!mounted || paused || !pauseInBackground) return;
    // بس اللعبة اللي قدامه (مو لعبة مغطاة بشاشة ثانية)
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return;
    _frozen = true;
    setState(() => paused = true);
  }

  void _onShow() {
    if (!mounted || !_frozen) return;
    _frozen = false;
    setState(() => paused = false);
  }

  /// توگف لمّن التطبيق يروح للخلفية؟ (ألعاب الأونلاين تكمل بالسيرفر على أي حال)
  bool get pauseInBackground => true;

  void _onTick(Duration elapsed) {
    var dt = (elapsed - _last).inMicroseconds / 1e6;
    _last = elapsed;
    if (dt > 0 && dt < 2) perfFrame(dt);
    if (dt > 0.05) dt = 0.05;
    if (dt < 0) dt = 0;
    if (!paused) {
      time += dt;
      update(dt);
    }
    frame.value++;
    // أول ما توصل حالة السيرفر نعيد بناء الشاشة، حتى ما تبقى على "جارٍ الاتصال"
    // (قبل كانت تفتح بس بعد الإيقاف المؤقت لأن هو اللي يعيد البناء)
    // انتباه: حتى بأول تكّة نعيد البناء إذا صارت جاهزة. البناء الأول صار قبل التكّة
    // (والحالة بعدها ما واصلة)، فإذا وصلت قبل أول تكّة (الغرفة المحلية، ضد الكمبيوتر)
    // كانت الشاشة تبقى على «جارٍ الاتصال» السودة لحد الإيقاف المؤقت.
    final r = ready;
    if (r != _wasReady) {
      final first = _wasReady == null;
      _wasReady = r;
      if ((!first || r) && mounted) setState(() {});
    }
  }

  void update(double dt);

  /// يرجع اللعبة لبدايتها.
  void restart();

  /// الخروج من اللعبة (لسان الخروج بعد الضغط المطوّل). ماكو نافذة إيقاف.
  Future<void> openPause() async {
    if (!mounted) return;
    // pop مو maybePop: الـPopScope بالغلاف يمنع الرجوع العادي (حتى ما يطلع بالغلط)
    Navigator.of(context).pop();
  }

  @override
  void dispose() {
    _life?.dispose();
    _ticker.dispose();
    frame.dispose();
    super.dispose();
  }
}
