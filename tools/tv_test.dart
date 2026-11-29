// اختبار وضع التلفزيون: flutter test tools/tv_test.dart
// غرفة محلية حقيقية + لاعبين وهميين، والواجهة «شاشة عرض» (بدون مقعد).
// الشاشة تعرض الرمز واللاعبين، وبعدين اللعبة نفسها كمتفرج. أي خطأ أو عنصر طالع برا = فشل.
import 'dart:convert';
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
import 'package:lamma/net/lan.dart';
import 'package:lamma/net/room.dart';
import 'package:lamma/ui/theme.dart';
import 'package:lamma/ui/tv.dart';
import 'package:shared_preferences/shared_preferences.dart';

const sizes = {
  'تلفزيون': Size(1920, 1080),
  'لابتوب': Size(1366, 768),
  'تلفون': Size(390, 844),
};

const games = ['whois', 'spy', 'muhaibes', 'quiz'];

Future<void> loadFont(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) {
    l.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
  }
  await l.load();
}

class Bot {
  Bot(this.name);
  final String name;
  late WebSocket ws;
  Map<String, dynamic>? room;
  int seat = -1;

  Future<void> connect(int port, String code, {bool tv = false}) async {
    ws = await WebSocket.connect('ws://127.0.0.1:$port/ws/$code');
    ws.listen((d) {
      final m = jsonDecode(d as String) as Map<String, dynamic>;
      if (m['t'] == 'room') room = m;
      if (m['t'] == 'you') seat = m['seat'] as int;
    }, onError: (_) {});
    send(tv ? {'t': 'join', 'tv': true} : {'t': 'join', 'name': name, 'token': '$name-tok', 'avatar': '🐱'});
  }

  void send(Map<String, dynamic> m) {
    try {
      ws.add(jsonEncode(m));
    } catch (_) {}
  }
}

/// لقطة للمراجعة: SHOT_DIR=/مسار flutter test tools/tv_test.dart
Future<void> shot(WidgetTester t, GlobalKey key, String name) async {
  final dir = Platform.environment['SHOT_DIR'];
  if (dir == null) return;
  await t.runAsync(() async {
    final b = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final img = await b.toImage(pixelRatio: name.startsWith('pad_') ? 1 : 0.5);
    File('$dir/$name.png').writeAsBytesSync((await img.toByteData(format: ImageByteFormat.png))!.buffer.asUint8List());
  });
}

Future<void> real(WidgetTester t, int ms) => t.runAsync(() => Future.delayed(Duration(milliseconds: ms)));

void main() {
  setUpAll(() async {
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({'name': 'أنا', 'avatar': '🐼'});
    Sfx.enabled = false;
    Sfx.testMute = true;
    await loadFont('Vazirmatn', ['assets/fonts/Vazirmatn-Regular.ttf', 'assets/fonts/Vazirmatn-Bold.ttf', 'assets/fonts/Vazirmatn-ExtraBold.ttf', 'assets/fonts/Vazirmatn-Black.ttf']);
    await loadFont('Lalezar', ['assets/fonts/Lalezar-Regular.ttf']);
    await Profile.I.load();
  });

  for (final e in sizes.entries) {
    for (final id in games) {
      testWidgets('$id على الشاشة - ${e.key}', (t) async {
        HttpOverrides.global = null;
        t.view.physicalSize = e.value;
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);

        final host = (await t.runAsync(LanHost.start))!;
        final n = id == 'muhaibes' ? 4 : 3;
        final bots = [for (var i = 0; i < n; i++) Bot('لاعب${i + 1}')];
        await t.runAsync(() async {
          for (final b in bots) {
            await b.connect(host.port, host.code);
            await Future.delayed(const Duration(milliseconds: 60));
          }
        });
        await real(t, 200);
        final tv = (await t.runAsync(() async => RoomConn.join(host.code, 'شاشة', server: host.selfServer, tv: true)))!;
        final key = GlobalKey();
        await t.pumpWidget(RepaintBoundary(key: key, child: MaterialApp(
          theme: buildTheme(),
          locale: const Locale('ar'),
          supportedLocales: const [Locale('ar')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: TvScreen(room: tv),
        )));
        await real(t, 300);
        await t.pump(const Duration(milliseconds: 500));

        // قبل اللعب: الرمز والـQR واللاعبين، والشاشة مو لاعب
        expect(tv.mySeat, -1, reason: 'الشاشة بدون مقعد');
        expect(tv.players.length, n, reason: 'اللاعبين بس، بدون الشاشة');
        expect(find.text(host.code), findsOneWidget, reason: 'الرمز ظاهر');
        await shot(t, key, 'tv_lobby_${id}_${e.key}');

        // صاحب الغرفة (أول لاعب) يختار اللعبة ويبدي
        bots.first.send({'t': 'cfg', 'game': id, 'crazy': false});
        await real(t, 150);
        bots.first.send({'t': 'start'});
        await real(t, 400);
        // وقت حقيقي كافي حتى يخلص العد التنازلي ويطلع أول سؤال/جولة
        for (var i = 0; i < 40; i++) {
          await real(t, 120);
          await t.pump(const Duration(milliseconds: 150));
        }
        await shot(t, key, 'tv_game_${id}_${e.key}');
        expect(tv.started, isTrue, reason: 'المباراة بدأت');
        expect(tv.state, isNotNull, reason: 'الشاشة وصلتها حالة اللعبة');
        expect(find.text(host.code), findsNothing, reason: 'اللعبة صارت معروضة بدل شاشة الانتظار');

        // صاحب الغرفة يرجّع الكل: الشاشة ترجع تعرض الرمز
        bots.first.send({'t': 'lobby'});
        await real(t, 300);
        await t.pump(const Duration(milliseconds: 500));
        expect(find.text(host.code), findsOneWidget, reason: 'رجعت لشاشة الانتظار');

        for (final b in bots) {
          await t.runAsync(() async => b.ws.close());
        }
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 1));
        await real(t, 300);
        await t.runAsync(host.stop);
      });
    }
  }

  // التلفون «ذراع»: أنا لاعب وأكو شاشة متصلة → السؤال ما يطلع عندي، بس الأزرار
  for (final e in {'تلفون صغير': const Size(320, 568), 'تلفون': const Size(390, 844)}.entries) {
    for (final (id, question) in [('quiz', 'ما عاصمة العراق؟'), ('whois', null)]) {
      testWidgets('$id: التلفون ذراع ويا شاشة - ${e.key}', (t) async {
        HttpOverrides.global = null;
        t.view.physicalSize = e.value;
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        final host = (await t.runAsync(LanHost.start))!;
        final bots = [Bot('لاعب1'), Bot('لاعب2')];
        final screen = Bot('شاشة');
        await t.runAsync(() async {
          for (final b in bots) {
            await b.connect(host.port, host.code);
            await Future.delayed(const Duration(milliseconds: 60));
          }
        });
        final me = (await t.runAsync(() async => RoomConn.join(host.code, Profile.I.name, server: host.selfServer)))!;
        await real(t, 200);
        await t.runAsync(() => screen.connect(host.port, host.code, tv: true));
        await real(t, 300);
        expect(me.tvs, 1, reason: 'التلفون يعرف إن أكو شاشة');
        bots.first.send({'t': 'cfg', 'game': id, 'crazy': false});
        await real(t, 150);
        bots.first.send({'t': 'start'});
        await real(t, 400);
        expect(me.controller, isTrue, reason: 'تلفوني صار ذراع');
        final key = GlobalKey();
        await t.pumpWidget(RepaintBoundary(key: key, child: MaterialApp(
          theme: buildTheme(),
          locale: const Locale('ar'),
          supportedLocales: const [Locale('ar')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: gameById(id)!.online!(me),
        )));
        for (var i = 0; i < 40; i++) {
          await real(t, 120);
          await t.pump(const Duration(milliseconds: 150));
        }
        await shot(t, key, 'pad_${id}_${e.key}');
        expect(find.textContaining('السؤال على الشاشة الكبيرة'), findsOneWidget, reason: 'السؤال على الشاشة مو بالتلفون');
        if (question != null) expect(find.text(question), findsNothing, reason: 'نص السؤال ما يطلع بالتلفون');
        for (final b in [...bots, screen]) {
          await t.runAsync(() async => b.ws.close());
        }
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 1));
        await t.runAsync(() async => me.leave());
        await real(t, 300);
        await t.runAsync(host.stop);
      });
    }
  }
}
