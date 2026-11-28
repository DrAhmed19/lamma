import 'package:flutter/material.dart';

import '../net/wake_stub.dart' if (dart.library.js_interop) '../net/wake_web.dart';

/// بعد ما التطبيق يروح للخلفية ويرجع، المتصفح/النظام أحياناً يرمي صور الـGPU فتختفي
/// أيقونات الألعاب والصور الرمزية (تبقى بطاقات فاضية). هنا نمسح كاش الصور ونرفع
/// رقم الجيل، و`GameArt`/`Avatar` يعيدون تحميل صورهم بمفتاح جديد.
class ImgFix with WidgetsBindingObserver {
  ImgFix._();
  static final I = ImgFix._();

  /// رقم جيل الصور؛ يتغير كل رجوعة
  static final epoch = ValueNotifier<int>(0);

  DateTime? _away;
  DateTime _last = DateTime.fromMillisecondsSinceEpoch(0);
  bool _started = false;

  void start() {
    if (_started) return;
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    // الويب: الآيفون وبعض المتصفحات ما يبلّغون دائماً
    onPageBack(() => refresh());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.paused || s == AppLifecycleState.hidden) {
      _away ??= DateTime.now();
    } else if (s == AppLifecycleState.resumed) {
      final a = _away;
      _away = null;
      // رجوع سريع (إشعار، نافذة) ما يحتاج
      if (a != null && DateTime.now().difference(a).inMilliseconds < 800) return;
      refresh();
    }
  }

  @override
  void didHaveMemoryPressure() => refresh();

  void refresh() {
    final now = DateTime.now();
    if (now.difference(_last).inSeconds < 2) return;
    _last = now;
    final c = PaintingBinding.instance.imageCache;
    c.clear();
    c.clearLiveImages();
    epoch.value++;
  }
}
