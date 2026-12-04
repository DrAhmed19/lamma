import 'game_model.dart';

/// قواعد «ذاكرة الصور»: 2-4 لاعبين بالدور. كروت مقلوبة، كل دور تقلب كارتين:
/// إذا نفس الصورة تبقى مكشوفة وتاخذ نقطة وتلعب مرة ثانية، وإلا تنقلب بعد لحظة والدور للي بعدك.
/// الأكثر أزواج بالنهاية يفوز. الصور ([kinds]) رسومات بالكود: 8 أشكال × 4 ألوان.
/// المستويات: سهل 4×4 (8 أزواج)، متوسط 6×6 (18)، صعب 8×8 (32 زوج).
/// أونلاين: وجوه الكروت المقلوبة مخفية ([viewFor]) حتى ما أحد يغش من الحالة.
class MemoryModel extends GameModel {
  MemoryModel({required super.players, required super.crazy, required super.seed, int level = 0})
      : level = level.clamp(0, 2),
        score = List.filled(players, 0),
        out = List.filled(players, false) {
    _deal();
  }

  MemoryModel.restore(super.j)
      : level = (j['lv'] as int?) ?? 0,
        score = [for (final v in j['sc'] as List) v as int],
        out = [for (final v in j['out'] as List) v == true],
        cards = [for (final v in j['cards'] as List) v as int],
        found = [for (final v in j['found'] as List) v as int],
        open = [for (final v in j['open'] as List) v as int],
        seen = [for (final v in j['seen'] as List) v as int],
        turn = j['turn'] as int,
        phase = j['ph'] as String,
        phaseAt = (j['pat'] as num).toDouble(),
        super.restore();

  final int level;
  int get side => const [4, 6, 8][level];
  int get pairs => side * side ~/ 2;

  static const kinds = 32;
  static const peekTime = 1.3;
  static const turnTime = 20.0;

  @override
  String get id => 'memory';
  @override
  int get tickHz => 4;
  @override
  bool get buffered => false;
  @override
  bool get secret => true;

  List<int> score;
  List<bool> out;

  /// صورة كل كارت (0..31)، ومنو لگى الزوج (-1 = بعده)
  List<int> cards = [];
  List<int> found = [];

  /// الكروت المقلوبة هسة (0-2)
  List<int> open = [];

  /// آخر مرة انكشف كل كارت (رقم التكّة، -1 = ما انكشف) حتى الكمبيوتر "يتذكر"
  List<int> seen = [];
  int turn = 0;

  /// play = يختار، peek = كارتين مكشوفات ما تطابقن (ينتظرن ينقلبن)، over
  String phase = 'play';
  double phaseAt = 0;

  double get timeLeft => phase == 'play' ? (turnTime - (time - phaseAt)).clamp(0, turnTime).toDouble() : 0;
  int get left => found.where((f) => f < 0).length ~/ 2;

  @override
  bool get over => phase == 'over';
  @override
  int get winner {
    var best = -1, who = -1, ties = 0;
    for (var p = 0; p < players; p++) {
      if (out[p]) continue;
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

  void _deal() {
    // نختار صور عشوائية، كل وحدة مرتين، ونخلط
    final kindsList = List.generate(kinds, (i) => i);
    for (var i = kindsList.length - 1; i > 0; i--) {
      final j = rng.nextInt(i + 1);
      final t = kindsList[i];
      kindsList[i] = kindsList[j];
      kindsList[j] = t;
    }
    final c = <int>[];
    for (var i = 0; i < pairs; i++) {
      c.addAll([kindsList[i], kindsList[i]]);
    }
    for (var i = c.length - 1; i > 0; i--) {
      final j = rng.nextInt(i + 1);
      final t = c[i];
      c[i] = c[j];
      c[j] = t;
    }
    cards = c;
    found = List.filled(c.length, -1);
    seen = List.filled(c.length, -1);
    open = [];
    phase = 'play';
    phaseAt = time;
  }

  void _next() {
    open = [];
    for (var k = 1; k <= players; k++) {
      final p = (turn + k) % players;
      if (!out[p]) {
        turn = p;
        break;
      }
    }
    phase = 'play';
    phaseAt = time;
    emit('turn', {'p': turn});
  }

  void _flip(int i) {
    open.add(i);
    seen[i] = tick;
    emit('flip', {'i': i});
    if (open.length < 2) return;
    final a = open[0], b = open[1];
    if (cards[a] == cards[b]) {
      found[a] = turn;
      found[b] = turn;
      score[turn]++;
      open = [];
      emit('pair', {'p': turn, 'k': cards[a]});
      if (left == 0) {
        phase = 'over';
        emit('win', {'p': winner});
        return;
      }
      phaseAt = time; // يلعب مرة ثانية ووقته يرجع
    } else {
      phase = 'peek';
      phaseAt = time;
      emit('miss');
    }
  }

  bool canFlip(int i) => phase == 'play' && i >= 0 && i < cards.length && found[i] < 0 && !open.contains(i);

  @override
  void input(int player, Map<String, dynamic> d) {
    if (d['a'] != 'flip' || player != turn || out[player]) return;
    final i = d['i'];
    if (i is int && canFlip(i)) _flip(i);
  }

  @override
  void step(double dt) {
    if (phase == 'peek' && time - phaseAt >= peekTime) {
      _next();
    } else if (phase == 'play' && time - phaseAt >= turnTime) {
      // نام على دوره: نقلب عنه عشوائي
      final free = [for (var i = 0; i < cards.length; i++) if (canFlip(i)) i];
      if (free.isNotEmpty) {
        emit('auto');
        _flip(free[rng.nextInt(free.length)]);
        if (phase == 'play' && open.length == 1 && free.length > 1) {
          final f2 = [for (var i = 0; i < cards.length; i++) if (canFlip(i)) i];
          _flip(f2[rng.nextInt(f2.length)]);
        }
      }
    }
  }

  @override
  void forfeit(int player) {
    if (player < 0 || player >= players || out[player] || over) return;
    out[player] = true;
    emit('left', {'p': player});
    final alive = [for (var p = 0; p < players; p++) if (!out[p]) p];
    if (alive.length < 2) {
      phase = 'over';
      emit('win', {'p': winner});
      return;
    }
    if (player == turn) _next();
  }

  @override
  void again() {
    score = List.filled(players, 0);
    _deal();
    turn = (turn + 1) % players;
    while (out[turn]) {
      turn = (turn + 1) % players;
    }
    emit('again');
  }

  /// الكروت المقلوبة وجهها مخفي (-1)
  @override
  Map<String, dynamic> viewFor(int player) {
    final j = toJson();
    j['cards'] = [for (var i = 0; i < cards.length; i++) found[i] >= 0 || open.contains(i) || over ? cards[i] : -1];
    j['rng'] = 0;
    return j;
  }

  @override
  Map<String, dynamic> save() => {
        'lv': level,
        'sc': score,
        'out': out,
        'cards': cards,
        'found': found,
        'open': open,
        'seen': seen,
        'turn': turn,
        'ph': phase,
        'pat': phaseAt,
      };
}

/// عقل الكمبيوتر بالذاكرة: يتذكر الكروت اللي انكشفت، بس الضعيف ينسى أكثر.
/// كل كارت إله "حظ تذكّر" ثابت (حسب رقمه ومتى انكشف) حتى ما يتغير قراره كل إطار.
class MemoryBot {
  static Map<String, dynamic>? move(MemoryModel m, int p, int level) {
    if (m.over || m.phase != 'play' || m.turn != p) return null;
    final lv = level.clamp(0, 2);
    final keep = const [0.35, 0.65, 0.92][lv];
    bool remembers(int i) {
      if (m.seen[i] < 0) return false;
      final age = (m.tick - m.seen[i]) / 4 / 60; // بالدقايق
      final h = ((i * 7919 + m.seen[i] * 104729 + p * 31) & 0x7fffffff) % 1000 / 1000;
      return h < keep - age * 0.3 * (2 - lv);
    }

    final known = <int, List<int>>{};
    for (var i = 0; i < m.cards.length; i++) {
      if (m.found[i] >= 0 || !remembers(i) || m.open.contains(i)) continue;
      known.putIfAbsent(m.cards[i], () => []).add(i);
    }
    if (m.open.length == 1) {
      final a = m.open[0];
      final mate = known[m.cards[a]]?.where((i) => i != a).firstOrNull;
      if (mate != null) return {'a': 'flip', 'i': mate};
    } else {
      for (final e in known.entries) {
        if (e.value.length >= 2) return {'a': 'flip', 'i': e.value[0]};
      }
    }
    // ما يعرف: كارت ما انكشف أبد أول، وإلا أي واحد
    final fresh = [for (var i = 0; i < m.cards.length; i++) if (m.canFlip(i) && m.seen[i] < 0) i];
    final any = [for (var i = 0; i < m.cards.length; i++) if (m.canFlip(i)) i];
    final pool = fresh.isNotEmpty ? fresh : any;
    if (pool.isEmpty) return null;
    final pick = pool[((m.tick * 31 + p * 17 + m.open.length * 7) & 0x7fffffff) % pool.length];
    return {'a': 'flip', 'i': pick};
  }
}
