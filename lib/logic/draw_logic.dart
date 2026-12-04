import 'draw_bank.dart';
import 'game_model.dart';

/// قواعد «سباق الرسم»: 3-8 لاعبين، كل واحد بتلفونه.
///
/// - بالدور كل لاعب يصير رسّام: يختار كلمة من 3 ويرسمها، والباقي يكتبون حزراتهم.
/// - أول من يحزر ياخذ نقاط أكثر (10، 8، 6... وأقل شي 3)، والرسّام نقطتين عن كل واحد حزر.
/// - الحزرة تتسامح بالإملاء (همزات، ة/ه، ى/ي، «ال»، المسافات). الغلط ما ينعرض لأحد (بدون نص حر).
/// - السر: الكلمة مخفية عن اللي ما حزروا ([viewFor]) ويوصلهم بس شكلها (عدد الحروف والتلميح).
/// - الرسم: خطوط بإحداثيات 0-1000 ([strokes]: [لون، سمك، x، y، x، y...]) بحد نقاط حتى الحالة ما تكبر.
/// المستويات: سهل 80 ثانية وكلمات سهلة وأول حرف ظاهر من البداية، متوسط 60 ثانية والحرف الأول بنص الوقت،
/// صعب 45 ثانية وكلمات صعبة وبدون تلميح.
class DrawModel extends GameModel {
  DrawModel({required super.players, required super.crazy, required super.seed, int level = 1})
      : level = level.clamp(0, 2),
        out = List.filled(players, false),
        score = List.filled(players, 0),
        got = List.filled(players, -1) {
    _order();
  }

  DrawModel.restore(super.j)
      : level = (j['lv'] as int?) ?? 1,
        out = [for (final v in j['out'] as List) v == true],
        score = [for (final v in j['sc'] as List) v as int],
        got = [for (final v in j['got'] as List) v as int],
        order = [for (final v in j['ord'] as List) v as int],
        oi = j['oi'] as int,
        used = [for (final v in j['used'] as List) v as int],
        opts = [for (final v in j['opts'] as List) v as int],
        word = j['w'] as int,
        maskStr = (j['mask'] as String?) ?? '',
        phase = j['ph'] as String,
        phaseAt = (j['pat'] as num).toDouble(),
        strokes = [
          for (final s in j['strokes'] as List) [for (final v in s as List) v as int]
        ],
        gain = [for (final v in j['gain'] as List) v as int],
        super.restore();

  final int level;

  double get drawTime => const [80.0, 60.0, 45.0][level];
  static const chooseTime = 12.0;
  static const revealTime = 5.0;
  static const countdown = 2.6;
  static const maxPoints = 1800;

  @override
  String get id => 'draw';
  @override
  int get tickHz => 4;
  @override
  bool get secret => true;

  List<bool> out;
  List<int> score;

  /// ترتيب الحزر بهذي الجولة (0 أول واحد، -1 ما حزر بعد)
  List<int> got;

  /// ترتيب الرسامين (كل لاعب مرة، ومرتين إذا 3-4 لاعبين)، ورقم الدور
  List<int> order = [];
  int oi = 0;

  /// كلمات انلعبت (ما تنعاد)، والخيارات، والكلمة (-1 = مخفية أو بعد ما انختارت)
  List<int> used = [];
  List<int> opts = [];
  int word = -1;
  String maskStr = '';

  /// count، choose (الرسام يختار)، draw، reveal، final
  String phase = 'count';
  double phaseAt = 0;
  List<List<int>> strokes = [];

  /// النقاط اللي انضافت هالجولة (للكشف)
  List<int> gain = [];

  int get drawer => oi < order.length ? order[oi] : -1;
  double get timeLeft {
    final t = phase == 'draw' ? drawTime : (phase == 'choose' ? chooseTime : 0.0);
    return (t - (time - phaseAt)).clamp(0, t).toDouble();
  }

  int get rounds => order.length;
  List<int> get alive => [for (var p = 0; p < players; p++) if (!out[p]) p];
  int get points => strokes.fold(0, (a, s) => a + (s.length - 2) ~/ 2);

  @override
  bool get over => phase == 'final';
  @override
  int get winner {
    var best = -1, who = -1, ties = 0;
    for (final p in alive) {
      if (score[p] > best) {
        best = score[p];
        who = p;
        ties = 1;
      } else if (score[p] == best) {
        ties++;
      }
    }
    return ties == 1 ? who : -1;
  }

  @override
  List<int> get scores => score;

  void _order() {
    final base = List.generate(players, (i) => i);
    for (var i = base.length - 1; i > 0; i--) {
      final j = rng.nextInt(i + 1);
      final t = base[i];
      base[i] = base[j];
      base[j] = t;
    }
    order = players <= 4 ? [...base, ...base] : base;
    oi = 0;
    phase = 'count';
    phaseAt = time;
  }

  /// الكلمات المسموحة حسب المستوى
  bool _fits(int i) {
    final d = drawBank[i].$1;
    return switch (level) { 0 => d == 0, 1 => d <= 1, _ => d >= 1 };
  }

  void _choose() {
    while (oi < order.length && out[order[oi]]) {
      oi++;
    }
    if (oi >= order.length || alive.length < 2) {
      _final();
      return;
    }
    final pool = [for (var i = 0; i < drawBank.length; i++) if (_fits(i) && !used.contains(i)) i];
    if (pool.length < 3) used = [];
    final p2 = pool.length < 3 ? [for (var i = 0; i < drawBank.length; i++) if (_fits(i)) i] : pool;
    opts = [];
    while (opts.length < 3) {
      final w = p2[rng.nextInt(p2.length)];
      if (!opts.contains(w)) opts.add(w);
    }
    word = -1;
    maskStr = '';
    strokes = [];
    got = List.filled(players, -1);
    gain = List.filled(players, 0);
    phase = 'choose';
    phaseAt = time;
    emit('choose', {'d': drawer});
  }

  void _start(int w) {
    word = w;
    used.add(w);
    phase = 'draw';
    phaseAt = time;
    emit('draw');
  }

  void _reveal() {
    phase = 'reveal';
    phaseAt = time;
    emit('reveal', {'w': word});
  }

  void _final() {
    phase = 'final';
    phaseAt = time;
    emit('win', {'p': winner});
  }

  /// كم حرف يبين: سهل الأول من البداية، متوسط الأول بعد نص الوقت، صعب ولا حرف
  bool get hintOn => level == 0 || (level == 1 && time - phaseAt >= drawTime / 2);

  /// شكل الكلمة للي ما حزرها: «ش _ _ _  _ _»
  String get mask {
    if (word < 0) return maskStr;
    final w = drawBank[word].$2;
    final b = StringBuffer();
    var first = true;
    for (final ch in w.runes.map(String.fromCharCode)) {
      if (ch == ' ') {
        b.write('   ');
        first = true;
        continue;
      }
      if (b.isNotEmpty && !b.toString().endsWith(' ')) b.write(' ');
      b.write(first && hintOn ? ch : '_');
      first = false;
    }
    return b.toString();
  }

  /// تطبيع الحزرة: بدون تشكيل ومسافات و«ال»، والهمزات والتاء المربوطة والياء موحّدة
  static String norm(String s) {
    var t = s.trim().replaceAll(RegExp('[ً-ْـ]'), '');
    t = t.replaceAll(RegExp('[أإآٱ]'), 'ا').replaceAll('ى', 'ي').replaceAll('ة', 'ه').replaceAll('ؤ', 'و').replaceAll('ئ', 'ي');
    t = t.replaceAll('گ', 'ك').replaceAll('چ', 'ج').replaceAll('پ', 'ب').replaceAll('ڤ', 'ف');
    final parts = [for (final p in t.split(RegExp(r'\s+'))) if (p.isNotEmpty) (p.startsWith('ال') && p.length > 3 ? p.substring(2) : p)];
    return parts.join();
  }

  static int _dist(String a, String b) {
    if ((a.length - b.length).abs() > 1) return 9;
    final d = List.generate(a.length + 1, (i) => List.filled(b.length + 1, 0));
    for (var i = 0; i <= a.length; i++) {
      d[i][0] = i;
    }
    for (var j = 0; j <= b.length; j++) {
      d[0][j] = j;
    }
    for (var i = 1; i <= a.length; i++) {
      for (var j = 1; j <= b.length; j++) {
        final c = a[i - 1] == b[j - 1] ? 0 : 1;
        final x = d[i - 1][j] + 1, y = d[i][j - 1] + 1, z = d[i - 1][j - 1] + c;
        d[i][j] = x < y ? (x < z ? x : z) : (y < z ? y : z);
      }
    }
    return d[a.length][b.length];
  }

  int get guessedCount => got.where((g) => g >= 0).length;

  bool get _allGot {
    for (final p in alive) {
      if (p != drawer && got[p] < 0) return false;
    }
    return true;
  }

  List<int> _pts(List v) => [for (final x in v) if (x is int) x.clamp(0, 1000).toInt()];

  @override
  void input(int player, Map<String, dynamic> d) {
    if (player < 0 || player >= players || out[player]) return;
    switch (d['a']) {
      case 'pick':
        final i = d['i'];
        if (phase == 'choose' && player == drawer && i is int && i >= 0 && i < opts.length) _start(opts[i]);
      case 'pen':
        // خط جديد: [لون، سمك، x، y، ...]
        if (phase != 'draw' || player != drawer || d['s'] is! List) return;
        final s = _pts(d['s'] as List);
        if (s.length < 4 || points >= maxPoints || strokes.length >= 300) return;
        s[0] = s[0].clamp(0, 7);
        s[1] = s[1].clamp(0, 2);
        if (s.length.isOdd) s.removeLast();
        strokes.add(s.take(2 + 2 * 60).toList());
      case 'more':
        // نكمل آخر خط
        if (phase != 'draw' || player != drawer || strokes.isEmpty || d['p'] is! List) return;
        final p = _pts(d['p'] as List);
        if (p.length.isOdd) p.removeLast();
        final room = (maxPoints - points) * 2;
        if (room <= 0) return;
        strokes.last.addAll(p.take(room < 120 ? room : 120));
      case 'undo':
        if (phase == 'draw' && player == drawer && strokes.isNotEmpty) strokes.removeLast();
      case 'clear':
        if (phase == 'draw' && player == drawer) strokes = [];
      case 'guess':
        if (phase != 'draw' || player == drawer || got[player] >= 0 || word < 0) return;
        final t = d['t'];
        if (t is! String || t.length > 40) return;
        final g = norm(t), w = norm(drawBank[word].$2);
        if (g.isEmpty) return;
        if (g == w) {
          final rank = guessedCount;
          got[player] = rank;
          final pts = (10 - rank * 2) < 3 ? 3 : 10 - rank * 2;
          score[player] += pts;
          gain[player] += pts;
          score[drawer] += 2;
          gain[drawer] += 2;
          emit('got', {'p': player, 'r': rank});
          if (_allGot) _reveal();
        } else {
          emit(w.length >= 3 && _dist(g, w) <= 1 ? 'close' : 'miss', {'p': player});
        }
    }
  }

  @override
  void step(double dt) {
    switch (phase) {
      case 'count':
        if (time - phaseAt >= countdown) _choose();
      case 'choose':
        if (time - phaseAt >= chooseTime) _start(opts[rng.nextInt(opts.length)]);
      case 'draw':
        if (time - phaseAt >= drawTime) _reveal();
      case 'reveal':
        if (time - phaseAt >= revealTime) {
          oi++;
          _choose();
        }
    }
  }

  @override
  void forfeit(int player) {
    if (player < 0 || player >= players || out[player]) return;
    out[player] = true;
    emit('left', {'p': player});
    if (phase == 'final') return;
    if (alive.length < 2) {
      _final();
    } else if (player == drawer && (phase == 'choose' || phase == 'draw')) {
      word >= 0 ? _reveal() : _choose_skip();
    } else if (phase == 'draw' && _allGot) {
      _reveal();
    }
  }

  // ignore: non_constant_identifier_names
  void _choose_skip() {
    oi++;
    _choose();
  }

  @override
  void again() {
    score = List.filled(players, 0);
    strokes = [];
    word = -1;
    _order();
    emit('again');
  }

  /// الكلمة تبين للرسام واللي حزرها وبالكشف. الخيارات للرسام بس.
  @override
  Map<String, dynamic> viewFor(int player) {
    final j = toJson();
    final open = phase == 'reveal' || phase == 'final' || player == drawer || (player >= 0 && player < players && got[player] >= 0);
    if (!open) {
      j['w'] = -1;
      j['mask'] = mask;
    }
    if (player != drawer) j['opts'] = const [];
    j['used'] = const [];
    j['rng'] = 0;
    return j;
  }

  @override
  Map<String, dynamic> save() => {
        'lv': level,
        'out': out,
        'sc': score,
        'got': got,
        'ord': order,
        'oi': oi,
        'used': used,
        'opts': opts,
        'w': word,
        'mask': maskStr,
        'ph': phase,
        'pat': phaseAt,
        'strokes': strokes,
        'gain': gain,
      };
}
