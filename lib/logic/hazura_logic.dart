import 'game_model.dart';
import 'hazura_bank.dart';

/// قواعد «حزورة الكلمة»: فريقين (اللاعب p بالفريق p % 2)، 4-8 لاعبين، كل واحد بتلفونه.
///
/// - كل دور: واحد من الفريق (بالدور) «الواصف» يشوف كلمة ويوصفها لفريقه **بالصوت** بدون ما يذكرها.
///   فريقه يحزرون بصوتهم، والواصف يضغط «صح» (+1) أو «تخطي». وقت الدور حسب المستوى.
/// - الفريق الثاني يشوف نفس الكلمة والكلمات الممنوعة، وإذا الواصف قال وحدة منها يضغطون «مخالفة»: تنلغى الكلمة.
/// - كل فريق ياخذ أدوار بعدد أكبر فريق (أقل شي 2)، حتى كل لاعب يوصف مرة على الأقل. الأكثر نقاط يفوز.
/// - السر: فريق الواصف (غيره) ما يشوف الكلمة ([viewFor]).
/// المستويات: سهل 90 ثانية بدون كلمات ممنوعة، متوسط 60 ثانية ويا ممنوعة ومخالفة،
/// صعب 45 ثانية، المخالفة تنقص نقطة، والتخطي 3 مرات بالدور بس.
class HazuraModel extends GameModel {
  HazuraModel({required super.players, required super.crazy, required super.seed, int level = 1})
      : level = level.clamp(0, 2),
        out = List.filled(players, false) {
    _deck();
    start = rng.nextInt(2);
    phase = 'count';
    phaseAt = 0;
  }

  HazuraModel.restore(super.j)
      : level = (j['lv'] as int?) ?? 1,
        out = [for (final v in j['out'] as List) v == true],
        deck = [for (final v in j['deck'] as List) v as int],
        di = j['di'] as int,
        turn = j['turn'] as int,
        start = j['st'] as int,
        rot = [for (final v in j['rot'] as List) v as int],
        describer = j['desc'] as int,
        phase = j['ph'] as String,
        phaseAt = (j['pat'] as num).toDouble(),
        teamScore = [for (final v in j['ts'] as List) v as int],
        log = [for (final v in j['log'] as List) v as int],
        skips = j['sk'] as int,
        winTeam = j['win'] as int,
        super.restore();

  final int level;

  double get turnTime => const [90.0, 60.0, 45.0][level];
  bool get forbidden => level >= 1;
  int get maxSkips => level == 2 ? 3 : 999;
  static const countdown = 2.6;
  static const readyTime = 12.0;
  static const summaryTime = 6.0;

  @override
  String get id => 'hazura';
  @override
  int get tickHz => 4;
  @override
  bool get teams => true;
  @override
  bool get secret => true;

  List<bool> out;

  /// ترتيب الكلمات (أرقام بالبنك) والكلمة الحالية
  List<int> deck = [];
  int di = 0;

  /// رقم الدور (من 0)، والفريق اللي بدأ
  int turn = 0, start = 0;
  List<int> rot = [0, 0];
  int describer = -1;

  /// count = عدّ البداية، ready = الواصف يستعد، play = يوصف، sum = ملخص الدور، final = النهاية
  String phase = 'count';
  double phaseAt = 0;
  List<int> teamScore = [0, 0];

  /// كلمات هذا الدور: أزواج (رقم الكلمة، النتيجة: 1 صح، 0 تخطي، -1 مخالفة)
  List<int> log = [];
  int skips = 0;
  int winTeam = -1;

  static int teamOf(int p) => p % 2;
  int get team => (start + turn) % 2;
  int get totalTurns => 2 * _turnsPer;
  int get _turnsPer {
    final big = (players + 1) ~/ 2;
    return big < 2 ? 2 : big;
  }

  double get timeLeft => phase == 'play'
      ? (turnTime - (time - phaseAt)).clamp(0, turnTime).toDouble()
      : phase == 'ready'
          ? (readyTime - (time - phaseAt)).clamp(0, readyTime).toDouble()
          : 0;

  /// الكلمة الحالية (-1 = مخفية عنك)
  int get word => di >= 0 && di < deck.length ? deck[di] : -1;
  (int, String, List<String>) get current => hazuraBank[word];

  List<int> members(int t) => [
        for (var p = t; p < players; p += 2)
          if (!out[p]) p,
      ];

  /// يشوف الكلمة؟ الواصف والفريق الثاني (يراقبون الممنوعة)، والمتفرجين
  bool sees(int p) => p < 0 || p >= players || p == describer || teamOf(p) != team;

  @override
  bool get over => phase == 'final';
  @override
  int get winner => winTeam;
  @override
  List<int> get winners => winTeam < 0 ? const [] : [for (var p = winTeam; p < players; p += 2) p];
  @override
  List<int> get scores => teamScore;

  int get correctThisTurn {
    var n = 0;
    for (var i = 1; i < log.length; i += 2) {
      if (log[i] == 1) n++;
    }
    return n;
  }

  void _deck() {
    deck = List.generate(hazuraBank.length, (i) => i);
    for (var i = deck.length - 1; i > 0; i--) {
      final j = rng.nextInt(i + 1);
      final t = deck[i];
      deck[i] = deck[j];
      deck[j] = t;
    }
    di = 0;
  }

  void _nextWord() {
    di++;
    if (di >= deck.length) _deck();
  }

  void _beginTurn() {
    final ms = members(team);
    if (ms.isEmpty) {
      _finish();
      return;
    }
    describer = ms[rot[team] % ms.length];
    rot[team]++;
    log = [];
    skips = 0;
    phase = 'ready';
    phaseAt = time;
    emit('ready', {'d': describer});
  }

  void _play() {
    phase = 'play';
    phaseAt = time;
    emit('go');
  }

  void _endTurn() {
    phase = 'sum';
    phaseAt = time;
    _nextWord(); // الكلمة اللي ما انحزرت ما تنعاد
    emit('time');
  }

  void _finish() {
    phase = 'final';
    phaseAt = time;
    winTeam = teamScore[0] == teamScore[1] ? -1 : (teamScore[0] > teamScore[1] ? 0 : 1);
    describer = -1;
    emit('win', {'team': winTeam});
  }

  void _mark(int r) {
    log.addAll([word, r]);
    _nextWord();
  }

  @override
  void input(int player, Map<String, dynamic> d) {
    if (player < 0 || player >= players || out[player]) return;
    switch (d['a']) {
      case 'go':
        if (phase == 'ready' && player == describer) _play();
      case 'ok':
        if (phase != 'play' || player != describer) return;
        teamScore[team]++;
        _mark(1);
        emit('ok');
      case 'skip':
        if (phase != 'play' || player != describer || skips >= maxSkips) return;
        skips++;
        _mark(0);
        emit('skip');
      case 'foul':
        if (phase != 'play' || !forbidden || teamOf(player) == team) return;
        // مخالفة وحدة لكل كلمة (الكلمة تتبدل فوراً)
        if (d['w'] is int && d['w'] != word) return;
        if (level == 2 && teamScore[team] > 0) teamScore[team]--;
        _mark(-1);
        emit('foul', {'p': player});
    }
  }

  @override
  void step(double dt) {
    switch (phase) {
      case 'count':
        if (time - phaseAt >= countdown) _beginTurn();
      case 'ready':
        if (time - phaseAt >= readyTime) _play();
      case 'play':
        if (time - phaseAt >= turnTime) _endTurn();
      case 'sum':
        if (time - phaseAt >= summaryTime) {
          turn++;
          if (turn >= totalTurns) {
            _finish();
          } else {
            _beginTurn();
          }
        }
    }
  }

  @override
  void forfeit(int player) {
    if (player < 0 || player >= players || out[player]) return;
    out[player] = true;
    emit('left', {'p': player});
    if (phase == 'final') return;
    for (final t in [0, 1]) {
      if (members(t).isEmpty) {
        teamScore[1 - t] = teamScore[1 - t] < teamScore[t] + 1 ? teamScore[t] + 1 : teamScore[1 - t];
        winTeam = 1 - t;
        phase = 'final';
        describer = -1;
        emit('win', {'team': winTeam});
        return;
      }
    }
    if (player == describer && (phase == 'ready' || phase == 'play')) {
      // الواصف طلع: الدور يخلص بما عنده
      _endTurn();
    }
  }

  @override
  void again() {
    teamScore = [0, 0];
    winTeam = -1;
    turn = 0;
    rot = [0, 0];
    log = [];
    start = 1 - start;
    _nextWord();
    phase = 'count';
    phaseAt = time;
    emit('again');
  }

  /// فريق الواصف ما يشوف الكلمة (إلا بالملخص والنهاية)
  @override
  Map<String, dynamic> viewFor(int player) {
    final j = toJson();
    final hide = (phase == 'ready' || phase == 'play') && !sees(player);
    // بس الكلمة الحالية تنرسل (والجاية مخفية عن الكل حتى ما تنعرف قبل وقتها)
    j['deck'] = [for (var i = 0; i < deck.length; i++) i == di && !hide ? deck[i] : -1];
    j['rng'] = 0;
    return j;
  }

  @override
  Map<String, dynamic> save() => {
        'lv': level,
        'out': out,
        'deck': deck,
        'di': di,
        'turn': turn,
        'st': start,
        'rot': rot,
        'desc': describer,
        'ph': phase,
        'pat': phaseAt,
        'ts': teamScore,
        'log': log,
        'sk': skips,
        'win': winTeam,
      };
}
