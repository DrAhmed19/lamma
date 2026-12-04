// اختبار قواعد «سفينة الكنز» والكمبيوتر: dart run tools/ship_test.dart
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import '../lib/logic/models.dart';
import '../lib/logic/ship_logic.dart';

var _bad = 0;
void check(bool ok, String what) {
  if (!ok) _bad++;
  print('${ok ? 'ok  ' : 'FAIL'} $what');
}

void main() {
  for (final n in [2, 3, 4]) {
    final m = createModel('ship', players: n, crazy: false, seed: 1, level: 1) as ShipModel;
    final all = {for (final r in m.roles) ...r};
    check(all.length == 4, '$n لاعبين: كل الأدوار موزعة ${m.roles}');
  }
  final m = createModel('ship', players: 2, crazy: false, seed: 2, level: 1) as ShipModel;
  for (var i = 0; i < 100; i++) {
    m.advance(1 / 15);
  }
  check(m.phase == 'sail', 'تبدي الرحلة');
  m.input(1, {'a': 'steer', 'd': 1});
  check(m.steer == 0, 'بس صاحب الدفة يوجّه');
  m.input(0, {'a': 'steer', 'd': 1});
  check(m.steer == 1, 'الدفة توجّه');
  final sp = m.speed;
  m.input(1, {'a': 'row'});
  check(m.speed > sp, 'المجاديف تسرّع');
  // الضباب
  final v1 = m.viewFor(1), v0 = m.viewFor(0);
  final far1 = [for (var i = 1; i < (v1['rocks'] as List).length; i += 3) (v1['rocks'] as List)[i]].where((y) => (y as num) < 9999).length;
  final far0 = [for (var i = 1; i < (v0['rocks'] as List).length; i += 3) (v0['rocks'] as List)[i]].where((y) => (y as num) < 9999).length;
  check(far0 > far1, 'المراقب يشوف صخور أكثر ($far0 > $far1)');
  final back = ShipModel.restore(jsonDecode(jsonEncode(v1)) as Map<String, dynamic>);
  check(back.phase == 'sail', 'الاستعادة من النسخة المخفية');
  // صدمة وإصلاح
  m.holes.add(0);
  m.input(0, {'a': 'fix', 'i': 0});
  check(m.holes.first == 0, 'بس اللي عنده الإصلاح يسد');
  for (var k = 0; k < 3; k++) {
    m.input(1, {'a': 'fix', 'i': 0});
  }
  check(m.holes.isEmpty, '3 ضغطات تسد الثقب');

  // بدون أحد يسوي شي: لازم تغرق أو تخلص
  final idle = createModel('ship', players: 2, crazy: false, seed: 3, level: 2) as ShipModel;
  for (var i = 0; i < 15 * 600 && !idle.over; i++) {
    idle.advance(1 / 15);
  }
  check(idle.over, 'بدون لعب تنتهي (${idle.phase}, مراحل ${idle.done})');

  // طاقم كمبيوتر: السهل لازم يوصل غالباً، والصعب أصعب
  for (final lv in [0, 1, 2]) {
    var wins = 0, stars = 0;
    for (var g = 0; g < 6; g++) {
      final s = createModel('ship', players: 2, crazy: false, seed: g, level: lv) as ShipModel;
      final r = math.Random(g);
      var guard = 0;
      while (!s.over && guard++ < 15 * 900) {
        s.advance(1 / 15);
        for (var p = 0; p < 2; p++) {
          final mv = botMove(s, p, 2, r);
          if (mv != null) s.input(p, mv);
        }
      }
      if (s.success) wins++;
      stars += s.stars;
    }
    print('     المستوى $lv: طاقم الكمبيوتر وصل $wins/6، نجوم $stars');
    check(lv > 0 || wins >= 4, 'المستوى $lv قابل للفوز');
  }
  print(_bad == 0 ? 'كلشي تمام' : 'فشل $_bad');
  exit(_bad == 0 ? 0 : 1);
}
