// الرجوع من الخلفية: flutter test tools/life_test.dart
// كل لعبة على نفس الجهاز: إذا التطبيق راح للخلفية (طلع للرئيسية، قفل الشاشة)
// اللعبة توگف بقائمة الإيقاف، وما تكمل وهو مو شايفها.
// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lamma/core/loop.dart';
import 'package:lamma/core/profile.dart';
import 'package:lamma/core/sfx.dart';
import 'package:lamma/games/registry.dart';
import 'package:lamma/ui/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget app(Widget home) => MaterialApp(
      theme: buildTheme(),
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: const [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
      home: home,
    );

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({'name': 'تجربة', 'avatar': '🐼'});
    Sfx.enabled = false;
    Sfx.testMute = true;
    await Profile.I.load();
  });

  for (final g in games.where((g) => g.local)) {
    testWidgets('${g.title}: الخلفية توگف اللعبة', (t) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final n = g.counts?.first ?? math.max(2, g.minPlayers);
      final w = g.play != null ? g.play!(1, [false, for (var i = 1; i < n; i++) true]) : g.build(n, false);
      await t.pumpWidget(app(w));
      for (var i = 0; i < 20; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      final st = t.state<LoopState>(find.byWidgetPredicate((x) => x is StatefulWidget && t.state(find.byWidget(x)) is LoopState).first);
      expect(st.paused, isFalse, reason: 'شغالة قبل');
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      await t.pump(const Duration(milliseconds: 300));
      expect(st.paused, isTrue, reason: 'وگفت لمّن راح للخلفية');
      expect(find.text('إيقاف مؤقت'), findsOneWidget, reason: 'قائمة الإيقاف طالعة');
      final before = st.time;
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(st.time, before, reason: 'الوقت ما يمشي وهي واگفة');
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.tap(find.text('متابعة'));
      for (var i = 0; i < 5; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(st.paused, isFalse, reason: 'ترجع تكمل بـ«متابعة»');
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
    });
  }
}
