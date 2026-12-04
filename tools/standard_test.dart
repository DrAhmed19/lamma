// معيار لمّة: flutter test tools/standard_test.dart
// كل لعبة (الموجودة والجاية) لازم تكون كاملة بنفس الأساس، بدون ما صاحب المشروع يطلب كل شي مرة مرة.
// إذا أضفت لعبة وهذا الاختبار فشل: كمّل الناقص، لا تعدّل الاختبار (إلا الاستثناءات المكتوبة بسببها).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lamma/core/draw.dart';
import 'package:lamma/games/registry.dart';
import 'package:lamma/logic/models.dart';
import 'package:lamma/net/lan_room.dart';

/// ألعاب بدون كمبيوتر (مكتوب السبب). أي لعبة ثانية لازم بيها كمبيوتر.
const noBots = {
  'whois': 'تصويت على بعض بالصوت والضحك: كمبيوتر ما يعرف «منو ينام أكثر»',
  'spy': 'أسئلة وأجوبة بالصوت بين الجالسين',
  'hazura': 'الوصف والتخمين بالصوت بين الجالسين',
  'draw': 'رسم بإيد إنسان وتخمين لرسومات الناس',
};

/// ألعاب ما تنلعب على جهاز واحد (مكتوب السبب). الباقي لازم يمر بشاشة الإعداد الوحدة.
const notLocal = {
  'muhaibes': 'المحبس سري بين فريقين، فكل واحد لازم بتلفونه',
  'whois': 'التصويت سري، فكل واحد بتلفونه',
  'spy': 'المكان سري عن الجاسوس، فكل واحد بتلفونه',
  'hazura': 'الكلمة سرية عن فريق الواصف، فكل واحد بتلفونه',
  'draw': 'الكلمة سرية عن اللي يحزرون، والكل يكتب حزرته بتلفونه',
  'ship': 'كل واحد إله دور، والمراقب وحده يشوف ورا الضباب، فكل واحد بتلفونه',
};

void main() {
  final server = File('server/src/index.js').readAsStringSync();
  final lan = File('lib/net/lan_room.dart').readAsStringSync();

  test('الأرقام مو مكررة', () {
    expect(games.map((g) => g.id).toSet().length, games.length);
  });

  for (final g in games) {
    group(g.title, () {
      test('ثلاث مستويات بشرح لكل واحد', () {
        expect(g.levels, isNotNull, reason: 'كل لعبة بيها سهل/متوسط/صعب');
        expect(g.levels!.length, 3);
        for (final l in g.levels!) {
          expect(l.trim().length, greaterThan(10), reason: 'شرح المستوى واضح');
        }
        expect(levelGames, contains(g.id), reason: 'الغرفة تعرض المستويات (models.dart levelGames)');
      });

      test('شرح وعنوان', () {
        expect(g.title.trim(), isNotEmpty);
        expect(g.tagline.trim(), isNotEmpty);
        expect(g.howTo.trim().length, greaterThan(40), reason: '«كيف تلعب؟» واضح');
      });

      test('أونلاين (مع أصدقائي) بالسيرفر والغرفة المحلية', () {
        expect(g.online, isNotNull);
        expect(RegExp('\\b${g.id}: \\d').hasMatch(server.substring(server.indexOf('const GAME_MAX'))), isTrue, reason: 'GAME_MAX بالسيرفر');
        expect(lan.contains("'${g.id}': "), isTrue, reason: 'gameMax بـ lan_room');
        expect(gameFits(g.id, g.allowedCounts.first), isTrue);
      });

      test('على هذا الجهاز من شاشة الإعداد الوحدة', () {
        if (notLocal.containsKey(g.id)) {
          expect(g.local, isFalse);
          return;
        }
        expect(g.local, isTrue, reason: 'إذا ما تنلعب على جهاز واحد اكتب السبب بـ notLocal');
        expect(g.play, isNotNull, reason: 'GameInfo.play(level, bots)');
      });

      test('ضد الكمبيوتر بكل المستويات', () {
        if (noBots.containsKey(g.id)) return;
        expect(botGames, contains(g.id), reason: 'عقل كمبيوتر بـ botMove (models.dart) أو اكتب السبب بـ noBots');
      });

      test('قواعد اللعبة تشتغل بكل مستوى وعدد', () {
        for (final n in g.allowedCounts) {
          for (var lv = 0; lv < 3; lv++) {
            final m = createModel(g.id, players: n, crazy: false, seed: 7 + lv, level: lv);
            expect(m.players, n);
            expect(() => m.toJson(), returnsNormally);
          }
        }
      });

      test('الهوية: أيقونة مرسومة وعالم بلون اللعبة', () {
        expect(File('assets/games/${g.id}.webp').existsSync(), isTrue, reason: 'assets/games/${g.id}.webp (صورة مولّدة بنفس الأسلوب)');
        expect(kWorld[g.id], isNotNull, reason: 'لون عالم اللعبة بـ kWorld (core/draw.dart)');
        expect(g.colors.length, 2);
      });
    });
  }
}
