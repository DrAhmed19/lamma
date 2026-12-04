// غرفة على نفس الشبكة (بدون إنترنت): نفس منطق سيرفر الإنترنت (server/src/index.js)
// بس تشتغل داخل تطبيق صاحب الغرفة. نفس الرسائل بالضبط، فالتطبيقات والويب يتصلون بيها
// مثل ما يتصلون بالسيرفر. أي تغيير بواحد لازم ينعمل بالثاني.
// (اللعب السريع ويا الغرباء بس بالإنترنت، مو هنا.)
//
// Dart صافي (بدون dart:io) حتى الاتصالات تنربط من برّه (lan_io.dart).

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import '../logic/game_model.dart';
import '../logic/models.dart';
import '../logic/name_filter.dart';

/// اتصال لاعب واحد
abstract class LanPeer {
  int seat = -1;
  void send(String data);
  void close(int code, String reason);
}

class _Player {
  _Player(this.name, this.token, this.avatar, {this.bot = false});
  String name, avatar;
  final String token;

  /// الأشكال المختارة {لعبة: 1-3} (نفس cleanSkins بالسيرفر)
  Map<String, int> skins = const {};

  /// كمبيوتر (يلعبه صاحب الغرفة بنفسه، "موجود" دائماً)
  final bool bot;
}

/// أكثر عدد لاعبين لكل لعبة (نفس GAME_MAX بالسيرفر)
const gameMax = {'xo': 2, 'connect4': 2, 'tug': 2, 'hockey': 2, 'pigeon': 4, 'reaction': 4, 'quiz': 4, 'muhaibes': 8, 'domino': 4, 'whois': 8, 'spy': 8, 'hazura': 8, 'draw': 8, 'soccer': 4, 'memory': 4, 'math': 8, 'ship': 4};

/// أقل عدد لاعبين (نفس GAME_MIN، الباقي 2)
const gameMin = {'muhaibes': 4, 'whois': 3, 'spy': 3, 'hazura': 4, 'draw': 3};
/// ألعاب تنلعب بأعداد معينة بس (نفس GAME_COUNTS)
const gameCounts = {
  'domino': [2, 4],
  'soccer': [2, 4],
};
bool gameFits(String g, int n) =>
    (gameMax[g] ?? 0) >= n && (gameMin[g] ?? 2) <= n && (gameCounts[g]?.contains(n) ?? true);
const _emojis = 12;

/// الأشكال المختارة: {لعبة: رقم 1-3} بس (نفس cleanSkins بالسيرفر)
Map<String, int> cleanSkins(Object? x) {
  final out = <String, int>{};
  if (x is! Map) return out;
  for (final e in x.entries.take(12)) {
    final k = '${e.key}', v = e.value;
    if (RegExp(r'^[a-z0-9]{1,12}$').hasMatch(k) && v is int && v >= 1 && v <= 3) out[k] = v;
  }
  return out;
}

/// بطولة العائلة: كل واحد يلعب ويا اللي جنبه بالدائرة (n مباراة، كل لاعب مباراتين ضد خصمين مختلفين).
/// الزوجية أول ثم الفردية. (نفسها بـ server/src/index.js)
List<List<int>> familyPairs(List<int> seats) {
  final n = seats.length;
  return [
    for (final start in [0, 1])
      for (var i = start; i < n; i += 2) [seats[i], seats[(i + 1) % n]],
  ];
}

class LanRoom {
  LanRoom(this.code) {
    _house = Timer.periodic(const Duration(milliseconds: 500), (_) => _alarm());
  }

  final String code;
  static const maxPlayers = 8; // العائلة 8

  /// أكثر عدد لاعبين بالغرفة (صاحب الغرفة يحدده)
  int cap = maxPlayers;
  static const forfeitMs = 45 * 1000;
  static const hostGraceMs = 20 * 1000;
  static const lobbyDropMs = 3 * 60 * 1000;
  static const endDelayMs = 4000;

  /// بطولة العائلة: المباراة الجاية تبدي وحدها بعد النتيجة
  static const familyNextMs = 12000;

  int host = -1;
  String? game;
  bool crazy = false;

  /// المستوى (سهل 0، متوسط 1، صعب 2) للألعاب اللي بيها مستويات
  int level = 1;
  bool started = false;
  int round = 0;
  List<int> seats = [];
  List<int> out = [];
  final offlineSince = <int, int>{};
  final gone = <int, int>{};
  final banned = <String>[];
  int endAt = 0;
  final players = <int, _Player>{};
  final peers = <LanPeer>[];

  /// البطولة: {games, idx, pts, scored, done}
  Map<String, dynamic>? tour;

  GameModel? g;
  Timer? _tick, _house;
  bool _overSeen = false;
  final _lastEmo = <int, int>{};
  final _rnd = math.Random();

  int get _now => DateTime.now().millisecondsSinceEpoch;
  int get playerCount => players.length;

  void dispose() {
    _house?.cancel();
    _stopLoop();
    for (final p in List.of(peers)) {
      try {
        p.close(1001, 'bye');
      } catch (_) {}
    }
    peers.clear();
  }

  // ------------------------------------------------------------ أدوات

  Set<int> _online() => {
        for (final p in peers)
          if (p.seat >= 0) p.seat,
        for (final e in players.entries)
          if (e.value.bot) e.key,
      };

  bool _isBot(int seat) => players[seat]?.bot ?? false;

  // ------------------------------------------------------------ الكمبيوتر

  /// أرقام الكمبيوترات باللعبة، ومتى يلعب كل واحد
  List<int> _matchBots = [];
  final _botAt = <int, int>{};

  void _prepBots() {
    _matchBots = [for (var i = 0; i < seats.length; i++) if (_isBot(seats[i])) i];
    _botAt.clear();
  }

  /// يفكّر شوية وبعدين يلعب (نفس botTick بالسيرفر). true = لعب شي.
  bool _botTick() {
    final game = g;
    if (game == null || _matchBots.isEmpty || game.over) return false;
    var acted = false;
    for (final p in _matchBots) {
      final mv = botMove(game, p, level, _rnd);
      if (mv == null) {
        _botAt.remove(p);
        continue;
      }
      final at = _botAt[p];
      if (at == null) {
        final a = mv['a'];
        final hw = mv['w'];
        final wait = hw is num
            ? hw.toInt()
            : a == 'next'
            ? 400
            : a == 'draw'
                ? 450
                : (level == 2 ? 700 : 1000) + _rnd.nextInt(800);
        _botAt[p] = _now + wait;
        continue;
      }
      if (_now >= at) {
        _botAt.remove(p);
        game.input(p, mv);
        acted = true;
      }
    }
    return acted;
  }

  void _send(LanPeer p, Object m) {
    try {
      p.send(m is String ? m : jsonEncode(m));
    } catch (_) {}
  }

  void _broadcast(Object m) {
    final s = m is String ? m : jsonEncode(m);
    for (final p in List.of(peers)) {
      if (p.seat >= 0) _send(p, s);
    }
  }

  void _notice(String m, int seat) =>
      _broadcast({'t': 'notice', 'm': m, 'seat': seat, 'name': players[seat]?.name ?? 'لاعب'});

  Map<String, dynamic> _roomState() {
    final on = _online();
    final list = players.entries
        .map((e) => {'seat': e.key, 'name': e.value.name, 'avatar': e.value.avatar, 'on': on.contains(e.key), 'bot': e.value.bot, 'skins': e.value.skins})
        .toList()
      ..sort((a, b) => (a['seat'] as int).compareTo(b['seat'] as int));
    return {
      't': 'room',
      'code': code,
      'host': host,
      'game': game,
      'crazy': crazy,
      'level': level,
      'public': false,
      'cap': cap,
      'started': started,
      'round': round,
      'seats': seats,
      'out': out,
      'ending': endAt != 0,
      'autoIn': 0,
      'tour': tour == null
          ? null
          : {...tour!, 'pts': {for (final e in (tour!['pts'] as Map<int, int>).entries) '${e.key}': e.value}},
      'players': list,
    };
  }

  void _sendRoom() => _broadcast(_roomState());

  bool _fixHost({bool force = false}) {
    final on = _online();
    final exists = players.containsKey(host);
    final away = gone[host];
    final keep = exists && !force && (on.contains(host) || (away != null && _now - away < hostGraceMs));
    if (keep) return false;
    final candidates = on.where((s) => players.containsKey(s) && !_isBot(s) && s != host).toList()..sort();
    final next = candidates.isNotEmpty ? candidates.first : (exists && on.contains(host) ? host : -1);
    if (next == host) return false;
    if (next < 0 && exists) return false;
    host = next;
    if (next >= 0) _notice('host', next);
    return true;
  }

  int _playerOf(int seat) => seats.indexOf(seat);

  // ------------------------------------------------------------ اللعبة

  /// [player]: لألعاب بيها معلومات مخفية كل لاعب ياخذ نسخته (-1 = متفرج)
  String _stateMsg(List<Map<String, dynamic>> ev, [int player = -1]) =>
      jsonEncode({'t': 'state', 's': g!.secret ? g!.viewFor(player) : g!.toJson(), 'ev': ev});

  /// يدز الحالة للكل. إذا اللعبة بيها أسرار: كل واحد نسخته
  void _sendState() {
    final game = g;
    if (game == null) return;
    final ev = game.drainEvents();
    if (!game.secret) return _broadcast(_stateMsg(ev));
    for (final p in List.of(peers)) {
      if (p.seat >= 0) _send(p, _stateMsg(ev, seats.indexOf(p.seat)));
    }
  }

  void _flush() => _sendState();

  void _startLoop() {
    // اللعبة خلصت: ماكو شي يتحرك (مثل السيرفر)
    if (_tick != null || g == null || g!.over) return;
    final hz = g!.tickHz;
    if (hz <= 0) return;
    final dt = 1 / hz;
    final watch = Stopwatch()..start();
    var last = 0;
    var acc = 0.0;
    _tick = Timer.periodic(Duration(microseconds: (1e6 / hz).round()), (_) {
      final game = g;
      if (game == null) return _stopLoop();
      final now = watch.elapsedMilliseconds;
      acc += math.min(0.25, (now - last) / 1000);
      last = now;
      var steps = 0;
      while (acc >= dt && steps < 8) {
        game.advance(dt);
        acc -= dt;
        steps++;
      }
      if (_botTick()) steps++;
      if (steps > 0) _sendState();
      _watchOver();
      // خلصت: الحلقة توگف («مرة ثانية» ترجع تشغّلها)
      if (game.over) _stopLoop();
    });
  }

  void _stopLoop() {
    _tick?.cancel();
    _tick = null;
  }

  void _syncLoop() {
    if (!started || g == null) return _stopLoop();
    final on = _online();
    // لازم شخص حقيقي واحد على الأقل (الكمبيوتر ما يلعب وحده)
    // بطولة العائلة: يكفي واحد حقيقي بالغرفة يتفرج (حتى كمبيوتر ضد كمبيوتر يكمل)
    final anyone = _family
        ? on.any((s) => players.containsKey(s) && !_isBot(s))
        : seats.any((s) => on.contains(s) && !out.contains(s) && !_isBot(s));
    if (anyone && endAt == 0) {
      _startLoop();
    } else {
      _stopLoop();
    }
  }

  void _watchOver() {
    final over = g?.over ?? false;
    if (over && !_overSeen) {
      _overSeen = true;
      if (_scoreTour()) {
        // بطولة العائلة: المباراة الجاية تبدي وحدها (أو ينضغط «التالي» قبلها)
        if (_family && started && endAt == 0) {
          endAt = _now + familyNextMs;
          _stopLoop();
        }
        _sendRoom();
      }
    } else if (!over) {
      _overSeen = false;
    }
  }

  /// نقاط البطولة لهالجولة (مرة وحدة)
  bool _scoreTour() {
    final t = tour;
    if (t == null || t['done'] == true || g == null || !g!.over || t['scored'] == round) return false;
    final pts = t['pts'] as Map<int, int>;
    // ألعاب الفرق: كل الفريق الفائز ياخذ النقاط
    final ws = g!.winners.where((w) => w >= 0 && w < seats.length).toList();
    if (ws.isNotEmpty) {
      for (final w in ws) {
        pts[seats[w]] = (pts[seats[w]] ?? 0) + 3;
      }
    } else {
      for (final s in seats) {
        if (!out.contains(s)) pts[s] = (pts[s] ?? 0) + 1;
      }
    }
    t['scored'] = round;
    if ((t['idx'] as int) >= (t['games'] as List).length - 1) t['done'] = true;
    return true;
  }

  /// بطولة العائلة شغالة؟ (أزواج يلعبون بالدور)
  bool get _family => tour?['pairs'] != null;

  /// المباراة الجاية اللي لاعبيها بعدهم بالغرفة (اللي طلع يخسر وخصمه ياخذ 3)
  List<int>? _familyNext() {
    final t = tour!;
    final games = t['games'] as List;
    final pairs = t['pairs'] as List;
    final pts = t['pts'] as Map<int, int>;
    while ((t['idx'] as int) < games.length) {
      final pair = [for (final x in pairs[t['idx'] as int] as List) x as int];
      final here = pair.where(players.containsKey).toList();
      if (here.length == 2) {
        game = games[t['idx'] as int] as String;
        return pair;
      }
      for (final x in here) {
        pts[x] = (pts[x] ?? 0) + 3;
      }
      t['idx'] = (t['idx'] as int) + 1;
    }
    t['idx'] = games.length - 1;
    t['done'] = true;
    return null;
  }

  /// نروح للمباراة الجاية، أو نرجع للغرفة ويا الترتيب إذا خلصت
  void _familyAdvance() {
    final t = tour!;
    _scoreTour();
    if (t['done'] != true) {
      t['idx'] = (t['idx'] as int) + 1;
      final pair = _familyNext();
      if (pair != null) {
        _newMatch(pair);
        _afterChange();
        return;
      }
    }
    _endMatch();
  }

  void _newMatch(List<int> s) {
    started = true;
    round += 1;
    seats = s;
    out = [];
    offlineSince.clear();
    endAt = 0;
    _stopLoop();
    _overSeen = false;
    g = createModel(game!, players: s.length, crazy: crazy, seed: _rnd.nextInt(1 << 31), level: level);
    _prepBots();
  }

  void _afterChange() {
    _sendRoom();
    _flush();
    _syncLoop();
  }

  void _playerGone(int seat, bool forever) {
    final p = _playerOf(seat);
    if (!started || p < 0 || out.contains(seat) || g == null) return;
    if (forever) {
      out.add(seat);
      offlineSince.remove(seat);
      g!.forfeit(p);
      _scoreTour();
    } else {
      offlineSince[seat] = _now;
      g!.connection(p, false);
    }
    _flush();
  }

  void _checkMatch() {
    if (!started || endAt != 0) return;
    final left = seats.where((s) => !out.contains(s) && players.containsKey(s));
    if (left.length < 2 || (tour?['pairs'] == null && !left.any((s) => !_isBot(s)))) {
      endAt = _now + endDelayMs;
      _stopLoop();
    }
  }

  void _endMatch() {
    started = false;
    out = [];
    offlineSince.clear();
    endAt = 0;
    _stopLoop();
    g = null;
    _fixHost();
    _sendRoom();
  }

  void _removePlayer(int seat, {bool kicked = false}) {
    final pl = players[seat];
    if (pl == null) return;
    if (pl.bot) {
      // الكمبيوتر: ينشال بدون منع
      if (started && _playerOf(seat) >= 0) _playerGone(seat, true);
      players.remove(seat);
      _checkMatch();
      return;
    }
    if (started && _playerOf(seat) >= 0) _playerGone(seat, true);
    _notice(kicked ? 'kicked' : 'left', seat);
    if (kicked) {
      banned.add(pl.token);
      for (final p in List.of(peers)) {
        if (p.seat == seat) {
          _send(p, {'t': 'err', 'm': 'kicked'});
          p.seat = -1;
          try {
            p.close(4003, 'kicked');
          } catch (_) {}
        }
      }
    }
    players.remove(seat);
    gone.remove(seat);
    offlineSince.remove(seat);
    if (host == seat) _fixHost(force: true);
    _checkMatch();
  }

  List<int> _onlineSeats() => _online().where(players.containsKey).toList()..sort();

  // ------------------------------------------------------------ الاتصالات

  void connect(LanPeer p) => peers.add(p);

  void message(LanPeer peer, String raw) {
    if (raw.length > 16384) return; // حد لحجم الرسالة (مثل السيرفر)
    Map<String, dynamic> msg;
    try {
      msg = jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return;
    }
    if (msg['t'] == 'ping') return _send(peer, {'t': 'pong'});
    if (msg['t'] == 'join') return _onJoin(peer, msg);
    final seat = peer.seat;
    if (seat < 0 || !players.containsKey(seat)) return;

    final isHost = seat == host;
    final p = _playerOf(seat);
    final playing = started && p >= 0 && !out.contains(seat);

    switch (msg['t']) {
      case 'cfg':
        if (!isHost || started) return;
        final gm = msg['game'];
        game = gm is String ? (gm.length > 20 ? gm.substring(0, 20) : gm) : null;
        crazy = msg['crazy'] == true;
        final lv = msg['level'];
        if (lv is int) level = lv.clamp(0, 2);
        tour = null;
        // لعبة ما يلعبها الكمبيوتر: نشيل الكمبيوترات
        if (game == null || !botGames.contains(game)) players.removeWhere((_, pl) => pl.bot);
        _sendRoom();

      case 'bot':
        // صاحب الغرفة يضيف كمبيوتر بمقعد فاضي (الألعاب اللي يلعبها)
        if (!isHost || started || game == null || !botGames.contains(game)) return;
        final max = math.min(cap, gameMax[game] ?? maxPlayers);
        if (players.length >= max) return _send(peer, {'t': 'err', 'm': 'full'});
        var free = -1;
        for (var st = 0; st < maxPlayers && free < 0; st++) {
          if (!players.containsKey(st)) free = st;
        }
        if (free < 0) return;
        final k = players.values.where((pl) => pl.bot).length + 1;
        players[free] = _Player(k == 1 ? 'الكمبيوتر' : 'كمبيوتر $k', '', '🤖', bot: true);
        _sendRoom();

      case 'cap':
        // صاحب الغرفة يحدد أكثر عدد لاعبين (ما يقل عن اللي موجودين)
        final n = (msg['n'] as num?)?.round();
        if (!isHost || started || n == null) return;
        cap = math.max(2, math.min(maxPlayers, math.max(n, players.length)));
        _sendRoom();

      case 'start':
        if (!isHost || started || game == null) return;
        if (!onlineGames.contains(game)) return _send(peer, {'t': 'err', 'm': 'unsupported'});
        final s = _onlineSeats();
        if (s.length < (gameMin[game] ?? 2)) return _send(peer, {'t': 'err', 'm': 'few'});
        if (!gameFits(game!, s.length)) return _send(peer, {'t': 'err', 'm': 'many'});
        tour = null;
        _newMatch(s);
        _afterChange();

      case 'tour':
        final list = msg['games'];
        // family: بطولة العائلة (3-8 يلعبون ألعاب الاثنين بالدور، كل واحد مباراتين)
        if (!isHost || started || list is! List) return;
        final s = _onlineSeats();
        if (s.length < 2) return _send(peer, {'t': 'err', 'm': 'few'});
        final family = msg['family'] == true && s.length >= 3;
        final games = [
          for (final x in list)
            if (x is String && gameFits(x, family ? 2 : s.length) && onlineGames.contains(x) && (!s.any(_isBot) || botGames.contains(x))) x
        ].take(6).toList();
        if (games.length < (family ? 1 : 2)) return _send(peer, {'t': 'err', 'm': 'tour'});
        if (family) {
          final pairs = familyPairs(s);
          tour = {
            'games': [for (var k = 0; k < pairs.length; k++) games[k % games.length]],
            'idx': 0,
            'pts': <int, int>{for (final x in s) x: 0},
            'scored': -1,
            'done': false,
            'pairs': pairs,
          };
          crazy = false;
          _newMatch(_familyNext()!);
          _afterChange();
          return;
        }
        tour = {'games': games, 'idx': 0, 'pts': <int, int>{}, 'scored': -1, 'done': false};
        game = games.first;
        crazy = false;
        _newMatch(s);
        _afterChange();

      case 'in':
        final d = msg['d'];
        if (!playing || endAt != 0 || d is! Map || g == null) return;
        g!.input(p, Map<String, dynamic>.from(d));
        if (g!.tickHz <= 0) {
          _flush();
          _watchOver();
        }

      case 'again':
        // بطولة العائلة: أي واحد بالغرفة (حتى اللي يتفرج) يگدر يبدي المباراة الجاية بعد النتيجة
        final fam = _family;
        if (!started || (!playing && !fam) || (endAt != 0 && !fam) || g == null || !g!.over) return;
        if (fam) {
          endAt = 0;
          _familyAdvance();
          return;
        }
        _scoreTour();
        final t = tour;
        if (t != null && t['done'] == true) {
          _endMatch();
          return;
        }
        final on = _online();
        final keep = seats.where((s) => players.containsKey(s) && (!out.contains(s) || on.contains(s))).toList();
        final changed = keep.length != seats.length || out.any(keep.contains);
        if (t != null) {
          t['idx'] = (t['idx'] as int) + 1;
          game = (t['games'] as List)[t['idx'] as int] as String;
          _newMatch(keep.length >= 2 ? keep : seats);
        } else if (changed && keep.length >= 2) {
          _newMatch(keep);
        } else {
          g!.again();
          round += 1;
          _overSeen = false;
        }
        _afterChange();

      case 'lobby':
        if (!isHost || !started) return;
        if (tour != null && tour!['done'] != true) tour = null;
        _endMatch();

      case 'kick':
        final s = (msg['seat'] as num?)?.toInt() ?? -1;
        if (!isHost || s == seat || !players.containsKey(s)) return;
        _removePlayer(s, kicked: true);
        _sendRoom();
        _syncLoop();

      case 'host':
        final s = (msg['seat'] as num?)?.toInt() ?? -1;
        if (!isHost || s == seat || !_online().contains(s) || !players.containsKey(s) || _isBot(s)) return;
        host = s;
        _notice('host', s);
        _sendRoom();

      case 'emo':
        final i = msg['i'];
        if (i is! int || i < 0 || i >= _emojis) return;
        if (_now - (_lastEmo[seat] ?? 0) < 600) return;
        _lastEmo[seat] = _now;
        _broadcast({'t': 'emo', 'seat': seat, 'i': i});

      case 'quit':
        if (!playing) return;
        _playerGone(seat, true);
        _notice('quit', seat);
        _checkMatch();
        _sendRoom();
        _syncLoop();

      case 'leave':
        _removePlayer(seat);
        peer.seat = -1;
        _sendRoom();
        try {
          peer.close(1000, 'bye');
        } catch (_) {}
        _syncLoop();
    }
  }

  void _onJoin(LanPeer peer, Map<String, dynamic> msg) {
    var name = '${msg['name'] ?? ''}'.trim();
    if (name.length > 14) name = name.substring(0, 14);
    if (name.isEmpty) name = 'لاعب';
    var avatar = '${msg['avatar'] ?? ''}';
    if (avatar.length > 8) avatar = avatar.substring(0, 8);
    final skins = cleanSkins(msg['skins']);
    var token = '${msg['token'] ?? ''}';
    if (token.length > 40) token = token.substring(0, 40);
    if (token.isNotEmpty && banned.contains(token)) return _send(peer, {'t': 'err', 'm': 'kicked'});
    // اسم ممنوع (نفس فحص السيرفر). الإبلاغ والمنع بس بالإنترنت ويا الغرباء.
    if (isBadName(name)) return _send(peer, {'t': 'err', 'm': 'name'});
    var seat = -1;
    players.forEach((s, p) {
      if (token.isNotEmpty && p.token == token) seat = s;
    });
    if (seat >= 0) {
      for (final other in List.of(peers)) {
        if (!identical(other, peer) && other.seat == seat) {
          other.seat = -1;
          try {
            other.close(4000, 'replaced');
          } catch (_) {}
        }
      }
      players[seat]!
        ..name = name
        ..avatar = avatar
        ..skins = skins;
    } else {
      if (players.length >= cap) return _send(peer, {'t': 'err', 'm': 'full'});
      for (var s = 0; s < maxPlayers && seat < 0; s++) {
        if (!players.containsKey(s)) seat = s;
      }
      if (seat < 0) return _send(peer, {'t': 'err', 'm': 'full'});
      players[seat] = _Player(name, token, avatar)..skins = skins;
      if (host >= 0) _notice('joined', seat);
    }
    gone.remove(seat);
    peer.seat = seat;
    if (host < 0 || !players.containsKey(host)) host = seat;
    _fixHost();

    final p = _playerOf(seat);
    if (started && p >= 0 && offlineSince.containsKey(seat)) {
      offlineSince.remove(seat);
      g?.connection(p, true);
    }
    _send(peer, {'t': 'you', 'seat': seat});
    _sendRoom();
    if (started && g != null) _send(peer, _stateMsg(const [], seats.indexOf(seat)));
    _syncLoop();
  }

  void closed(LanPeer peer) {
    final seat = peer.seat;
    peer.seat = -1;
    peers.remove(peer);
    if (seat < 0 || !players.containsKey(seat)) return;
    if (!_online().contains(seat)) {
      gone[seat] = _now;
      _playerGone(seat, false);
    }
    _sendRoom();
    _syncLoop();
  }

  // ------------------------------------------------------------ المواعيد

  void _alarm() {
    final now = _now;
    var changed = false;
    for (final e in offlineSince.entries.toList()) {
      if (now - e.value >= forfeitMs) {
        _playerGone(e.key, true);
        _checkMatch();
        changed = true;
      }
    }
    if (endAt != 0 && now >= endAt) {
      endAt = 0;
      if (tour?['pairs'] != null && started) {
        _familyAdvance();
      } else {
        _endMatch();
      }
      changed = true;
    }
    if (_fixHost()) changed = true;
    if (!started) {
      final on = _online();
      for (final e in gone.entries.toList()) {
        if (now - e.value >= lobbyDropMs && !on.contains(e.key)) {
          players.remove(e.key);
          gone.remove(e.key);
          changed = true;
        }
      }
      if (!players.containsKey(host) && _fixHost(force: true)) changed = true;
    }
    if (changed) {
      _sendRoom();
      _syncLoop();
    }
  }
}
