import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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

  bool _busy = false;

  Future<void> refresh() async {
    final now = DateTime.now();
    if (_busy || now.difference(_last).inSeconds < 2) return;
    _last = now;
    _busy = true;
    try {
      final c = PaintingBinding.instance.imageCache;
      c.clear();
      c.clearLiveImages();
      // نحمّلها من جديد قبل ما نغيّر المفتاح، حتى تطلع فوراً بدون وميض أبيض
      await warm();
      epoch.value++;
    } finally {
      _busy = false;
    }
  }

  /// يحمّل كل صور اللعبة والشخصيات ويفكّها بالكاش (الويب والتطبيق). تنندعي قبل أول عرض.
  /// بعدها `Image.asset` يلگاها جاهزة بنفس اللحظة فما يطلع فراغ أبيض.
  static Future<void> warm() async {
    final List<String> paths;
    try {
      final m = await AssetManifest.loadFromAssetBundle(rootBundle);
      paths = m.listAssets().where((a) => (a.startsWith('assets/games/') || a.startsWith('assets/avatars/')) && a.endsWith('.webp')).toList();
    } catch (_) {
      return;
    }
    // الذاكرة: 20 صورة تقريباً، نضمن الكاش يسعها وما يطردها
    final cache = PaintingBinding.instance.imageCache;
    if (cache.maximumSizeBytes < 150 << 20) cache.maximumSizeBytes = 150 << 20;
    await Future.wait(paths.map(_load));
  }

  static Future<void> _load(String path) {
    final done = Completer<void>();
    final stream = AssetImage(path).resolve(ImageConfiguration.empty);
    late ImageStreamListener l;
    l = ImageStreamListener(
      (_, __) {
        if (!done.isCompleted) done.complete();
        stream.removeListener(l);
      },
      onError: (_, __) {
        if (!done.isCompleted) done.complete();
        stream.removeListener(l);
      },
    );
    stream.addListener(l);
    return done.future.timeout(const Duration(seconds: 8), onTimeout: () {});
  }
}
