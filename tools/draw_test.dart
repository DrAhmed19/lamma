// اختبار قواعد «سباق الرسم»: dart run tools/draw_test.dart
import 'dart:convert';
import 'dart:io';

import '../lib/logic/draw_bank.dart';
import '../lib/logic/draw_logic.dart';
import '../lib/logic/models.dart';

var _bad = 0;
void check(bool ok, String what) {
  if (!ok) _bad++;
  print('${ok ? 'ok  ' : 'FAIL'} $what');
}

void run(DrawModel m, double secs) {
  for (var i = 0; i < secs * 4; i++) {
    m.advance(0.25);
  }
}

void main() {
  check(drawBank.length >= 150, 'بنك الكلمات ${drawBank.length}');
  check({for (final w in drawBank) w.$2}.length == drawBank.length, 'ماكو كلمة مكررة');
  for (var lv = 0; lv < 3; lv++) {
    final n = drawBank.where((w) => switch (lv) { 0 => w.$1 == 0, 1 => w.$1 <= 1, _ => w.$1 >= 1 }).length;
    check(n >= 40, 'المستوى $lv بيه $n كلمة');
  }
  check(DrawModel.norm('الشَّمس') == DrawModel.norm('شمس'), 'التشكيل و«ال» ما يأثرون');
  check(DrawModel.norm('قطه') == DrawModel.norm('قطة') && DrawModel.norm('إشارة مرور') == DrawModel.norm('اشاره  مرور'), 'ة/ه والهمزات والمسافات');

  final m = createModel('draw', players: 4, crazy: false, seed: 2, level: 1) as DrawModel;
  check(m.rounds == 8, '4 لاعبين: كل واحد يرسم مرتين');
  run(m, 3);
  check(m.phase == 'choose' && m.opts.length == 3, 'الرسام يختار من 3');
  final d = m.drawer, g1 = (d + 1) % 4, g2 = (d + 2) % 4, g3 = (d + 3) % 4;
  check((m.viewFor(g1)['opts'] as List).isEmpty, 'الخيارات للرسام بس');
  m.input(g1, {'a': 'pick', 'i': 0});
  check(m.phase == 'choose', 'غير الرسام ما يختار');
  m.input(d, {'a': 'pick', 'i': 1});
  check(m.phase == 'draw' && m.word == m.opts[1], 'اختار وبدأ يرسم');
  final v = m.viewFor(g1);
  check(v['w'] == -1 && (v['mask'] as String).contains('_'), 'الكلمة مخفية والشكل يوصل');
  check(m.viewFor(d)['w'] == m.word, 'الرسام يشوف الكلمة');
  final back = DrawModel.restore(jsonDecode(jsonEncode(v)) as Map<String, dynamic>);
  check(back.word == -1 && back.mask == v['mask'], 'الاستعادة من النسخة المخفية');

  m.input(d, {'a': 'pen', 's': [1, 1, 10, 10, 20, 20]});
  m.input(d, {'a': 'more', 'p': [30, 30, 40, 40]});
  m.input(g1, {'a': 'pen', 's': [1, 1, 50, 50, 60, 60]});
  check(m.strokes.length == 1 && m.strokes[0].length == 10, 'بس الرسام يرسم، والخط يكمل');
  m.input(d, {'a': 'undo'});
  check(m.strokes.isEmpty, 'تراجع');
  for (var i = 0; i < 100; i++) {
    m.input(d, {'a': 'pen', 's': [0, 0, for (var k = 0; k < 120; k++) k * 7 % 1000]});
  }
  check(m.points <= DrawModel.maxPoints, 'حد النقاط (${m.points})');

  final w = drawBank[m.word].$2;
  m.input(g1, {'a': 'guess', 't': 'غلط تماماً'});
  check(m.got[g1] == -1, 'الحزرة الغلط ما تنحسب');
  m.input(g1, {'a': 'guess', 't': ' ال$w '});
  check(m.got[g1] == 0 && m.score[g1] == 10 && m.score[d] == 2, 'أول واحد 10 والرسام 2');
  check(m.viewFor(g1)['w'] == m.word, 'اللي حزرها يشوفها');
  m.input(g2, {'a': 'guess', 't': w});
  check(m.score[g2] == 8, 'الثاني 8');
  m.input(g3, {'a': 'guess', 't': w});
  check(m.phase == 'reveal', 'الكل حزروا: كشف');
  run(m, 6);
  check(m.phase == 'choose' && m.drawer != d, 'الدور للرسام الجاي');

  // لعبة كاملة بدون أحد يسوي شي
  final f = createModel('draw', players: 5, crazy: false, seed: 4, level: 2) as DrawModel;
  run(f, 5 * (12 + 45 + 5) + 10);
  check(f.over, '5 لاعبين: تخلص وحدها (${f.phase})');

  final l = createModel('draw', players: 3, crazy: false, seed: 4, level: 0) as DrawModel;
  run(l, 3);
  l.input(l.drawer, {'a': 'pick', 'i': 0});
  check(!l.mask.startsWith('_'), 'السهل: أول حرف ظاهر');
  l.forfeit(l.drawer);
  check(l.phase == 'reveal', 'الرسام طلع: كشف');
  l.forfeit((l.order[l.oi] + 1) % 3);
  check(l.over, 'بقى لاعب واحد: النهاية');

  print(_bad == 0 ? 'كلشي تمام' : 'فشل $_bad');
  exit(_bad == 0 ? 0 : 1);
}
