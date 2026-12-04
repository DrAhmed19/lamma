import 'dart:math' as math;

import 'game_model.dart';

/// قواعد «كرة قدم صغيرة»: 2 (واحد ضد واحد) أو 4 (اثنين ضد اثنين)، ملعب من فوق.
/// الفريق = p % 2: الفريق 0 تحت (y كبير) ويهاجم فوگ. كل لاعب دائرة يدز مكانها (مثل مضرب الهوكي)
/// والكرة تنضرب بالتصادم: قوة الضربة من سرعة الإصبع. الكرة أثقل من قرص الهوكي (ترتد أقل وتوگف أسرع).
///
/// المستويات: سهل مرمى عريض وبدون وقت (أول من يوصل 5)، متوسط مرمى أصغر و3 دقايق،
/// صعب حارس آلي لكل فريق ومرمى أضيق و3 دقايق. انتهى الوقت متعادلين = هدف ذهبي.
class SoccerModel extends GameModel {
  SoccerModel({required super.players, required super.crazy, required super.seed, int level = 0})
      : level = level.clamp(0, 2),
        px = List.filled(players, 0.5),
        py = List.filled(players, 0),
        vx = List.filled(players, 0),
        vy = List.filled(players, 0),
        hasT = List.filled(players, false),
        tx = List.filled(players, 0),
        ty = List.filled(players, 0),
        out = List.filled(players, false) {
    _kickoff(-1);
  }

  SoccerModel.restore(super.j)
      : level = (j['lv'] as int?) ?? 0,
        px = _l(j['px']),
        py = _l(j['py']),
        vx = _l(j['vx']),
        vy = _l(j['vy']),
        hasT = [for (final v in j['ht'] as List) v == true],
        tx = _l(j['tx']),
        ty = _l(j['ty']),
        out = [for (final v in j['out'] as List) v == true],
        bx = (j['bx'] as num).toDouble(),
        by = (j['by'] as num).toDouble(),
        bvx = (j['bvx'] as num).toDouble(),
        bvy = (j['bvy'] as num).toDouble(),
        kx = _l(j['kx']),
        goals = [for (final v in j['goals'] as List) v as int],
        lastScorer = j['ls'] as int,
        goalUntil = (j['gu'] as num).toDouble(),
        startAt = (j['start'] as num).toDouble(),
        golden = j['gold'] == true,
        win = j['win'] as int,
        finished = j['fin'] == true,
        super.restore();

  static List<double> _l(dynamic v) => [for (final x in v as List) (x as num).toDouble()];

  static const target = 5;
  static const countdown = 2.6;
  static const h = 1.6;
  static const rp = 0.072; // نص قطر اللاعب
  static const rb = 0.046; // نص قطر الكرة
  static const rk = 0.058; // الحارس
  static const matchTime = 180.0;
  static const maxSpeed = 3.0;

  @override
  String get id => 'soccer';
  @override
  int get tickHz => 30;
  @override
  int get localHz => 60;
  @override
  bool get teams => players == 4;

  final int level;
  double get gw => const [0.24, 0.21, 0.22][level];

  /// قطع الزوايا (مسافة على كل ضلع من الزاوية)
  static const corner = 0.13;
  bool get timed => level >= 1;
  bool get keepers => level == 2;

  List<double> px, py, vx, vy;
  List<bool> hasT;
  List<double> tx, ty;
  List<bool> out;
  double bx = 0.5, by = h / 2, bvx = 0, bvy = 0;

  /// مكان الحارسين بالعرض (الفريق 0 تحت، 1 فوگ)
  List<double> kx = [0.5, 0.5];
  List<int> goals = [0, 0];
  int lastScorer = -1;
  double goalUntil = 0;
  double startAt = countdown;
  bool golden = false;
  int win = -1;
  bool finished = false;
  double _lastWall = -1, _stuck = 0, _ax = 0, _ay = 0;

  static int teamOf(int p) => p % 2;
  bool get counting => time < startAt;

  /// الوقت الباقي (بالمستويات اللي بيها وقت)
  double get clock => timed ? (matchTime - (time - startAt).clamp(0, matchTime)).toDouble() : 0;

  double get keeperY0 => h - 0.075;
  double get keeperY1 => 0.075;

  @override
  bool get over => finished;
  @override
  int get winner => win;
  @override
  List<int> get winners => win < 0 ? const [] : [for (var p = win; p < players; p += 2) p];
  @override
  List<int> get scores => goals;

  void _kickoff(int conceder) {
    for (var p = 0; p < players; p++) {
      final t = teamOf(p);
      final pair = players == 4;
      final x = pair ? (p < 2 ? 0.3 : 0.7) : 0.5;
      // بالأربعة: واحد متقدم وواحد مدافع
      final back = pair && p >= 2;
      final y = back ? h * 0.85 : h * 0.68;
      px[p] = t == 0 ? x : 1 - x;
      py[p] = t == 0 ? y : h - y;
      vx[p] = 0;
      vy[p] = 0;
      hasT[p] = false;
    }
    bx = 0.5;
    by = h / 2 + (conceder == 0 ? h * 0.08 : (conceder == 1 ? -h * 0.08 : 0.0));
    bvx = 0;
    bvy = 0;
    kx = [0.5, 0.5];
  }

  double cx(double x) => x.clamp(rp, 1 - rp).toDouble();
  double cy(double y) => y.clamp(rp, h - rp).toDouble();

  @override
  void input(int player, Map<String, dynamic> d) {
    if (player < 0 || player >= players || finished || out[player]) return;
    switch (d['m']) {
      case 'pad':
        final x = d['x'], y = d['y'];
        if (x is! num || y is! num || !x.isFinite || !y.isFinite) return;
        tx[player] = x.toDouble();
        ty[player] = y.toDouble();
        hasT[player] = true;
      case 'rel':
        hasT[player] = false;
    }
  }

  @override
  void step(double dt) {
    if (finished) return;
    final steps = (dt * 120).round().clamp(1, 8);
    final sdt = dt / steps;
    for (var i = 0; i < steps; i++) {
      _movePlayers(sdt);
      if (counting || time < goalUntil) continue;
      _moveKeepers(sdt);
      if (_moveBall(sdt)) return;
    }
    if (timed && !golden && !counting && time - startAt >= matchTime && time >= goalUntil) {
      if (goals[0] == goals[1]) {
        golden = true;
        emit('golden');
      } else {
        _finish(goals[0] > goals[1] ? 0 : 1);
      }
    }
  }

  void _movePlayers(double sdt) {
    for (var p = 0; p < players; p++) {
      if (out[p]) continue;
      if (!hasT[p]) {
        final f = math.exp(-14 * sdt);
        vx[p] *= f;
        vy[p] *= f;
        continue;
      }
      final nx = cx(tx[p]), ny = cy(ty[p]);
      var dx = nx - px[p], dy = ny - py[p];
      final dist = math.sqrt(dx * dx + dy * dy);
      final maxStep = 9 * sdt;
      if (dist > maxStep) {
        dx = dx / dist * maxStep;
        dy = dy / dist * maxStep;
      }
      final nvx = dx / sdt, nvy = dy / sdt;
      vx[p] += (nvx - vx[p]) * 0.25;
      vy[p] += (nvy - vy[p]) * 0.25;
      px[p] += dx;
      py[p] += dy;
    }
    // اللاعبين ما يدخلون ببعض
    for (var a = 0; a < players; a++) {
      for (var b = a + 1; b < players; b++) {
        if (out[a] || out[b]) continue;
        final dx = px[b] - px[a], dy = py[b] - py[a];
        final d = math.sqrt(dx * dx + dy * dy);
        if (d < 2 * rp && d > 0.0001) {
          final push = (2 * rp - d) / 2;
          final nx = dx / d, ny = dy / d;
          px[a] = cx(px[a] - nx * push);
          py[a] = cy(py[a] - ny * push);
          px[b] = cx(px[b] + nx * push);
          py[b] = cy(py[b] + ny * push);
        }
      }
    }
  }

  void _moveKeepers(double sdt) {
    if (!keepers) return;
    for (var t = 0; t < 2; t++) {
      // يتابع الكرة بالعرض، أبطأ من اللاعب، وما يطلع من مرماه
      final want = bx.clamp(0.5 - gw + rk * 0.5, 0.5 + gw - rk * 0.5).toDouble();
      final step = 0.5 * sdt;
      kx[t] += (want - kx[t]).clamp(-step, step);
    }
  }

  void _wall() {
    final sp = math.sqrt(bvx * bvx + bvy * bvy);
    if (time - _lastWall > 0.08 && sp > 0.5) {
      emit('wall');
      _lastWall = time;
    }
  }

  void _bounce(double cxp, double cyp, double r, double ovx, double ovy, double k, {bool kick = false}) {
    final dx = bx - cxp, dy = by - cyp;
    final dist = math.sqrt(dx * dx + dy * dy);
    final minD = r + rb;
    if (dist >= minD || dist < 0.0001) return;
    final nx = dx / dist, ny = dy / dist;
    bx = cxp + nx * minD;
    by = cyp + ny * minD;
    final rx = bvx - ovx, ry = bvy - ovy;
    final vn = rx * nx + ry * ny;
    if (vn < 0) {
      bvx -= nx * k * vn;
      bvy -= ny * k * vn;
      if (kick && -vn > 0.4) emit('kick', {'i': double.parse((-vn).toStringAsFixed(2))});
      if (!kick) emit('save');
    }
  }

  bool _moveBall(double sdt) {
    bx += bvx * sdt;
    by += bvy * sdt;
    final inGoal = (bx - 0.5).abs() < gw - rb * 0.3;
    if (bx < rb) {
      bx = rb;
      bvx = bvx.abs() * 0.7;
      _wall();
    } else if (bx > 1 - rb) {
      bx = 1 - rb;
      bvx = -bvx.abs() * 0.7;
      _wall();
    }
    if (by < rb) {
      if (inGoal) {
        if (by < -rb) {
          _goal(0);
          return true;
        }
      } else {
        by = rb;
        bvy = bvy.abs() * 0.7;
        _wall();
      }
    } else if (by > h - rb) {
      if (inGoal) {
        if (by > h + rb) {
          _goal(1);
          return true;
        }
      } else {
        by = h - rb;
        bvy = -bvy.abs() * 0.7;
        _wall();
      }
    }
    if (keepers) {
      _bounce(kx[0], keeperY0, rk, 0, 0, 1.6);
      _bounce(kx[1], keeperY1, rk, 0, 0, 1.6);
    }
    for (var p = 0; p < players; p++) {
      if (!out[p]) _bounce(px[p], py[p], rp, vx[p], vy[p], 1.55, kick: true);
    }
    // الكرة ما تطلع من الملعب (إلا بالمرمى): إذا انحصرت بين لاعب والحائط، اللاعب هو اللي ينزاح
    final mouth = (bx - 0.5).abs() < gw - rb * 0.3;
    bx = bx.clamp(rb, 1 - rb).toDouble();
    if (!mouth) by = by.clamp(rb, h - rb).toDouble();
    for (var p = 0; p < players; p++) {
      if (out[p]) continue;
      final dx = px[p] - bx, dy = py[p] - by;
      final d = math.sqrt(dx * dx + dy * dy);
      const minD = rp + rb;
      if (d < minD) {
        final nx = d > 0.0001 ? dx / d : 0.0, ny = d > 0.0001 ? dy / d : 1.0;
        px[p] = cx(bx + nx * minD);
        py[p] = cy(by + ny * minD);
      }
    }
    // الزوايا مقطوعة بزاوية 45 (مثل طاولات الكرة) حتى الكرة ما تستقر بالزاوية وينحصر وياها اللاعب
    for (final sx in const [1.0, -1.0]) {
      for (final sy in const [1.0, -1.0]) {
        final ux = sx > 0 ? bx : 1 - bx, uy = sy > 0 ? by : h - by;
        final over = corner + rb * math.sqrt2 - (ux + uy);
        if (over <= 0) continue;
        bx += sx * over / 2;
        by += sy * over / 2;
        final vn = (bvx * sx + bvy * sy) / math.sqrt2;
        if (vn < 0) {
          bvx -= 1.7 * vn * sx / math.sqrt2;
          bvy -= 1.7 * vn * sy / math.sqrt2;
          _wall();
        }
      }
    }
    // الكرة محصورة بالحائط أو الزاوية 1.5 ثانية (ما تتحرك من مكانها): ترجع شوية صوب النص
    final edge = bx < 0.15 || bx > 0.85 || by < 0.15 || by > h - 0.15;
    if (edge && (bx - _ax).abs() + (by - _ay).abs() < 0.04) {
      _stuck += sdt;
    } else {
      _stuck = 0;
      _ax = bx;
      _ay = by;
    }
    if (_stuck > 1.5) {
      _stuck = 0;
      final dx = 0.5 - bx, dy = h / 2 - by;
      final d = math.sqrt(dx * dx + dy * dy);
      bx += dx / d * 0.12;
      by += dy / d * 0.12;
      bvx = dx / d * 0.8;
      bvy = dy / d * 0.8;
      emit('wall');
    }
    final sp = math.sqrt(bvx * bvx + bvy * bvy);
    if (sp > maxSpeed) {
      bvx = bvx / sp * maxSpeed;
      bvy = bvy / sp * maxSpeed;
    }
    final damp = math.exp(-0.75 * sdt);
    bvx *= damp;
    bvy *= damp;
    return false;
  }

  void _goal(int team) {
    goals[team]++;
    lastScorer = team;
    emit('goal', {'p': team});
    if (goals[team] >= target || golden) {
      _finish(team);
      return;
    }
    goalUntil = time + 1.2;
    _kickoff(1 - team);
  }

  void _finish(int team) {
    win = team;
    finished = true;
    emit('win', {'p': team});
  }

  @override
  void forfeit(int player) {
    if (finished || player < 0 || player >= players || out[player]) return;
    out[player] = true;
    hasT[player] = false;
    final t = teamOf(player);
    final left = [for (var p = t; p < players; p += 2) if (!out[p]) p];
    if (left.isEmpty) {
      win = 1 - t;
      finished = true;
      emit('win', {'p': win, 'forfeit': true});
    }
  }

  @override
  void again() {
    goals = [0, 0];
    win = -1;
    finished = false;
    golden = false;
    lastScorer = -1;
    goalUntil = 0;
    _kickoff(-1);
    startAt = time + countdown;
    emit('again');
  }

  @override
  Map<String, dynamic> save() => {
        'lv': level,
        'px': px,
        'py': py,
        'vx': vx,
        'vy': vy,
        'ht': hasT,
        'tx': tx,
        'ty': ty,
        'out': out,
        'bx': bx,
        'by': by,
        'bvx': bvx,
        'bvy': bvy,
        'kx': kx,
        'goals': goals,
        'ls': lastScorer,
        'gu': goalUntil,
        'start': startAt,
        'gold': golden,
        'win': win,
        'fin': finished,
      };
}
