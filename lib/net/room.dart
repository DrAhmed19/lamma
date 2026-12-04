import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:web_socket_channel/web_socket_channel.dart';

import '../core/perf.dart';
import '../core/profile.dart';
import '../core/skins.dart';
import '../logic/game_model.dart';
import '../logic/models.dart';

/// عنوان سيرفر الغرف. ينحط بالبناء (--dart-define=SERVER=...).
/// إذا فاضي، الأونلاين ما يشتغل.
const _kServerDefine = String.fromEnvironment('SERVER', defaultValue: '');

/// الويب اللي ينفتح من تلفون صاحب غرفة محلية (?lan=1): السيرفر هو نفس العنوان
final String? lanOrigin = kIsWeb && Uri.base.queryParameters['lan'] == '1' ? Uri.base.origin : null;
String get kServer => lanOrigin ?? _kServerDefine;
bool get onlineAvailable => kServer.isNotEmpty;

/// رابط نسخة الويب (حتى الدعوة من التطبيق تفتح للآيفون هم)
const kWebUrl = String.fromEnvironment('WEB', defaultValue: 'https://lamma-dk0.pages.dev');

/// اسم اللاعب (يتذكره طول ما التطبيق مفتوح)
String playerName = '';

class NetPlayer {
  const NetPlayer(this.seat, this.name, this.on, [this.avatar = '', this.pid = '', this.bot = false, this.skins = const {}]);

  /// الأشكال المختارة {لعبة: رقم} (lib/core/skins.dart)
  final Map<String, int> skins;
  final int seat;

  /// كمبيوتر (يلعبه السيرفر)
  final bool bot;
  final String name;
  final bool on;
  final String avatar;

  /// رقم عام للجهاز (للإبلاغ والحظر بالغرف العامة). فاضي بالغرف المحلية.
  final String pid;
}

/// ممنوع من اللعب ويا الغرباء (من الإبلاغات)
class NetBan {
  const NetBan(this.reason, this.until, this.perm);
  final String reason;

  /// متى ينتهي المنع (null = نهائي)
  final DateTime? until;
  final bool perm;

  factory NetBan.fromJson(Map m) => NetBan(
        m['reason'] as String? ?? '',
        (m['until'] as num? ?? 0) > 0 ? DateTime.fromMillisecondsSinceEpoch((m['until'] as num).toInt()) : null,
        m['perm'] == true,
      );

  /// النص بالواجهة
  String get message {
    final why = reason.isEmpty ? '' : ' بسبب: $reason';
    if (perm || until == null) return 'تم منعك من اللعب مع لاعبين آخرين$why.\nيمكنك اللعب مع أصدقائك كالمعتاد.';
    final left = until!.difference(DateTime.now());
    final h = (left.inMinutes / 60).ceil().clamp(1, 24 * 30);
    final when = h <= 24 ? (h <= 1 ? 'ساعة' : '$h ساعة') : '${(h / 24).ceil()} أيام';
    return 'تم منعك مؤقتًا من اللعب مع لاعبين آخرين$why.\nيمكنك العودة بعد $when تقريبًا، ويمكنك اللعب مع أصدقائك كالمعتاد.';
  }
}

/// نتيجة طلب اللعب ويا الغرباء
class QuickResult {
  const QuickResult(this.code, {this.warn, this.ban});
  final String? code;
  final String? warn;
  final NetBan? ban;
}

/// بطولة: ألعاب ورا بعض، والنقاط لكل مقعد
class NetTour {
  NetTour(this.games, this.idx, this.pts, this.done, [this.pairs]);
  final List<String> games;
  final int idx;
  final Map<int, int> pts;
  final bool done;

  /// بطولة العائلة: مقعدين لكل مباراة (لعبة [games] بنفس الرقم)، والباقي يتفرجون
  final List<List<int>>? pairs;
  bool get family => pairs != null;
  List<int>? get current => pairs != null && idx < pairs!.length ? pairs![idx] : null;
  List<int>? get next => pairs != null && idx + 1 < pairs!.length ? pairs![idx + 1] : null;

  /// الترتيب: أكثر نقاط أول
  List<MapEntry<int, int>> get ranking => pts.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
}

/// تفاعل سريع من لاعب (رقم من [kReactions])
class NetEmo {
  const NetEmo(this.seat, this.i);
  final int seat, i;
}

/// التفاعلات السريعة (نفس الترتيب بالسيرفر: يرسل رقمها بس)
const kReactions = ['👏', '😂', '😮', '😡', '❤️', '🔥', '👍', '😢', 'أحسنت!', 'هيا!', 'مرة أخرى؟', 'حظًا موفقًا'];

/// حالة لعبة جديدة جت من السيرفر
class NetState {
  NetState(this.model, this.events, this.at);
  final GameModel model;
  final List<Map<String, dynamic>> events;

  /// وقت الوصول (ثواني) حتى ننعّم الحركة بين حالتين
  final double at;
}

/// تنبيه من الغرفة: دخل، طلع، انطرد، صار صاحب الغرفة...
class NetNotice {
  const NetNotice(this.kind, this.seat, this.name);
  final String kind;
  final int seat;
  final String name;
}

/// السيرفر وصلناه بس رفض (مشغول، أو وصل حده اليومي): النت عند اللاعب سليم
class ServerBusy implements Exception {
  ServerBusy(this.status);
  final int status;
  @override
  String toString() => 'server busy $status';
}

enum RoomStatus { connecting, online, reconnecting, closed }

final _clock = Stopwatch()..start();
/// آخر سبب مشكلة اتصال (يظهر صغير بشاشة "جارٍ الاتصال" حتى نعرف شنو السبب بالآيفون)
String netDebug = '';

double get netNow => _clock.elapsedMicroseconds / 1e6;

/// الاتصال بغرفة. السيرفر هو اللي يدير اللعبة؛ هنا بس نعرض ونرسل الحركات.
/// يرجع يتصل تلقائياً إذا انقطع، وبنفس المقعد.
class RoomConn extends ChangeNotifier {
  RoomConn._(this.code, this.name, this.server);

  final String code;
  final String name;

  /// عنوان السيرفر لهالغرفة (الإنترنت، أو تلفون صاحب الغرفة بنفس الشبكة)
  final String server;
  bool get isLan => server != _kServerDefine || lanOrigin != null;
  // رقم الجهاز ثابت (محفوظ)، حتى إذا رجع لنفس الغرفة (بالرابط أو بعد ما سكّر التطبيق)
  // يرجع لنفس مكانه وإدارته، مو يدخل كلاعب ثاني بنفس الاسم
  final String _token = Profile.I.deviceId;

  /// رمز الغرفة اللي الجهاز داخلها هسة (null = ماكو)
  static String? activeCode;

  RoomStatus status = RoomStatus.connecting;
  String? error;
  int mySeat = -1;
  int host = -1;
  List<NetPlayer> players = const [];
  String? game;
  bool crazy = false;

  /// المستوى (سهل 0، متوسط 1، صعب 2) للألعاب اللي بيها مستويات
  int level = 1;
  bool started = false;

  /// أكثر عدد لاعبين بالغرفة (صاحب الغرفة يحدده)
  int cap = 8;

  /// الغرف العامة: المقاعد اللي وافقت على "مرة ثانية"
  List<int> votes = const [];

  /// الغرف العامة: اللاعب طلب "خصم جديد" (الغرفة تنسد ونرجع ندوّر)
  bool wantNew = false;

  /// غرفة عامة (لعب سريع ويا ناس ثانين): ماكو صاحب غرفة يتحكم، واللعب يبدي لحاله
  bool isPublic = false;

  /// الغرف العامة: متى تبدي (بساعة هذا الجهاز)
  DateTime? autoAt;

  NetTour? tour;

  final _emos = StreamController<NetEmo>.broadcast();
  Stream<NetEmo> get emos => _emos.stream;
  int round = 0;

  /// مقاعد المشاركين بالمباراة الحالية بالترتيب (اللاعب i = seats[i])
  List<int> seats = const [];

  /// مقاعد طلعت من المباراة الحالية
  List<int> out = const [];

  /// المباراة خلصت لأن طلع لاعب، وهسه نرجع للغرفة
  bool ending = false;

  final _notices = StreamController<NetNotice>.broadcast();
  Stream<NetNotice> get notices => _notices.stream;

  /// آخر حالة للعبة من السيرفر
  NetState? state;
  final _states = StreamController<NetState>.broadcast();
  Stream<NetState> get states => _states.stream;

  WebSocketChannel? _ch;
  StreamSubscription? _sub;
  Timer? _ping, _retry, _watch;
  int _attempt = 0;
  bool _left = false;

  /// آخر مرة وصلنا شي من السيرفر (حتى نكشف الاتصال الميت)
  DateTime _lastRx = DateTime.now();

  /// رسائل مهمة انرسلت والاتصال مقطوع: تنرسل أول ما نرجع
  final List<Map<String, dynamic>> _pending = [];

  bool get isHost => mySeat >= 0 && mySeat == host;

  /// رقمي باللعبة (-1 = مو مشارك بهالمباراة)
  int get me => seats.indexOf(mySeat);
  bool get playing => started && me >= 0 && !out.contains(mySeat);

  String nameOfSeat(int seat) {
    for (final p in players) {
      if (p.seat == seat) return p.name;
    }
    return 'لاعب';
  }

  bool seatOn(int seat) => players.any((p) => p.seat == seat && p.on);
  String nameOf(int player) => player >= 0 && player < seats.length ? nameOfSeat(seats[player]) : 'لاعب';
  bool isOn(int player) =>
      player >= 0 && player < seats.length && seatOn(seats[player]) && !out.contains(seats[player]);

  /// يسوّي غرفة جديدة ويرجع كودها
  /// هل أكو غرفة بهالكود على سيرفر الإنترنت؟ null = ما گدرنا نوصل للسيرفر
  static Future<bool?> roomExists(String code) async {
    if (kServer.isEmpty) return null;
    try {
      final r = await http.get(Uri.parse('$kServer/info/${code.toUpperCase()}')).timeout(const Duration(seconds: 6));
      if (r.statusCode != 200) return null;
      return (jsonDecode(r.body) as Map)['exists'] == true;
    } catch (_) {
      return null;
    }
  }

  /// لعب سريع: السيرفر يلگي غرفة عامة تنتظر بهاللعبة أو يسوّي وحدة
  /// لعب ويا الغرباء: نرسل رقم الجهاز (حتى السيرفر يتأكد من المنع) واللي حاظرهم
  static Future<QuickResult> quickRoom(String game) async {
    final r = await http
        .post(
          Uri.parse('$kServer/quick'),
          headers: {'content-type': 'application/json'},
          body: jsonEncode({'game': game, 'dev': Profile.I.deviceId, 'avoid': Profile.I.blocked.keys.toList()}),
        )
        .timeout(const Duration(seconds: 10));
    if (r.statusCode == 429 || r.statusCode >= 500) throw ServerBusy(r.statusCode);
    if (r.statusCode != 200) throw Exception('server ${r.statusCode}');
    final m = jsonDecode(r.body) as Map;
    if (m['error'] == 'banned') return QuickResult(null, ban: NetBan.fromJson(m));
    return QuickResult(m['code'] as String, warn: m['warn'] as String?);
  }

  /// «العب الآن»: كم واحد ينتظر بكل لعبة بالغرف العامة (بس أعداد). null إذا ما وصل.
  static Future<Map<String, int>?> waiting() async {
    if (kServer.isEmpty || lanOrigin != null) return null;
    try {
      final r = await http.get(Uri.parse('$kServer/waiting')).timeout(const Duration(seconds: 6));
      if (r.statusCode != 200) return null;
      final g = (jsonDecode(r.body) as Map)['games'] as Map? ?? {};
      return {for (final e in g.entries) '${e.key}': (e.value as num).toInt()};
    } catch (_) {
      return null;
    }
  }

  /// إبلاغ عن لاعب بغرفة عامة (name / abuse / cheat / other)
  void report(int seat, String reason) => _send({'t': 'report', 'seat': seat, 'r': reason});

  /// إذا السيرفر رفض الدخول لأني ممنوع
  NetBan? ban;

  static Future<String> createRoom({String? server}) async {
    final r = await http.get(Uri.parse('${server ?? kServer}/new')).timeout(const Duration(seconds: 10));
    if (r.statusCode == 429 || r.statusCode >= 500) throw ServerBusy(r.statusCode);
    if (r.statusCode != 200) throw Exception('server ${r.statusCode}');
    return (jsonDecode(r.body) as Map)['code'] as String;
  }

  static RoomConn join(String code, String name, {String? server}) {
    final c = RoomConn._(code.toUpperCase(), name, server ?? kServer);
    activeCode = c.code;
    c._connect();
    return c;
  }

  void _connect() {
    if (_left) return;
    _retry?.cancel();
    final ws = server.replaceFirst(RegExp('^http'), 'ws');
    try {
      final ch = WebSocketChannel.connect(Uri.parse('$ws/ws/$code'));
      _ch = ch;
      _sub = ch.stream.listen(
        (d) {
          if (identical(ch, _ch)) _onData(d);
        },
        onDone: () {
          netDebug = 'closed ${ch.closeCode ?? ''} ${ch.closeReason ?? ''}'.trim();
          // نفس الجهاز دخل من مكان ثاني وأخذ المقعد: هذا الاتصال القديم يسكت وما يرجع يحاول
          if (ch.closeCode == 4000 && identical(ch, _ch)) {
            _close();
            notifyListeners();
            return;
          }
          _onDrop(ch);
        },
        onError: (e) {
          netDebug = 'error: ${e.toString().split('\n').first}';
          _onDrop(ch);
        },
      );
      ch.ready.timeout(const Duration(seconds: 8)).then((_) {
        if (!identical(ch, _ch)) return;
        _attempt = 0;
        _lastRx = DateTime.now();
        // avoid = اللي حاظرهم (السيرفر يستعمله بالغرف العامة بس)
        _send({'t': 'join', 'name': name, 'token': _token, 'avatar': Profile.I.avatar, 'avoid': Profile.I.blocked.keys.toList(), 'skins': Profile.I.skinsForRoom});
      }).catchError((e) {
        netDebug = 'ws: ${e.toString().split('\n').first}';
        _onDrop(ch);
      });
      _ping?.cancel();
      _ping = Timer.periodic(const Duration(seconds: 5), (_) => _send({'t': 'ping'}));
      // اتصال ميت (النت تبدّل، التلفون نام...): إذا ماكو شي وصل 12 ثانية نرجع نتصل
      _watch?.cancel();
      _watch = Timer.periodic(const Duration(seconds: 2), (_) {
        if (identical(ch, _ch) && DateTime.now().difference(_lastRx) > const Duration(seconds: 12)) _onDrop(ch);
      });
    } catch (e) {
      netDebug = 'connect: ${e.toString().split('\n').first}';
      _onDrop(null);
    }
  }

  void _onDrop(WebSocketChannel? from) {
    if (from != null && !identical(from, _ch)) return; // اتصال قديم
    final old = _ch;
    _sub?.cancel();
    _sub = null;
    _ch = null;
    _ping?.cancel();
    _watch?.cancel();
    try {
      old?.sink.close();
    } catch (_) {}
    if (_left || status == RoomStatus.closed) return;
    status = RoomStatus.reconnecting;
    notifyListeners();
    _retry?.cancel();
    // نرجع نحاول بسرعة أول مرات (حتى اللي انقطع ثواني يلحق)
    final wait = [200, 600, 1200, 2500, 4000][math.min(_attempt, 4)];
    _attempt++;
    _retry = Timer(Duration(milliseconds: wait), _connect);
  }

  /// التطبيق رجع للواجهة (من الواتساب مثلاً): إذا الاتصال مشكوك بيه نرجع نتصل فوراً
  /// [force] = اللعبة ما توصلها حالة: نعتبر الاتصال ميت ونرجع نتصل
  void wake({bool force = false}) {
    if (_left || status == RoomStatus.closed) return;
    final stale = force || DateTime.now().difference(_lastRx) > const Duration(seconds: 6);
    if (_ch == null || status != RoomStatus.online || stale) {
      _attempt = 0;
      if (_ch != null) {
        _onDrop(_ch);
      } else {
        _connect();
      }
    } else {
      _send({'t': 'ping'});
    }
  }

  void _onData(dynamic raw) {
    final Map<String, dynamic> m;
    _lastRx = DateTime.now();
    netMsgs++;
    if (raw is String) netBytes += raw.length;
    try {
      m = jsonDecode(raw as String) as Map<String, dynamic>;
    } catch (_) {
      return;
    }
    switch (m['t']) {
      case 'you':
        mySeat = m['seat'] as int;
        status = RoomStatus.online;
        error = null;
        // اللي انرسل والاتصال مقطوع
        final q = List.of(_pending);
        _pending.clear();
        for (final x in q) {
          _send(x);
        }
      case 'room':
        isPublic = m['public'] == true;
        cap = (m['cap'] as num?)?.toInt() ?? 8;
        votes = [for (final v in (m['votes'] as List?) ?? const []) (v as num).toInt()];
        final ai = (m['autoIn'] as num?)?.toInt() ?? 0;
        autoAt = ai > 0 ? DateTime.now().add(Duration(milliseconds: ai)) : null;
        final t = m['tour'];
        tour = t is Map
            ? NetTour(
                [for (final g in t['games'] as List) g as String],
                (t['idx'] as num).toInt(),
                {for (final e in (t['pts'] as Map).entries) int.parse('${e.key}'): (e.value as num).toInt()},
                t['done'] == true,
                t['pairs'] is List ? [for (final x in t['pairs'] as List) [for (final v in x as List) (v as num).toInt()]] : null,
              )
            : null;
        host = m['host'] as int;
        game = m['game'] as String?;
        crazy = m['crazy'] == true;
        level = (m['level'] as num?)?.toInt() ?? 1;
        final wasStarted = started;
        started = m['started'] == true;
        round = m['round'] as int;
        seats = [for (final s in m['seats'] as List) s as int];
        out = [for (final s in m['out'] as List) s as int];
        ending = m['ending'] == true;
        players = [
          for (final p in m['players'] as List)
            NetPlayer(p['seat'] as int, p['name'] as String, p['on'] == true, p['avatar'] as String? ?? '', p['pid'] as String? ?? '', p['bot'] == true,
                p['skins'] is Map ? {for (final e in (p['skins'] as Map).entries) '${e.key}': (e.value as num).toInt()} : const {}),
        ];
        if (!started && wasStarted) state = null;
      case 'state':
        try {
          final model = restoreModel(Map<String, dynamic>.from(m['s'] as Map));
          final ev = [for (final e in m['ev'] as List) Map<String, dynamic>.from(e as Map)];
          final st = NetState(model, ev, netNow);
          state = st;
          _states.add(st);
          netDebug = '';
        } catch (e) {
          netDebug = 'state: ${e.toString().split('\n').first}';
        }
        return; // الحالة تتحدث كثير، ما نعيد بناء الواجهات كل مرة
      case 'emo':
        _emos.add(NetEmo((m['seat'] as num).toInt(), (m['i'] as num).toInt()));
        return;
      case 'notice':
        _notices.add(NetNotice(m['m'] as String, (m['seat'] as num?)?.toInt() ?? -1, m['name'] as String? ?? 'لاعب'));
        return;
      case 'err':
        error = m['m'] as String?;
        if (error == 'banned') ban = NetBan.fromJson(m);
        if (error == 'notfound' || error == 'full' || error == 'kicked' || error == 'name' || error == 'banned') {
          status = RoomStatus.closed;
          _left = true;
          _ch?.sink.close();
        }
    }
    notifyListeners();
  }

  static const _important = {'cfg', 'cap', 'start', 'again', 'lobby', 'kick', 'host', 'quit', 'leave'};

  void _send(Map<String, dynamic> m) {
    final ch = _ch;
    final ready = ch != null && (status == RoomStatus.online || m['t'] == 'join' || m['t'] == 'ping');
    if (!ready) {
      if (_important.contains(m['t']) && !_pending.any((x) => x['t'] == m['t'])) _pending.add(m);
      return;
    }
    try {
      ch.sink.add(jsonEncode(m));
    } catch (_) {}
  }

  /// حركة باللعبة (السيرفر يقرر إذا مقبولة)
  void input(Map<String, dynamic> d) => _send({'t': 'in', 'd': d});
  void again() => _send({'t': 'again'});
  void setGame(String id, bool crazy, {int? level}) => _send({'t': 'cfg', 'game': id, 'crazy': crazy, 'level': level ?? this.level});

  /// صاحب الغرفة: يضيف كمبيوتر بمقعد فاضي
  void addBot() => _send({'t': 'bot'});

  /// المقعد كمبيوتر؟ (وباللعبة: اللاعب رقم [player])
  bool seatBot(int seat) => players.any((p) => p.seat == seat && p.bot);

  /// شكل اللاعب [p] (رقمه باللعبة) بلعبة [game]: 0 = الكلاسيكي
  int skinOf(int p, String game) {
    if (p < 0 || p >= seats.length) return 0;
    for (final pl in players) {
      if (pl.seat == seats[p]) return validSkin(game, pl.skins[game] ?? 0);
    }
    return 0;
  }
  bool isBot(int player) => player >= 0 && player < seats.length && seatBot(seats[player]);
  void start() => _send({'t': 'start'});

  /// صاحب الغرفة: أكثر عدد لاعبين (2-8)
  void setCap(int n) => _send({'t': 'cap', 'n': n});
  void toLobby() => _send({'t': 'lobby'});

  /// صاحب الغرفة: يطرد لاعب، أو يسلّمه الغرفة
  void kick(int seat) => _send({'t': 'kick', 'seat': seat});

  /// بطولة بهالألعاب (صاحب الغرفة)
  void startTour(List<String> games, {bool family = false}) => _send({'t': 'tour', 'games': games, if (family) 'family': true});

  /// تفاعل سريع
  void emo(int i) => _send({'t': 'emo', 'i': i});

  /// المقعد → الصورة الرمزية
  String avatarOfSeat(int seat) {
    for (final p in players) {
      if (p.seat == seat) return p.avatar;
    }
    return '';
  }
  void makeHost(int seat) => _send({'t': 'host', 'seat': seat});

  bool get hostOn => seatOn(host);

  /// طلع من المباراة (الباقين يكملون)
  void quit() => _send({'t': 'quit'});

  void leave() {
    _left = true;
    _send({'t': 'leave'});
    _close();
  }

  void _close() {
    status = RoomStatus.closed;
    _retry?.cancel();
    _ping?.cancel();
    _watch?.cancel();
    _sub?.cancel();
    _ch?.sink.close();
  }

  @override
  void dispose() {
    if (activeCode == code) activeCode = null;
    _left = true;
    _close();
    _states.close();
    _emos.close();
    _notices.close();
    super.dispose();
  }

}
