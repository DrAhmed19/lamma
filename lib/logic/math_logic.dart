import 'game_model.dart';

/// قواعد «سباق الحساب»: 2-8 لاعبين. مسألة و4 أجوبة، وأول من يجاوب صح ياخذ نقطة.
/// الجواب الغلط = تجميد 3 ثواني (ما تگدر تجاوب). المسائل تصعب كل 3 نقاط (حسب المتصدر).
/// أول من يوصل 10 نقاط يفوز.
/// المستويات: سهل جمع وطرح، متوسط ضرب وقسمة ويا الجمع والطرح، صعب كلشي ويا أقواس.
class MathModel extends GameModel {
  MathModel({required super.players, required super.crazy, required super.seed, int level = 0})
      : level = level.clamp(0, 2),
        score = List.filled(players, 0),
        frozen = List.filled(players, 0),
        out = List.filled(players, false),
        tried = List.filled(players, -1);

  MathModel.restore(super.j)
      : level = (j['lv'] as int?) ?? 0,
        score = [for (final v in j['sc'] as List) v as int],
        frozen = [for (final v in j['fz'] as List) (v as num).toDouble()],
        out = [for (final v in j['out'] as List) v == true],
        tried = [for (final v in j['tr'] as List) v as int],
        q = j['q'] as String,
        opts = [for (final v in j['opts'] as List) v as int],
        correct = j['c'] as int,
        pi = j['pi'] as int,
        phase = j['ph'] as String,
        phaseAt = (j['pat'] as num).toDouble(),
        solver = j['sv'] as int,
        startAt = (j['start'] as num).toDouble(),
        win = j['win'] as int,
        super.restore();

  static const target = 10;
  static const countdown = 2.6;
  static const freezeTime = 3.0;
  static const askTime = 15.0;
  static const revealTime = 1.4;

  @override
  String get id => 'math';
  @override
  int get tickHz => 10;
  @override
  int get localHz => 20;

  final int level;
  List<int> score;

  /// متجمّد لحد هالوقت
  List<double> frozen;
  List<bool> out;

  /// آخر جواب غلط بهالمسألة (حتى ينعرض أحمر)، -1 = ماكو
  List<int> tried;

  String q = '';
  List<int> opts = [0, 0, 0, 0];
  int correct = 0;

  /// رقم المسألة
  int pi = 0;

  /// count، ask، reveal (أحد حلّها أو خلص الوقت)، over
  String phase = 'count';
  double phaseAt = 0;
  int solver = -1;
  double startAt = countdown;
  int win = -1;

  bool get counting => phase == 'count';
  int get tier => (score.fold(0, (a, b) => a > b ? a : b)) ~/ 3;
  double get timeLeft => phase == 'ask' ? (askTime - (time - phaseAt)).clamp(0, askTime).toDouble() : 0;
  bool isFrozen(int p) => frozen[p] > time;

  @override
  bool get over => phase == 'over';
  @override
  int get winner => win;
  @override
  List<int> get scores => score;

  int _r(int a, int b) => a + rng.nextInt(b - a + 1);

  /// مسألة جديدة حسب المستوى والصعوبة الحالية
  void _make() {
    final t = tier.clamp(0, 3);
    int ans;
    String text;
    final kinds = switch (level) { 0 => ['+', '-'], 1 => ['+', '-', '×', '÷'], _ => ['+', '-', '×', '÷', '()'] };
    final k = kinds[rng.nextInt(kinds.length)];
    final big = [10, 20, 50, 100][t];
    switch (k) {
      case '+':
        final a = _r(1, big), b = _r(1, big);
        ans = a + b;
        text = '$a + $b';
      case '-':
        final a = _r(2, big), b = _r(1, a);
        ans = a - b;
        text = '$a - $b';
      case '×':
        final top = [5, 9, 12, 15][t];
        final a = _r(2, top), b = _r(2, level == 2 ? top : 10);
        ans = a * b;
        text = '$a × $b';
      case '÷':
        final top = [5, 9, 12, 15][t];
        final b = _r(2, top), ans0 = _r(2, 10);
        ans = ans0;
        text = '${b * ans0} ÷ $b';
      default:
        final a = _r(1, [9, 15, 20, 30][t]), b = _r(1, [9, 15, 20, 30][t]), c = _r(2, [4, 6, 9, 12][t]);
        if (rng.nextBool()) {
          ans = (a + b) * c;
          text = '($a + $b) × $c';
        } else {
          final hi = a > b ? a : b, lo = a > b ? b : a;
          ans = (hi - lo) * c;
          text = '($hi - $lo) × $c';
        }
    }
    // أجوبة غلط قريبة (حتى ما ينحزر بسهولة)
    final wrong = <int>{};
    final deltas = [1, 2, 10, -1, -2, -10, 3, 5, 11, 9];
    var guard = 0;
    while (wrong.length < 3 && guard++ < 50) {
      final d = deltas[rng.nextInt(deltas.length)];
      final w = ans + d;
      if (w >= 0 && w != ans) wrong.add(w);
    }
    var x = 1;
    while (wrong.length < 3) {
      if (ans + x != ans) wrong.add(ans + x);
      x++;
    }
    final all = [ans, ...wrong.take(3)];
    for (var i = all.length - 1; i > 0; i--) {
      final j = rng.nextInt(i + 1);
      final tmp = all[i];
      all[i] = all[j];
      all[j] = tmp;
    }
    q = text;
    opts = all;
    correct = all.indexOf(ans);
    tried = List.filled(players, -1);
    solver = -1;
    pi++;
    phase = 'ask';
    phaseAt = time;
    emit('q', {'i': pi});
  }

  @override
  void step(double dt) {
    switch (phase) {
      case 'count':
        if (time >= startAt) _make();
      case 'ask':
        if (time - phaseAt >= askTime) {
          phase = 'reveal';
          phaseAt = time;
          emit('reveal', {'p': -1, 'c': correct});
        }
      case 'reveal':
        if (time - phaseAt >= revealTime) _make();
    }
  }

  @override
  void input(int player, Map<String, dynamic> d) {
    if (d['m'] != 'ans' || phase != 'ask' || player < 0 || player >= players || out[player] || isFrozen(player)) return;
    final a = d['a'];
    if (a is! int || a < 0 || a > 3) return;
    if (a == correct) {
      score[player]++;
      solver = player;
      emit('reveal', {'p': player, 'c': correct});
      if (score[player] >= target) {
        win = player;
        phase = 'over';
        emit('win', {'p': player});
        return;
      }
      phase = 'reveal';
      phaseAt = time;
    } else {
      tried[player] = a;
      frozen[player] = time + freezeTime;
      emit('freeze', {'p': player});
    }
  }

  @override
  void forfeit(int player) {
    if (over || player < 0 || player >= players || out[player]) return;
    out[player] = true;
    final alive = [for (var p = 0; p < players; p++) if (!out[p]) p];
    if (alive.length == 1) {
      win = alive.first;
      phase = 'over';
      emit('win', {'p': win});
    }
  }

  @override
  void again() {
    score = List.filled(players, 0);
    frozen = List.filled(players, 0);
    tried = List.filled(players, -1);
    win = -1;
    solver = -1;
    phase = 'count';
    startAt = time + countdown;
    phaseAt = time;
    emit('again');
  }

  @override
  Map<String, dynamic> save() => {
        'lv': level,
        'sc': score,
        'fz': frozen,
        'out': out,
        'tr': tried,
        'q': q,
        'opts': opts,
        'c': correct,
        'pi': pi,
        'ph': phase,
        'pat': phaseAt,
        'sv': solver,
        'start': startAt,
        'win': win,
      };
}

/// عقل الكمبيوتر بالحساب: لكل مسألة يحسبها بوقت يعتمد على صعوبتها ومستواه، ومرات يغلط (فيتجمد).
/// كل شي ثابت للمسألة (hash) حتى ما يتغير كل إطار.
class MathBot {
  static Map<String, dynamic>? move(MathModel m, int p, int level, {bool peek = false}) {
    if (m.phase != 'ask' || m.out[p] || m.isFrozen(p)) return null;
    final lv = level.clamp(0, 2);
    int h(int k) => ((m.pi + 1) * 7919 + p * 104729 + k * 1299709) & 0x7fffffff;
    double u(int k) => (h(k) % 10000) / 10000;
    final hard = m.q.contains('×') || m.q.contains('÷') || m.q.contains('(');
    final base = const [3.4, 2.4, 1.7][lv] + (hard ? const [2.2, 1.5, 1.0][lv] : 0) + m.tier * 0.4;
    // بعد ما غلط مرة (تجمد)، يرجع يحاول بنفس الوقت تقريباً
    final wait = base + u(2) * const [3.0, 2.2, 1.4][lv] + (m.tried[p] >= 0 ? 0.8 : 0);
    if (m.time - m.phaseAt < wait) return null;
    if (peek) return const {};
    final wrong = m.tried[p] < 0 && u(3) < const [0.3, 0.15, 0.06][lv];
    final a = wrong ? (m.correct + 1 + (h(4) % 3)) % 4 : m.correct;
    return {'m': 'ans', 'a': a};
  }
}
