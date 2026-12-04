// اختبار شاشات الأونلاين: flutter test tools/ui_online_test.dart
// غرفة محلية حقيقية (LanHost) + لاعبين وهميين يلعبون عشوائياً، وأنا (الواجهة) صاحب الغرفة.
// كل لعبة بأحجام شاشات مختلفة: أي خطأ أو عنصر طالع برا الشاشة = فشل.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'dart:ui' show ImageByteFormat;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lamma/core/profile.dart';
import 'package:lamma/core/sfx.dart';
import 'package:lamma/net/lan.dart';
import 'package:lamma/net/room.dart';
import 'package:lamma/ui/online.dart';
import 'package:lamma/ui/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

const sizes = {
  'تلفون صغير': Size(320, 568),
  'تلفون': Size(390, 844),
  'كمبيوتر': Size(1366, 768),
};

/// (اللعبة، عدد اللاعبين، الوضع الثاني)
const cases = [
  ('whois', 3, false),
  ('whois', 8, true),
  ('spy', 3, false),
  ('spy', 8, true),
  ('draw', 3, false),
  ('draw', 8, true),
  ('hazura', 4, false),
  ('hazura', 8, true),
  ('muhaibes', 4, false),
  ('muhaibes', 8, false),
  ('domino', 2, false),
  ('domino', 4, true),
  // ويا كمبيوترات بالغرفة (id-bot: أنا وحدي والباقي كمبيوتر يلعبه صاحب الغرفة)
  ('domino-bot', 2, false),
  ('domino-bot', 4, true),
  ('pigeon', 2, false),
  ('pigeon', 4, true),
  ('hockey', 2, false),
  ('ship', 2, false),
  ('ship', 4, true),
  ('ship-bot', 3, false),
  ('math', 2, false),
  ('math', 8, true),
  ('memory', 2, false),
  ('memory', 4, true),
  ('memory-bot', 3, false),
  ('soccer', 2, false),
  ('soccer', 4, true),
  ('soccer-bot', 4, false),
  ('quiz', 4, false),
  ('reaction', 3, false),
  ('tug', 2, false),
  ('xo', 2, false),
  ('connect4', 2, false),
  // بطولة العائلة: 4 بالدور (إكس أو وأربعة بالصف)، والباقي يتفرجون
  ('family', 4, false),
  ('family', 5, false),
];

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
  Map<String, dynamic>? room, state;
  int seat = -1;

  Future<void> connect(int port, String code) async {
    ws = await WebSocket.connect('ws://127.0.0.1:$port/ws/$code');
    ws.listen((d) {
      final m = jsonDecode(d as String) as Map<String, dynamic>;
      if (m['t'] == 'room') room = m;
      if (m['t'] == 'state') state = m['s'] as Map<String, dynamic>;
      if (m['t'] == 'you') seat = m['seat'] as int;
    }, onError: (_) {});
    send({'t': 'join', 'name': name, 'token': '$name-tok', 'avatar': '🐱'});
  }

  void send(Map<String, dynamic> m) {
    try {
      ws.add(jsonEncode(m));
    } catch (_) {}
  }

  int get me => room == null ? -1 : (room!['seats'] as List).indexOf(seat);

  /// حركة عشوائية (مثل اللاعب الحقيقي)
  void play(String id, math.Random r) {
    final s = state;
    final p = me;
    if (s == null || p < 0) return;
    final n = s['players'] as int;
    Map<String, dynamic> d;
    switch (id) {
      case 'xo':
        d = {'m': 'put', 'i': r.nextInt(9)};
      case 'connect4':
        d = {'m': 'drop', 'c': r.nextInt(7)};
      case 'tug':
      case 'reaction':
        d = {'m': 'tap'};
      case 'soccer':
      case 'hockey':
        d = {'m': 'pad', 'x': r.nextDouble(), 'y': r.nextDouble()};
      case 'pigeon':
        d = {'m': 'shot', 'dx': r.nextDouble() * 2 - 1, 'dy': r.nextDouble() * 2 - 1, 'pw': r.nextDouble()};
      case 'quiz':
        d = {'m': 'ans', 'a': r.nextInt(4)};
      case 'muhaibes':
        d = {'a': ['hide', 'aim', 'open', 'bat', 'shake'][r.nextInt(5)], 'f': r.nextInt(n * 2)};
      case 'domino':
        final hand = (s['hands'] as List)[p] as List;
        d = hand.isEmpty || r.nextInt(4) == 0 ? {'a': 'draw'} : {'a': 'play', 't': hand[r.nextInt(hand.length)], 's': r.nextBool() ? 'l' : 'r'};
      case 'ship':
        d = {'a': ['steer', 'row', 'row', 'fix', 'warn'][r.nextInt(5)], 'd': r.nextInt(3) - 1, 'i': 0};
      case 'math':
        d = {'m': 'ans', 'a': r.nextInt(4)};
      case 'memory':
        d = {'a': 'flip', 'i': r.nextInt(64)};
      case 'draw':
        final k = r.nextInt(5);
        d = k == 0
            ? {'a': 'pick', 'i': r.nextInt(3)}
            : k == 1
                ? {'a': 'guess', 't': 'شمس'}
                : k == 2
                    ? {'a': 'more', 'p': [for (var i = 0; i < 8; i++) r.nextInt(1000)]}
                    : {'a': 'pen', 's': [r.nextInt(7), r.nextInt(3), for (var i = 0; i < 12; i++) r.nextInt(1000)]};
      case 'hazura':
        d = {'a': ['go', 'ok', 'ok', 'skip', 'foul'][r.nextInt(5)], 'w': ((s['deck'] as List)[s['di'] as int] as int)};
      case 'whois':
        d = {'a': 'vote', 't': r.nextInt(n)};
      case 'spy':
        d = {'a': ['ask', 'call', 'vote', 'guess'][r.nextInt(4)], 't': r.nextInt(n)};
      default:
        return;
    }
    send({'t': 'in', 'd': d});
  }
}

Future<void> real(WidgetTester t, int ms) => t.runAsync(() => Future.delayed(Duration(milliseconds: ms)));

/// لقطة للمراجعة: SHOT_DIR=/مسار flutter test tools/ui_online_test.dart (بس حجم «تلفون»)
Future<void> shot(WidgetTester t, GlobalKey key, String name) async {
  final dir = Platform.environment['SHOT_DIR'];
  if (dir == null || !name.endsWith('_تلفون')) return;
  await t.runAsync(() async {
    final b = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final img = await b.toImage(pixelRatio: 1);
    File('$dir/$name.png').writeAsBytesSync((await img.toByteData(format: ImageByteFormat.png))!.buffer.asUint8List());
  });
}

void main() {
  setUpAll(() async {
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({'name': 'أنا', 'avatar': '🐼'});
    Sfx.enabled = false;
    Sfx.testMute = true; // حتى لو اللمسات العشوائية شغّلت زر الصوت
    await loadFont('Vazirmatn', ['assets/fonts/Vazirmatn-Regular.ttf', 'assets/fonts/Vazirmatn-Bold.ttf', 'assets/fonts/Vazirmatn-ExtraBold.ttf', 'assets/fonts/Vazirmatn-Black.ttf']);
    await loadFont('Lalezar', ['assets/fonts/Lalezar-Regular.ttf']);
    await Profile.I.load();
  });

  for (final e in sizes.entries) {
    for (final (id, n, crazy) in cases) {
      testWidgets('$id $n لاعبين${crazy ? ' (الوضع الثاني)' : ''} - ${e.key}', (t) async {
        // flutter test يمنع الشبكة افتراضياً؛ هنا نحتاج اتصال حقيقي بالغرفة المحلية
        HttpOverrides.global = null;
        t.view.physicalSize = e.value;
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        final r = math.Random(n * 13 + id.length);
        final withBots = id.endsWith('-bot');
        final family = id == 'family';
        final gid = family ? 'xo' : (withBots ? id.substring(0, id.length - 4) : id);

        final host = (await t.runAsync(LanHost.start))!;
        // الاتصال لازم ينبني بالوقت الحقيقي (مو الوقت الوهمي مال الاختبار)
        final room = (await t.runAsync(() async => RoomConn.join(host.code, Profile.I.name, server: host.selfServer)))!;
        final shotKey = GlobalKey();
        await t.pumpWidget(RepaintBoundary(key: shotKey, child: MaterialApp(
          theme: buildTheme(),
          locale: const Locale('ar'),
          supportedLocales: const [Locale('ar')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: LobbyScreen(room: room, lanHost: host),
        )));
        await real(t, 300);
        await t.pump(const Duration(milliseconds: 300));

        final bots = [for (var i = 0; i < (withBots ? 0 : n - 1); i++) Bot('لاعب${i + 1}')];
        await t.runAsync(() async {
          for (final b in bots) {
            await b.connect(host.port, host.code);
            await Future.delayed(const Duration(milliseconds: 60));
          }
        });
        await real(t, 300);
        await t.pump(const Duration(milliseconds: 500));
        room.setGame(gid, crazy, level: crazy ? 2 : 0);
        await real(t, 150);
        if (withBots) {
          for (var i = 0; i < n - 1; i++) {
            room.addBot();
            await real(t, 60);
          }
          await t.pump(const Duration(milliseconds: 300));
        }
        expect(room.players.length, n, reason: 'كل اللاعبين دخلوا الغرفة');
        await shot(t, shotKey, '${id}_lobby_${e.key}');
        if (family) {
          room.startTour(['xo', 'connect4'], family: true);
        } else {
          room.start();
        }
        await real(t, 300);
        await t.pump(const Duration(seconds: 1));

        // نلعب: الوهميين يتحركون، وأنا ألمس الشاشة عشوائياً
        for (var step = 0; step < 220; step++) {
          for (final b in bots) {
            if (r.nextInt(3) == 0) b.play((b.room?['game'] as String?) ?? gid, r);
          }
          if (r.nextInt(2) == 0) {
            final at = Offset(r.nextDouble() * e.value.width, r.nextDouble() * e.value.height);
            if (r.nextInt(3) == 0) {
              final g = await t.startGesture(at);
              await t.pump(const Duration(milliseconds: 30));
              await g.moveBy(Offset((r.nextDouble() - 0.5) * 120, r.nextDouble() * 150));
              await t.pump(const Duration(milliseconds: 30));
              await g.up();
            } else {
              await t.tapAt(at);
            }
          }
          await real(t, 40);
          await t.pump(const Duration(milliseconds: 150));
          if (step == 40) await shot(t, shotKey, '${id}_${e.key}');
          if (step == 200) await shot(t, shotKey, '${id}_late_${e.key}');
          if (family && step % 30 == 29) {
            // البطولة تمشي: أي واحد يضغط «التالي» بعد النتيجة
            for (final b in bots) {
              b.send({'t': 'again'});
            }
            if (step == 89) await shot(t, shotKey, '${id}${n}_mid_${e.key}');
          }
        }

        for (final b in bots) {
          await t.runAsync(() async => b.ws.close());
        }
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 1));
        await real(t, 400);
        await t.runAsync(host.stop);
      });
    }
  }
}
