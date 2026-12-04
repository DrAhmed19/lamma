// لقطات للمراجعة: SHOT_DIR=/مسار flutter test tools/shots_test.dart
// الرئيسية، ونافذة كل لعبة، وشاشة الإعداد، وكل لعبة بنص اللعب (ضد الكمبيوتر)، بحجم تلفون.
// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'dart:io';
import 'dart:ui' show ImageByteFormat;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lamma/core/profile.dart';
import 'package:lamma/core/sfx.dart';
import 'package:lamma/games/registry.dart';
import 'package:lamma/ui/home.dart';
import 'package:lamma/ui/setup.dart';
import 'package:lamma/ui/shop.dart';
import 'package:lamma/ui/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> loadFont(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) {
    l.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
  }
  await l.load();
}

final key = GlobalKey();
Widget app(Widget home) => RepaintBoundary(
      key: key,
      child: MaterialApp(
        theme: buildTheme(),
        debugShowCheckedModeBanner: false,
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar')],
        localizationsDelegates: const [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
        home: home,
      ),
    );

Future<void> shot(WidgetTester t, String name) async {
  final dir = Platform.environment['SHOT_DIR'];
  if (dir == null) return;
  // الصور (الأيقونات المولّدة) تحتاج وقت حقيقي حتى تنفك
  await t.runAsync(() => Future.delayed(const Duration(milliseconds: 400)));
  await t.pump();
  await t.runAsync(() async {
    final b = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final img = await b.toImage(pixelRatio: 1);
    File('$dir/$name.png').writeAsBytesSync((await img.toByteData(format: ImageByteFormat.png))!.buffer.asUint8List());
  });
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({'name': 'أحمد', 'avatar': '🐼'});
    Sfx.enabled = false;
    Sfx.testMute = true;
    await loadFont('Vazirmatn', ['assets/fonts/Vazirmatn-Regular.ttf', 'assets/fonts/Vazirmatn-Bold.ttf', 'assets/fonts/Vazirmatn-ExtraBold.ttf', 'assets/fonts/Vazirmatn-Black.ttf']);
    await loadFont('Lalezar', ['assets/fonts/Lalezar-Regular.ttf']);
    await Profile.I.load();
  });

  setUp(() {
    // حجم تلفون عادي
  });

  testWidgets('الرئيسية', (t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    HomeScreen.fakeWaiting = {'domino': 2, 'xo': 1};
    await t.pumpWidget(app(const HomeScreen()));
    for (var i = 0; i < 20; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    await shot(t, '00_home');
    await t.drag(find.byType(Scrollable).first, const Offset(0, -600));
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    await shot(t, '01_home_scrolled');
    // نافذة لعبة
    await t.drag(find.byType(Scrollable).first, const Offset(0, 600));
    await t.pump(const Duration(milliseconds: 500));
    final f = find.text(games.first.title);
    await t.tap(f.first, warnIfMissed: false);
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    await shot(t, '02_game_sheet');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('المتجر', (t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    Profile.I.coins = 140;
    Profile.I.owned.add('hockey:1');
    Profile.I.skin['hockey'] = 1;
    await t.pumpWidget(app(const ShopScreen()));
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    await shot(t, '03_shop');
    await t.pumpWidget(const SizedBox());
  });

  for (final g in games) {
    testWidgets('${g.id} إعداد ولعب', (t) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      if (g.play == null) return;
      // شكل من المتجر حتى نشوفه باللقطة
      Profile.I.owned.add('${g.id}:2');
      Profile.I.skin[g.id] = 2;
      await t.pumpWidget(app(SetupScreen(game: g)));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      await shot(t, '1_setup_${g.id}');
      final n = g.counts?.first ?? 2;
      await t.pumpWidget(app(g.play!(1, [false, for (var i = 1; i < n; i++) true])));
      for (var i = 0; i < 80; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      await shot(t, '2_play_${g.id}');
      // بأربعة (أنا وثلاث كمبيوترات) إذا اللعبة تسمح
      if (g.fits(4) && n != 4) {
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 1));
        await t.pumpWidget(app(g.play!(1, [false, true, true, true])));
        for (var i = 0; i < 80; i++) {
          await t.pump(const Duration(milliseconds: 100));
        }
        await shot(t, '3_play4_${g.id}');
      }
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
    });
  }
}
