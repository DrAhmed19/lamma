// اختبار قواعد «ذاكرة الصور» والكمبيوتر: dart run tools/memory_test.dart
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import '../lib/logic/memory_logic.dart';
import '../lib/logic/models.dart';

var _bad = 0;
void check(bool ok, String what) {
  if (!ok) _bad++;
  print('${ok ? 'ok  ' : 'FAIL'} $what');
}

void main() {
  for (var lv = 0; lv < 3; lv++) {
    final m = createModel('memory', players: 2, crazy: false, seed: 3, level: lv) as MemoryModel;
    check(m.cards.length == [16, 36, 64][lv], 'المستوى $lv: ${m.cards.length} كارت');
    final counts = <int, int>{};
    for (final c in m.cards) {
      counts[c] = (counts[c] ?? 0) + 1;
    }
    check(counts.values.every((v) => v == 2), 'كل صورة مرتين');
  }
  final m = createModel('memory', players: 2, crazy: false, seed: 5, level: 0) as MemoryModel;
  final a = 0, b = m.cards.indexOf(m.cards[0], 1);
  final other = m.cards.indexWhere((c) => c != m.cards[0]);
  m.input(1, {'a': 'flip', 'i': a});
  check(m.open.isEmpty, 'مو دوره ما يقلب');
  m.input(0, {'a': 'flip', 'i': a});
  final v = m.viewFor(1);
  check((v['cards'] as List)[a] == m.cards[a] && (v['cards'] as List).where((c) => c != -1).length == 1, 'بس المكشوف يبين بالحالة');
  final back = MemoryModel.restore(jsonDecode(jsonEncode(v)) as Map<String, dynamic>);
  check(back.open.length == 1, 'الاستعادة من النسخة المخفية');
  m.input(0, {'a': 'flip', 'i': a});
  check(m.open.length == 1, 'نفس الكارت مرتين ما يصير');
  m.input(0, {'a': 'flip', 'i': b});
  check(m.score[0] == 1 && m.turn == 0 && m.found[a] == 0, 'زوج: نقطة ويلعب مرة ثانية');
  m.input(0, {'a': 'flip', 'i': other});
  final notMate = m.cards.indexWhere((c) => c != m.cards[other] && m.found[m.cards.indexOf(c)] < 0);
  m.input(0, {'a': 'flip', 'i': notMate});
  check(m.phase == 'peek', 'غلط: تبقى مكشوفة لحظة');
  for (var i = 0; i < 8; i++) {
    m.advance(0.25);
  }
  check(m.phase == 'play' && m.turn == 1 && m.open.isEmpty, 'تنقلب والدور للثاني');
  for (var i = 0; i < 4 * 21; i++) {
    m.advance(0.25);
  }
  check(m.turn == 0 || m.score[1] > 0, 'نام على دوره: يتقلب عنه');

  // الكمبيوتر: الصعب يغلب السهل، والكل يخلص
  for (final lv in [0, 1, 2]) {
    var wins = 0, draws = 0;
    for (var g = 0; g < 20; g++) {
      final mm = createModel('memory', players: 2, crazy: false, seed: g, level: lv) as MemoryModel;
      final r = math.Random(g);
      var guard = 0;
      while (!mm.over && guard++ < 20000) {
        final p = mm.turn;
        final mv = botMove(mm, p, p == 0 ? 2 : 0, r);
        if (mv != null) mm.input(p, mv);
        mm.advance(0.25);
      }
      if (!mm.over) {
        check(false, 'المستوى $lv لعبة $g ما خلصت');
        break;
      }
      if (mm.winner == 0) wins++;
      if (mm.winner == -1) draws++;
    }
    check(wins >= 12, 'المستوى $lv: الكمبيوتر الصعب غلب السهل $wins/20 (تعادل $draws)');
  }
  print(_bad == 0 ? 'كلشي تمام' : 'فشل $_bad');
  exit(_bad == 0 ? 0 : 1);
}
