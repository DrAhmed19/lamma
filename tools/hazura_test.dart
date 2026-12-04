// اختبار قواعد «حزورة الكلمة»: dart run tools/hazura_test.dart
import 'dart:convert';
import 'dart:io';

import '../lib/logic/hazura_bank.dart';
import '../lib/logic/hazura_logic.dart';
import '../lib/logic/models.dart';

var _bad = 0;
void check(bool ok, String what) {
  if (!ok) _bad++;
  print('${ok ? 'ok  ' : 'FAIL'} $what');
}

void run(HazuraModel m, double secs) {
  for (var i = 0; i < secs * 4; i++) {
    m.advance(0.25);
  }
}

void main() {
  check(hazuraBank.length >= 150, 'بنك الكلمات ${hazuraBank.length} (150 على الأقل)');
  final words = {for (final w in hazuraBank) w.$2};
  check(words.length == hazuraBank.length, 'ماكو كلمة مكررة');
  check(hazuraBank.every((w) => w.$3.length == 3 && w.$1 >= 0 && w.$1 < hazuraCats.length), 'كل كلمة بيها 3 ممنوعة وصنف');

  final m = createModel('hazura', players: 4, crazy: false, seed: 3, level: 1) as HazuraModel;
  check(m.phase == 'count', 'تبدي بالعد');
  run(m, 3);
  check(m.phase == 'ready' && m.describer >= 0 && HazuraModel.teamOf(m.describer) == m.team, 'الواصف من الفريق اللي دوره');
  final d = m.describer, mate = (d + 2) % 4, rival = (d + 1) % 4;
  // السر
  final vMate = m.viewFor(mate), vRival = m.viewFor(rival), vMe = m.viewFor(d);
  final di = m.di;
  check((vMate['deck'] as List)[di] == -1, 'فريق الواصف ما يشوف الكلمة');
  check((vRival['deck'] as List)[di] == m.word && (vMe['deck'] as List)[di] == m.word, 'الواصف والفريق الثاني يشوفون الكلمة');
  check((vMe['deck'] as List).where((x) => x != -1).length == 1, 'الكلمات الجاية مخفية');
  final back = HazuraModel.restore(jsonDecode(jsonEncode(vMate)) as Map<String, dynamic>);
  check(back.word == -1 && back.phase == 'ready', 'الاستعادة من نسخة مخفية تشتغل');

  m.input(mate, {'a': 'go'});
  check(m.phase == 'ready', 'بس الواصف يبدي');
  m.input(d, {'a': 'go'});
  check(m.phase == 'play', 'الواصف بدأ');
  final team = m.team;
  m.input(d, {'a': 'ok'});
  m.input(d, {'a': 'ok'});
  check(m.teamScore[team] == 2, 'صح = نقطة');
  m.input(mate, {'a': 'ok'});
  check(m.teamScore[team] == 2, 'زميله ما يگدر يضغط صح');
  m.input(d, {'a': 'skip'});
  check(m.teamScore[team] == 2 && m.log.length == 6, 'التخطي بدون نقاط');
  m.input(mate, {'a': 'foul'});
  check(m.log.length == 6, 'فريق الواصف ما يسوي مخالفة');
  m.input(rival, {'a': 'foul', 'w': m.word});
  check(m.log.length == 8 && m.log.last == -1 && m.teamScore[team] == 2, 'المخالفة تلغي الكلمة (المتوسط بدون خصم)');
  m.input(rival, {'a': 'foul', 'w': 999999});
  check(m.log.length == 8, 'مخالفة على كلمة قديمة ما تنحسب');
  run(m, 61);
  check(m.phase == 'sum', 'الوقت خلص: ملخص');
  run(m, 7);
  check(m.phase == 'ready' && m.team != team, 'الدور للفريق الثاني');

  // السهل: ماكو مخالفة. الصعب: المخالفة تنقص والتخطي محدود
  final e = createModel('hazura', players: 4, crazy: false, seed: 5, level: 0) as HazuraModel;
  run(e, 3);
  e.input(e.describer, {'a': 'go'});
  e.input((e.describer + 1) % 4, {'a': 'foul'});
  check(e.log.isEmpty && e.turnTime == 90, 'السهل: بدون مخالفة و90 ثانية');
  final h = createModel('hazura', players: 4, crazy: false, seed: 5, level: 2) as HazuraModel;
  run(h, 3);
  final hd = h.describer;
  h.input(hd, {'a': 'go'});
  h.input(hd, {'a': 'ok'});
  h.input((hd + 1) % 4, {'a': 'foul'});
  check(h.teamScore[h.team] == 0, 'الصعب: المخالفة تنقص نقطة');
  for (var i = 0; i < 5; i++) {
    h.input(hd, {'a': 'skip'});
  }
  check(h.skips == 3, 'الصعب: 3 تخطيات بس');

  // لعبة كاملة: كل لاعب يوصف مرة على الأقل
  for (final n in [4, 5, 8]) {
    final g = createModel('hazura', players: n, crazy: false, seed: n, level: 1) as HazuraModel;
    final who = <int>{};
    var guard = 0;
    while (!g.over && guard++ < 20000) {
      if (g.phase == 'ready') {
        who.add(g.describer);
        g.input(g.describer, {'a': 'go'});
      }
      if (g.phase == 'play' && guard % 9 == 0) g.input(g.describer, {'a': 'ok'});
      g.advance(0.25);
    }
    check(g.over && who.length == n, '$n لاعبين: اللعبة تخلص والكل وصف (${who.length})');
  }

  // طلوع: فريق فرغ = الثاني يفوز
  final f = createModel('hazura', players: 4, crazy: false, seed: 9, level: 1) as HazuraModel;
  run(f, 3);
  f.forfeit(0);
  f.forfeit(2);
  check(f.over && f.winTeam == 1, 'فريق كامل طلع: الثاني يفوز');

  print(_bad == 0 ? 'كلشي تمام' : 'فشل $_bad');
  exit(_bad == 0 ? 0 : 1);
}
