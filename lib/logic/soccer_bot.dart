import 'dart:math' as math;

import 'soccer_logic.dart';

/// عقل الكمبيوتر بكرة القدم: يدز مكان لاعبه كل تكّة. المهاجم يروح ورا الكرة ويضربها صوب مرمى
/// الخصم، والمدافع (بالأربعة، الثاني بالفريق) يقف بين الكرة ومرماه. الضعيف أبطأ ويخطي أكثر.
class SoccerBot {
  static Map<String, dynamic>? move(SoccerModel m, int p, int level, math.Random r) {
    if (m.over || m.counting || m.out[p]) return null;
    final lv = level.clamp(0, 2);
    const h = SoccerModel.h;
    final t = SoccerModel.teamOf(p);
    final ownY = t == 0 ? h : 0.0, oppY = t == 0 ? 0.0 : h;
    final sgn = t == 0 ? 1.0 : -1.0;
    final bx = m.bx, by = m.by;
    final seed = (m.time * 2).floor() + p * 31;
    final noise = (((seed * 7919) % 1000) / 1000 - 0.5) * const [0.4, 0.24, 0.12][lv];
    final defender = m.players == 4 && p >= 2 && !m.out[p - 2];
    double tx, ty;
    if (defender && (by - h / 2) * sgn < 0.1) {
      // مدافع والكرة بعيدة: بين الكرة والمرمى
      tx = 0.5 + (bx - 0.5) * 0.6 + noise;
      ty = ownY - sgn * h * 0.2;
    } else {
      // وراء الكرة على خط مرمى الخصم، وإذا قريب يضرب
      var dx = bx - 0.5, dy = by - oppY;
      final len = math.sqrt(dx * dx + dy * dy);
      dx /= len;
      dy /= len;
      final sx = bx + dx * 0.12, sy = by + dy * 0.12;
      final d = math.sqrt(math.pow(m.px[p] - sx, 2) + math.pow(m.py[p] - sy, 2));
      // إذا الكرة بيني وبين مرماي (لازم ألف حولها)
      final behind = (m.py[p] - by) * sgn < 0;
      if (behind) {
        tx = bx + (bx < 0.5 ? 0.16 : -0.16);
        ty = by + sgn * 0.14;
      } else if (d > 0.08) {
        tx = sx;
        ty = sy;
      } else {
        tx = bx - dx * 0.1 + noise;
        ty = by - dy * 0.1;
      }
    }
    final k = const [0.35, 0.55, 0.75][lv];
    tx = m.px[p] + (tx - m.px[p]) * k;
    ty = m.py[p] + (ty - m.py[p]) * k;
    return {'m': 'pad', 'x': m.cx(tx), 'y': m.cy(ty), 'w': 0};
  }
}
