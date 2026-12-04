import 'dart:math' as math;

import 'game_model.dart';

/// قواعد «سفينة الكنز»: لعبة تعاونية، 2-4 لاعبين كلهم ضد اللعبة، كل واحد بتلفونه.
///
/// السفينة تمشي بنهر فيه صخور، و5 مراحل كل وحدة أصعب. أدوار:
/// - الدفة (helm): يميل يسار/يمين ([steer]).
/// - المجاديف (oars): كل ضغطة تسرّع السفينة، والسرعة تخف وحدها.
/// - المراقب (look): شاشته تشوف الصخور من بعيد (الباقين بالضباب)، ويگدر يأشّر «يسار/يمين».
/// - الإصلاح (fix): كل صدمة = ثقب، والثقوب تنقص البدن. يسد الثقب بـ3 ضغطات.
/// 2 لاعبين: الأول دفة+مراقب، الثاني مجاديف+إصلاح. 3: الثالث ياخذ الإصلاح. 4: دور لكل واحد.
/// البدن يوصل صفر = غرقت. بالنهاية «درجة التعاون» 0-3 نجوم.
/// المستويات: سهل صخور قليلة وتسريب بطيء، متوسط أكثر، صعب صخور كثيرة وتيار يسحب السفينة.
class ShipModel extends GameModel {
  ShipModel({required super.players, required super.crazy, required super.seed, int level = 1})
      : level = level.clamp(0, 2),
        out = List.filled(players, false) {
    _assign();
    _stage(0);
    phase = 'count';
    phaseAt = 0;
  }

  ShipModel.restore(super.j)
      : level = (j['lv'] as int?) ?? 1,
        out = [for (final v in j['out'] as List) v == true],
        roles = [
          for (final r in j['roles'] as List) [for (final v in r as List) v as String]
        ],
        stage = j['stg'] as int,
        dist = (j['d'] as num).toDouble(),
        x = (j['x'] as num).toDouble(),
        speed = (j['sp'] as num).toDouble(),
        steer = j['st'] as int,
        hull = (j['hull'] as num).toDouble(),
        holes = [for (final v in j['holes'] as List) (v as num).toDouble()],
        rocks = [for (final v in j['rocks'] as List) (v as num).toDouble()],
        hit = [for (final v in j['hit'] as List) v == true],
        phase = j['ph'] as String,
        phaseAt = (j['pat'] as num).toDouble(),
        warn = j['warn'] as int,
        warnAt = (j['wat'] as num).toDouble(),
        crashes = j['cr'] as int,
        done = j['done'] as int,
        super.restore();

  static const stages = 5;
  static const length = 60.0; // طول المرحلة
  static const shipW = 0.09; // نص عرض السفينة
  static const near = 3.5; // الضباب: الكل يشوف لهنا
  static const far = 12.0; // المراقب يشوف لهنا
  static const countdown = 6.0;
  static const harborTime = 3.5;
  static const maxHoles = 4;

  @override
  String get id => 'ship';
  @override
  int get tickHz => 15;
  @override
  int get localHz => 30;
  @override
  bool get secret => true;

  /// لعبة تعاونية: الكل يفوز أو الكل يخسر (ما تنحسب بالإحصائيات كفوز على أحد)
  @override
  bool get scored => false;

  final int level;
  List<bool> out;

  /// أدوار كل لاعب
  List<List<String>> roles = [];
  int stage = 0;

  /// المسافة بالمرحلة، ومكان السفينة بالعرض (0-1)، والسرعة
  double dist = 0, x = 0.5, speed = 0;
  int steer = 0;
  double hull = 100;

  /// تقدّم سد كل ثقب (0-1)
  List<double> holes = [];

  /// الصخور: [x، y، نص قطر] متتالية
  List<double> rocks = [];
  List<bool> hit = [];

  /// count، sail، harbor (بين المراحل)، win، sunk
  String phase = 'count';
  double phaseAt = 0;

  /// تأشير المراقب (-1 يسار، 1 يمين، 0 ماكو)
  int warn = 0;
  double warnAt = -10;
  int crashes = 0;

  /// كم مرحلة خلصت
  int done = 0;

  double get leak => const [1.6, 2.4, 2.9][level] + stage * 0.6;
  int get rockCount => (const [14, 20, 24][level] + stage * const [3, 4, 4][level]);

  @override
  bool get over => phase == 'win' || phase == 'sunk';
  bool get success => phase == 'win';
  @override
  int get winner => success ? 0 : -1;
  @override
  List<int> get winners => success ? [for (var p = 0; p < players; p++) p] : const [];
  @override
  List<int> get scores => [done];

  /// درجة التعاون: 3 نجوم = كل المراحل ببدن قوي، 2 = كل المراحل، 1 = 3 مراحل على الأقل
  int get stars => success ? (hull >= 60 && crashes <= 4 ? 3 : 2) : (done >= 3 ? 1 : 0);

  bool has(int p, String role) => p >= 0 && p < players && roles[p].contains(role);
  int whoHas(String role) {
    for (var p = 0; p < players; p++) {
      if (has(p, role)) return p;
    }
    return -1;
  }

  void _assign() {
    final alive = [for (var p = 0; p < players; p++) if (!out[p]) p];
    roles = List.generate(players, (_) => <String>[]);
    if (alive.isEmpty) return;
    const all = ['helm', 'oars', 'look', 'fix'];
    switch (alive.length) {
      case 1:
        roles[alive[0]] = [...all];
      case 2:
        roles[alive[0]] = ['helm', 'look'];
        roles[alive[1]] = ['oars', 'fix'];
      case 3:
        roles[alive[0]] = ['helm', 'look'];
        roles[alive[1]] = ['oars'];
        roles[alive[2]] = ['fix'];
      default:
        for (var i = 0; i < 4; i++) {
          roles[alive[i]] = [all[i]];
        }
    }
  }

  void _stage(int s) {
    stage = s;
    dist = 0;
    x = 0.5;
    speed = 0.8;
    steer = 0;
    warn = 0;
    rocks = [];
    // صخور متوزعة على المرحلة، مو بأول 6 وحدات، وكل صخرة تترك ممر
    final n = rockCount;
    for (var i = 0; i < n; i++) {
      final y = 6 + (length - 8) * (i + rng.next() * 0.8) / n;
      final r = 0.07 + rng.next() * (0.04 + stage * 0.01);
      rocks.addAll([0.12 + rng.next() * 0.76, y, r]);
    }
    hit = List.filled(n, false);
  }

  @override
  void input(int player, Map<String, dynamic> d) {
    if (player < 0 || player >= players || out[player] || phase != 'sail') return;
    switch (d['a']) {
      case 'steer':
        if (!has(player, 'helm')) return;
        final v = d['d'];
        if (v is int && v >= -1 && v <= 1) steer = v;
      case 'row':
        if (!has(player, 'oars')) return;
        speed = math.min(speed + 0.22, 3.4);
        emit('row');
      case 'fix':
        if (!has(player, 'fix')) return;
        final i = d['i'];
        if (i is! int || i < 0 || i >= holes.length) return;
        holes[i] += 0.34;
        if (holes[i] >= 1) {
          holes.removeAt(i);
          emit('fixed');
        } else {
          emit('patch');
        }
      case 'warn':
        if (!has(player, 'look')) return;
        final v = d['d'];
        if (v is int && v >= -1 && v <= 1) {
          warn = v;
          warnAt = time;
          emit('warn', {'d': v});
        }
    }
  }

  @override
  void step(double dt) {
    switch (phase) {
      case 'count':
        if (time - phaseAt >= countdown) {
          phase = 'sail';
          phaseAt = time;
          emit('go');
        }
        return;
      case 'harbor':
        if (time - phaseAt >= harborTime) {
          _stage(stage + 1);
          phase = 'sail';
          phaseAt = time;
          emit('go');
        }
        return;
      case 'sail':
        break;
      default:
        return;
    }
    // الحركة
    speed = math.max(0.6, speed - 0.5 * dt);
    x += steer * 0.55 * dt;
    if (level == 2) x += math.sin(time * 0.7 + stage) * 0.12 * dt; // تيار
    x = x.clamp(0.06, 0.94).toDouble();
    final before = dist;
    dist += speed * dt;
    // الصدمات: صخرة عبرت مقدمة السفينة وهي بنفس العرض
    for (var i = 0; i < hit.length; i++) {
      if (hit[i]) continue;
      final ry = rocks[i * 3 + 1];
      if (ry < before || ry > dist + 0.05) continue;
      final rx = rocks[i * 3], rr = rocks[i * 3 + 2];
      if ((rx - x).abs() < rr + shipW) {
        hit[i] = true;
        crashes++;
        speed = 0.5;
        if (holes.length < maxHoles) holes.add(0);
        hull = math.max(0, hull - 6);
        emit('crash', {'i': i});
      }
    }
    // التسريب
    hull = math.max(0, hull - holes.length * leak * dt);
    if (hull <= 0) {
      phase = 'sunk';
      phaseAt = time;
      emit('sunk');
      return;
    }
    if (warn != 0 && time - warnAt > 2) warn = 0;
    if (dist >= length) {
      done = stage + 1;
      if (stage + 1 >= stages) {
        phase = 'win';
        emit('win');
      } else {
        // بالميناء: البدن يتصلح شوية
        hull = math.min(100, hull + 15);
        phase = 'harbor';
        phaseAt = time;
        emit('harbor', {'s': stage + 1});
      }
    }
  }

  @override
  void forfeit(int player) {
    if (player < 0 || player >= players || out[player] || over) return;
    out[player] = true;
    emit('left', {'p': player});
    if (out.every((o) => o)) {
      phase = 'sunk';
      return;
    }
    // أدواره تنتقل للباقين
    _assign();
  }

  @override
  void again() {
    hull = 100;
    holes = [];
    crashes = 0;
    done = 0;
    _assign();
    _stage(0);
    phase = 'count';
    phaseAt = time;
    emit('again');
  }

  /// الضباب: بس المراقب يشوف الصخور البعيدة
  @override
  Map<String, dynamic> viewFor(int player) {
    final j = toJson();
    if (!has(player, 'look') && !over) {
      final r = <double>[];
      final h = <bool>[];
      for (var i = 0; i < hit.length; i++) {
        final y = rocks[i * 3 + 1];
        final seen = y - dist <= near;
        // الصخور المخفية تنرسل بمكان بعيد (حتى ما تنعرف)
        r.addAll(seen ? [rocks[i * 3], y, rocks[i * 3 + 2]] : [0, 9999, 0]);
        h.add(hit[i]);
      }
      j['rocks'] = r;
      j['hit'] = h;
    }
    j['rng'] = 0;
    return j;
  }

  @override
  Map<String, dynamic> save() => {
        'lv': level,
        'out': out,
        'roles': roles,
        'stg': stage,
        'd': dist,
        'x': x,
        'sp': speed,
        'st': steer,
        'hull': hull,
        'holes': holes,
        'rocks': rocks,
        'hit': hit,
        'ph': phase,
        'pat': phaseAt,
        'warn': warn,
        'wat': warnAt,
        'cr': crashes,
        'done': done,
      };
}

/// عقل الكمبيوتر بالسفينة: يلعب أدواره مثل لاعب ثاني بالطاقم.
/// الدفة تتجنب أقرب صخرة قدام (الضعيف يشوف أقرب ويتأخر)، المجاديف بإيقاع ثابت، الإصلاح يسد أول ثقب،
/// والمراقب يأشّر إذا صخرة جاية بطريق السفينة.
class ShipBot {
  static Map<String, dynamic>? move(ShipModel m, int p, int level, {bool peek = false}) {
    if (m.phase != 'sail' || m.out[p]) return null;
    final lv = level.clamp(0, 2);
    final tick = (m.time * 1000).floor();
    // نوزع الأدوار على التكّات حتى كل دور ياخذ دوره
    final roles = m.roles[p];
    if (roles.isEmpty) return null;
    final role = roles[(tick ~/ 90) % roles.length];
    switch (role) {
      case 'helm':
        final look = const [2.2, 3.0, 4.0][lv];
        var want = 0;
        var best = 99.0;
        for (var i = 0; i < m.hit.length; i++) {
          if (m.hit[i]) continue;
          final dy = m.rocks[i * 3 + 1] - m.dist;
          if (dy < 0 || dy > look) continue;
          final rx = m.rocks[i * 3], rr = m.rocks[i * 3 + 2];
          if ((rx - m.x).abs() < rr + ShipModel.shipW + 0.05 && dy < best) {
            best = dy;
            want = rx > m.x ? -1 : 1;
            if (m.x < 0.2) want = 1;
            if (m.x > 0.8) want = -1;
          }
        }
        if (want == 0 && (m.x - 0.5).abs() > 0.25) want = m.x > 0.5 ? -1 : 1;
        if (want == m.steer) return null;
        return peek ? const {'w': 0} : {'a': 'steer', 'd': want, 'w': const [260, 160, 80][lv]};
      case 'oars':
        if (m.speed > const [1.8, 2.3, 2.8][lv]) return null;
        return peek ? const {'w': 0} : {'a': 'row', 'w': const [320, 220, 160][lv]};
      case 'fix':
        if (m.holes.isEmpty) return null;
        return peek ? const {'w': 0} : {'a': 'fix', 'i': 0, 'w': const [420, 300, 200][lv]};
      default:
        return null;
    }
  }
}
