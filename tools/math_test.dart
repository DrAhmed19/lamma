// اختبار قواعد «سباق الحساب» والكمبيوتر: dart run tools/math_test.dart
import 'dart:io';
import 'dart:math' as math;

import '../lib/logic/math_logic.dart';
import '../lib/logic/models.dart';

var _bad = 0;
void check(bool ok, String what) {
  if (!ok) _bad++;
  print('${ok ? 'ok  ' : 'FAIL'} $what');
}

int _eval(String q) {
  // حاسبة بسيطة للتأكد من الجواب
  var s = q.replaceAll(' ', '');
  final paren = RegExp(r'\((\d+)([+\-])(\d+)\)');
  s = s.replaceAllMapped(paren, (mm) {
    final a = int.parse(mm[1]!), b = int.parse(mm[3]!);
    return '${mm[2] == '+' ? a + b : a - b}';
  });
  final m = RegExp(r'^(\d+)([+\-×÷])(\d+)$').firstMatch(s)!;
  final a = int.parse(m[1]!), b = int.parse(m[3]!);
  return switch (m[2]) { '+' => a + b, '-' => a - b, '×' => a * b, _ => a ~/ b };
}

void main() {
  for (var lv = 0; lv < 3; lv++) {
    final m = createModel('math', players: 2, crazy: false, seed: lv + 3, level: lv) as MathModel;
    for (var i = 0; i < 30; i++) {
      m.advance(0.1);
    }
    var ok = true;
    final seen = <String>{};
    for (var k = 0; k < 200; k++) {
      m.score[0] = k ~/ 20; // نجرب كل الصعوبات
      seen.add(m.q.replaceAll(RegExp(r'\d'), ''));
      final v = _eval(m.q);
      if (m.opts[m.correct] != v || m.opts.toSet().length != 4 || m.opts.any((o) => o < 0)) {
        ok = false;
        print('  bad: ${m.q} = $v, opts ${m.opts} c=${m.correct}');
        break;
      }
      m.input(0, {'m': 'ans', 'a': m.correct});
      if (m.over) break;
      for (var i = 0; i < 15; i++) {
        m.advance(0.1);
      }
    }
    check(ok, 'المستوى $lv: المسائل صحيحة والأجوبة مختلفة ($seen)');
  }
  final m = createModel('math', players: 2, crazy: false, seed: 9, level: 0) as MathModel;
  for (var i = 0; i < 30; i++) {
    m.advance(0.1);
  }
  m.input(1, {'m': 'ans', 'a': (m.correct + 1) % 4});
  check(m.isFrozen(1) && m.phase == 'ask', 'الغلط يجمّد');
  m.input(1, {'m': 'ans', 'a': m.correct});
  check(m.score[1] == 0, 'المتجمد ما يجاوب');
  m.input(0, {'m': 'ans', 'a': m.correct});
  check(m.score[0] == 1 && m.phase == 'reveal' && m.solver == 0, 'أول صح ياخذ النقطة');

  for (final lv in [0, 1, 2]) {
    var strong = 0;
    for (var g = 0; g < 10; g++) {
      final mm = createModel('math', players: 2, crazy: false, seed: g, level: lv) as MathModel;
      final r = math.Random(g);
      var guard = 0;
      while (!mm.over && guard++ < 50000) {
        mm.advance(0.1);
        for (var p = 0; p < 2; p++) {
          final mv = botMove(mm, p, p == 0 ? 2 : 0, r);
          if (mv != null) mm.input(p, mv);
        }
      }
      if (!mm.over) check(false, 'ما خلصت');
      if (mm.winner == 0) strong++;
    }
    check(strong >= 8, 'المستوى $lv: الكمبيوتر الصعب غلب السهل $strong/10');
  }
  print(_bad == 0 ? 'كلشي تمام' : 'فشل $_bad');
  exit(_bad == 0 ? 0 : 1);
}
