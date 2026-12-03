// توازن الكمبيوتر: dart run tools/balance_test.dart
// يقيس قوة الكمبيوتر بكل مستوى بأرقام قريبة من الإنسان (مو بس «الصعب يغلب السهل»).
// الحدود مأخوذة من لاعب عادي بالتلفون: لازم السهل أضعف منه بوضوح، والمتوسط قريب منه، والصعب تحدي.
import 'dart:math' as math;

import '../lib/logic/models.dart';
import '../lib/logic/pigeon_logic.dart';
import '../lib/logic/quiz_logic.dart';
import '../lib/logic/game_model.dart';

var fails = 0;
void check(bool ok, String what) {
  print('${ok ? 'OK  ' : 'FAIL'} $what');
  if (!ok) fails++;
}

/// مثل LocalSession: الكمبيوتر ينتظر 'w' (أو وقت تفكير) قبل حركته
double _wait(Map<String, dynamic>? hint, int level, math.Random r) {
  final w = hint?['w'];
  return w is num ? w / 1000 : (level == 2 ? 0.55 : 0.8) + r.nextDouble() * 0.7;
}

/// الحمامة: كمبيوتر وحده (الخصم ما يرمي)، كم إصابة بالدقيقة
double pigeonHitsPerMin(int level, int seed) {
  final r = math.Random(seed);
  final m = createModel('pigeon', players: 2, crazy: false, seed: seed, level: level) as PigeonModel;
  final hz = m.localHz;
  var botAt = -1.0;
  final t0 = 4.0;
  for (var i = 0; i < hz * (t0 + 60) && !m.over; i++) {
    m.advance(1 / hz);
    if (botAt < 0) {
      final hint = botMove(m, 0, level, r, peek: true);
      if (hint != null) botAt = m.time + _wait(hint, level, r);
    } else if (m.time >= botAt) {
      botAt = -1;
      final mv = botMove(m, 0, level, r);
      if (mv != null) m.input(0, mv);
    }
  }
  return m.score[0].toDouble();
}


/// «إنسان عادي» بألعاب الدور: ياخذ الفوز إذا يشوفه، ويسد تهديد الخصم الواضح، وغير هيج يلعب عشوائي
Map<String, dynamic>? casual(GameModel m, int p, math.Random r) {
  final opts = <Map<String, dynamic>>[];
  final n = m.id == 'xo' ? (m.toJson()['board'] as List).length : 7;
  for (var i = 0; i < n; i++) {
    final mv = m.id == 'xo' ? {'m': 'put', 'i': i} : {'m': 'drop', 'c': i};
    final c = restoreModel(m.toJson());
    final before = c.toJson().toString();
    c.input(p, mv);
    if (c.toJson().toString() != before) opts.add(mv);
  }
  if (opts.isEmpty) return null;
  for (final mv in opts) {
    final c = restoreModel(m.toJson())..input(p, mv);
    if (c.over && c.winner == p) return mv;
  }
  // يسد: حركة تمنع الخصم يفوز بحركته الجاية (بالشوفة البسيطة)
  final safe = [
    for (final mv in opts)
      if (!_oppWinsNext(restoreModel(m.toJson())..input(p, mv), 1 - p)) mv
  ];
  final pool = safe.isEmpty ? opts : safe;
  if (m.id == 'connect4') {
    // الإنسان يحب النص ويبني خطوط: يختار الحركة اللي تقرّبه لأربعة (أطول خط إله بعدها)، وبالتعادل النص
    double score(Map<String, dynamic> mv) {
      final c = restoreModel(m.toJson())..input(p, mv);
      final b = (c.toJson()['grid'] ?? c.toJson()['cells'] ?? c.toJson()['b']) as List?;
      final col = mv['c'] as int;
      return (b == null ? 0 : _longest(b, p) * 2.0) + (3 - (col - 3).abs()) * 0.5 + r.nextDouble() * 1.5;
    }
    pool.sort((a, b) => score(b).compareTo(score(a)));
    return pool.first;
  }
  return pool[r.nextInt(pool.length)];
}

/// أطول خط للاعب p بلوحة أربعة بالصف (قائمة 42 خانة أو قائمة أعمدة)
int _longest(List b, int p) {
  List<List<int>> g;
  if (b.isNotEmpty && b.first is List) {
    g = [for (final c in b) [for (final v in c as List) v as int]];
  } else {
    g = [for (var c = 0; c < 7; c++) [for (var r = 0; r < 6; r++) b[r * 7 + c] as int]];
  }
  int at(int c, int r) => c < 0 || c >= g.length || r < 0 || r >= g[c].length ? -9 : g[c][r];
  var best = 0;
  for (var c = 0; c < g.length; c++) {
    for (var r = 0; r < g[c].length; r++) {
      if (at(c, r) != p) continue;
      for (final d in const [(1, 0), (0, 1), (1, 1), (1, -1)]) {
        var k = 1;
        while (at(c + d.$1 * k, r + d.$2 * k) == p) {
          k++;
        }
        if (k > best) best = k;
      }
    }
  }
  return best;
}

bool _oppWinsNext(GameModel m, int o) {
  if (m.over) return false;
  final n = m.id == 'xo' ? (m.toJson()['board'] as List).length : 7;
  for (var i = 0; i < n; i++) {
    final mv = m.id == 'xo' ? {'m': 'put', 'i': i} : {'m': 'drop', 'c': i};
    final c = restoreModel(m.toJson())..input(o, mv);
    if (c.over && c.winner == o) return true;
  }
  return false;
}

/// نسبة فوز الكمبيوتر على «الإنسان العادي» (التعادل نص)
double vsCasual(String id, int level, int games) {
  var score = 0.0;
  for (var g = 0; g < games; g++) {
    final r = math.Random(g * 13 + level);
    final m = createModel(id, players: 2, crazy: false, seed: g + 1, level: level);
    final bot = g % 2; // يتبادلون مين يبدي
    for (var k = 0; k < 400 && !m.over; k++) {
      final turn = m.toJson()['turn'] as int;
      final mv = turn == bot ? botMove(m, turn, level, r) : casual(m, turn, r);
      if (mv == null) break;
      m.input(turn, mv);
    }
    if (m.winner == bot) {
      score += 1;
    } else if (m.winner < 0) {
      score += 0.5;
    }
  }
  return score / games;
}

void main() {
  // الحمامة: الإنسان العادي ~4-6 إصابات بالدقيقة
  for (var lv = 0; lv < 3; lv++) {
    var sum = 0.0;
    for (var s = 1; s <= 6; s++) {
      sum += pigeonHitsPerMin(lv, s);
    }
    final avg = sum / 6;
    print('pigeon level $lv: ${avg.toStringAsFixed(1)} hits/min');
    final range = const [(0.5, 3.5), (2.5, 6.0), (4.0, 9.0)][lv];
    check(avg >= range.$1 && avg <= range.$2, 'pigeon level $lv between ${range.$1}-${range.$2} hits/min');
  }

  // سؤال وجواب: الدقة ووقت الجواب، ولازم مرات يسبق الإنسان (اللي يجاوب ~5 ثواني)
  for (var lv = 0; lv < 3; lv++) {
    var right = 0, total = 0, before5 = 0, timeSum = 0.0;
    for (var s = 1; s <= 30; s++) {
      final m = createModel('quiz', players: 2, crazy: false, seed: s, level: lv) as QuizModel;
      final r = math.Random(s);
      final hz = m.localHz;
      var answered = -1;
      for (var i = 0; i < hz * 400 && !m.over; i++) {
        m.advance(1 / hz);
        if (m.answers[1] < 0 && !m.reveal) {
          final mv = botMove(m, 1, lv, r);
          if (mv != null) {
            final at = m.time - m.askedAt;
            m.input(1, mv);
            total++;
            timeSum += at;
            if (at < 5) before5++;
            if (mv['a'] == m.current.$3) right++;
            answered = m.qi;
          }
        }
        // الإنسان يجاوب بعد 5 ثواني (حتى السؤال يخلص)
        if (m.answers[0] < 0 && !m.reveal && m.time - m.askedAt > 5 && m.started) m.input(0, {'m': 'ans', 'a': 0});
      }
      if (answered < 0) {}
    }
    final acc = right / total, avgT = timeSum / total, fast = before5 / total;
    print('quiz level $lv: accuracy ${(acc * 100).round()}%, avg ${avgT.toStringAsFixed(1)}s, before me ${(fast * 100).round()}%');
    check(acc >= const [0.4, 0.55, 0.68][lv] && acc <= const [0.68, 0.78, 0.9][lv], 'quiz level $lv accuracy in range');
    check(fast >= 0.15 && fast <= const [0.55, 0.7, 0.85][lv], 'quiz level $lv sometimes faster than me, sometimes slower');
  }
  // إكس أو وأربعة بالصف ضد «الإنسان العادي»: السهل يخسر أغلب الأحيان، المتوسط نص بنص، الصعب يغلب أكثر بس مو دائماً
  for (final id in ['xo', 'connect4']) {
    for (var lv = 0; lv < 3; lv++) {
      final w = vsCasual(id, lv, 40);
      print('$id level $lv: computer score ${(w * 100).round()}% vs casual player');
      // أربعة بالصف الصعب (اسحب من تحت) قواعده غير، و«الإنسان العادي» هنا ما يسحب، فالمقارنة أوسع
      final range = id == 'connect4' && lv == 2 ? (0.3, 0.88) : const [(0.0, 0.45), (0.3, 0.7), (0.5, 0.88)][lv];
      check(w >= range.$1 && w <= range.$2, '$id level $lv in ${(range.$1 * 100).round()}-${(range.$2 * 100).round()}%');
    }
  }
  print(fails == 0 ? 'كلشي تمام' : '$fails FAIL');
}
