// الكمبيوتر على نفس الجهاز: flutter test tools/bots_ui_test.dart
// كل لعبة بيها كمبيوتر، بكل مستوى: من شاشة اللعبة الحقيقية، لاعب واحد ضد الكمبيوتر
// (أنا ما ألعب). الكمبيوتر لازم يتحرك وحده، واللعبة ما تعلق.
// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lamma/core/profile.dart';
import 'package:lamma/core/sfx.dart';
import 'package:lamma/games/domino.dart';
import 'package:lamma/games/registry.dart';
import 'package:lamma/net/session.dart';
import 'package:lamma/ui/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget app(Widget home) => MaterialApp(
      theme: buildTheme(),
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: const [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
      home: home,
    );

/// الحالة بدون الوقت (حتى نعرف إذا صار شي حقيقي)
String sig(Map<String, dynamic> j) {
  final m = Map.of(j)..removeWhere((k, _) => k == 'time' || k == 't' || k == 'rng' || k == 'seed');
  return jsonEncode(m);
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({'name': 'تجربة', 'avatar': '🐼'});
    Sfx.enabled = false;
    Sfx.testMute = true;
    await Profile.I.load();
  });

  for (final g in games.where((g) => g.play != null)) {
    for (var level = 0; level < (g.levels?.length ?? 1); level++) {
      testWidgets('${g.title} مستوى $level: الكمبيوتر يلعب وحده', (t) async {
        t.view.physicalSize = const Size(390, 844);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        LocalSession.debugLast = null;
        debugDominoModel = null;
        final n = g.counts?.first ?? 2;
        // الكمبيوتر أول لاعب (بألعاب الدور هو يبدي، فلازم يتحرك بدون ما أسوي شي)
        await t.pumpWidget(app(g.play!(level, [true, for (var i = 1; i < n; i++) i < n - 1])));
        Map<String, dynamic> model() => g.id == 'domino' ? debugDominoModel!().toJson() : LocalSession.debugLast!.model.toJson();
        await t.pump(const Duration(milliseconds: 100));
        final seen = <String>{sig(model())};
        // 40 ثانية (ويا العد التنازلي): أنا ما ألمس شي، والكمبيوتر لازم يغيّر الحالة (يلعب، يسحب، يضغط...)
        for (var i = 0; i < 440; i++) {
          await t.pump(const Duration(milliseconds: 100));
          seen.add(sig(model()));
        }
        expect(t.takeException(), isNull);
        expect(seen.length, greaterThan(1), reason: 'الكمبيوتر ما سوّى شي بـ40 ثانية');
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 1));
      });
    }
  }
}
