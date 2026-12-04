import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/draw.dart';
import '../core/fx.dart';
import '../core/loop.dart';
import '../core/profile.dart';
import '../core/sfx.dart';
import '../logic/muhaibes_logic.dart';
import '../net/room.dart';
import '../net/session.dart';
import '../ui/kit.dart';
import '../ui/online.dart';
import '../ui/art.dart';
import '../ui/theme.dart';

/// المحيبس: فريقين، أونلاين/محلي بس (كل واحد بتلفونه). القواعد بـ MuhaibesModel، والسيرفر
/// يخفي مكان المحبس عن الفريق الثاني. فريقي دائماً تحت، والخصم فوق.
class MuhaibesGame extends StatefulWidget {
  const MuhaibesGame({super.key, required this.room});
  final RoomConn room;

  @override
  State<MuhaibesGame> createState() => _MuhaibesState();
}

/// ألوان الفريقين (الأحمر والأزرق)
const _teamColors = [Color(0xFFFF4D6A), Color(0xFF3D8BFF)];
const _teamNames = ['الفريق الأحمر', 'الفريق الأزرق'];
const _gold = Color(0xFFFFD34D);

class _MuhaibesState extends LoopState<MuhaibesGame> {
  late final OnlineSession<MuhaibesModel> session = OnlineSession<MuhaibesModel>(widget.room);

  MuhaibesModel get m => session.model;
  @override
  bool get ready => session.ready;

  int get me => session.me;

  /// فريقي (المتفرج يشوف الأحمر تحت)
  int get myTeam => me >= 0 ? MuhaibesModel.teamOf(me) : 0;

  /// القبضة اللي اخترتها كقائد (قبل طالعة/بات)
  int selected = -1;

  /// وقت آخر تحريك لكل قبضة (للاهتزاز)
  final Map<int, double> shakeAt = {};
  final Map<int, double> openAt = {};
  double revealAt = -10, endAt = 0;
  bool showOver = false;

  /// شرح اللعبة: يطلع تلقائياً أول مرة، وزر «؟» يفتحه بأي وقت
  bool showHelp = false, _helpChecked = false;
  String _sig = '';
  int _lastTick = -1;

  @override
  void initState() {
    super.initState();
    Sfx.preload(const ['drum', 'pop', 'whoosh', 'clack', 'gold', 'freeze', 'tick', 'win']);
    Music.play('music_muhaibes', volume: 0.28);
  }

  @override
  void dispose() {
    Music.stop();
    session.dispose();
    super.dispose();
  }

  @override
  void restart() {
    if (!m.over) return;
    session.again();
  }

  @override
  void update(double dt) {
    session.update(dt);
    for (final e in session.takeEvents()) {
      switch (e['e']) {
        case 'round':
          selected = -1;
          openAt.clear();
          showOver = false;
          Sfx.play('drum');
        case 'hidden':
          Sfx.play('whoosh', volume: 0.6);
        case 'open':
          openAt[e['f'] as int] = time;
          Sfx.play('pop', volume: 0.7);
          Fx.tap();
        case 'shake':
          shakeAt[e['f'] as int] = time;
          Sfx.play('clack', volume: 0.35);
        case 'reveal':
          revealAt = time;
          openAt[e['f'] as int] = time;
          final team = e['team'] as int;
          if (team == myTeam) {
            Sfx.play('gold');
            Fx.mid();
          } else {
            Sfx.play('freeze', volume: 0.7);
            Fx.hit();
          }
        case 'win':
          endAt = time;
          Music.stop();
          Sfx.play('win');
          Fx.big();
      }
    }
    if (!ready) return;
    if (!_helpChecked) {
      _helpChecked = true;
      if (!Profile.I.hasSeen('muhaibes')) setState(() => showHelp = true);
    }
    // نعيد بناء الواجهة بس لمّن تتغير الحالة (السيرفر يدز 4 مرات بالثانية)
    final sig = '${m.phase}|${m.opened}|${m.ring}|${m.aim}|${m.hider}|${m.leader}|${m.teamScore}|${m.out}|${m.holding}|${m.over}';
    if (sig != _sig) {
      _sig = sig;
      if (m.phase != 'guess' || !m.closedFists.contains(selected)) selected = -1;
      setState(() {});
    }
    // تكتكة آخر 5 ثواني لمن عليه الدور
    final left = m.timeLeft.ceil();
    final mine = (m.phase == 'hide' && me == m.hider) || (m.phase == 'guess' && me == m.leader);
    if (mine && left <= 5 && left > 0 && left != _lastTick) {
      _lastTick = left;
      Sfx.play('tick', volume: 0.5);
    }
    final shouldShow = m.over && time - endAt > 2.2;
    if (shouldShow != showOver) setState(() => showOver = shouldShow);
  }

  // ------------------------------------------------------------ الحركات

  void _tapFist(int f) {
    if (!ready || m.over || paused || me < 0) return;
    final owner = MuhaibesModel.ownerOf(f);
    final ownTeam = MuhaibesModel.teamOf(owner) == m.holding;
    if (m.phase == 'hide' && me == m.hider && ownTeam) {
      session.input(me, {'a': 'hide', 'f': f});
      Fx.tap();
      return;
    }
    if (m.phase == 'guess' && me == m.leader && ownTeam && !m.opened[f]) {
      setState(() => selected = f);
      session.input(me, {'a': 'aim', 'f': f});
      Fx.tap();
      return;
    }
    // الفريق المخبّي يحرّك قبضاته للتضليل
    if (MuhaibesModel.teamOf(me) == m.holding && ownTeam && !m.opened[f] && m.phase != 'reveal') {
      session.input(me, {'a': 'shake', 'f': f});
    }
  }

  void _act(String a) {
    if (selected < 0) return;
    session.input(me, {'a': a, 'f': selected});
    Fx.mid();
    setState(() => selected = -1);
  }

  // ------------------------------------------------------------ الواجهة

  String _name(int p) => p == me ? 'أنت' : session.nameOf(p);

  /// لوحة الخطوة: عنوان قصير + سطر يشرح ماذا تفعل بالضبط الآن
  ({String t, String s, Color c, IconData i}) get _banner {
    const hide = Icons.visibility_off_rounded, look = Icons.search_rounded, tap = Icons.touch_app_rounded;
    if (m.over) return (t: 'فاز ${_teamNames[m.winTeam]}!', s: 'مباراة ممتازة', c: _gold, i: Icons.emoji_events_rounded);
    final holdingMe = me >= 0 && myTeam == m.holding;
    switch (m.phase) {
      case 'hide':
        if (me == m.hider) return (t: 'دورك: خبّئ المحبس', s: 'اضغط إحدى قبضاتك السفلية ليكون المحبس فيها', c: _gold, i: hide);
        if (holdingMe) return (t: '${_name(m.hider)} يخبّئ المحبس', s: 'حرّك قبضاتك بالضغط عليها لتضليل الخصم', c: _teamColors[m.holding], i: hide);
        return (t: 'الخصم يخبّئ المحبس', s: 'انتظر قليلًا ثم ابحث عنه', c: _teamColors[m.holding], i: hide);
      case 'guess':
        if (me == m.leader) {
          return selected < 0
              ? (t: 'دورك: ابحث عن المحبس', s: 'اضغط إحدى قبضات الخصم في الأعلى', c: _gold, i: look)
              : (t: 'ماذا تفعل بهذه القبضة؟', s: 'طالعة: فارغة فتُفتح  ·  بات: المحبس فيها', c: _gold, i: tap);
        }
        if (holdingMe) return (t: '${_name(m.leader)} يبحث عن المحبس', s: 'اضغط قبضاتك لتحريكها وتضليله', c: _teamColors[m.holding], i: look);
        if (me >= 0) return (t: '${_name(m.leader)} قائدكم يبحث', s: 'ساعدوه بالكلام: أين تظنون المحبس؟', c: _teamColors[m.guessing], i: look);
        return (t: '${_name(m.leader)} يبحث عن المحبس', s: 'أنت تتفرج', c: _teamColors[m.guessing], i: look);
      default:
        final who = _teamNames[m.lastTeam];
        final pts = '+${m.lastPts} نقطة لـ$who';
        if (m.lastAct == 'bat') {
          return m.lastTeam != m.holding
              ? (t: 'بات صحيحة!', s: pts, c: _teamColors[m.lastTeam], i: Icons.check_circle_rounded)
              : (t: 'بات خاطئة!', s: pts, c: _teamColors[m.lastTeam], i: Icons.cancel_rounded);
        }
        return (t: 'المحبس كان في هذه القبضة!', s: pts, c: _teamColors[m.lastTeam], i: Icons.circle_outlined);
    }
  }

  @override
  Widget build(BuildContext context) {
    return GameScaffold(
      onPause: openPause,
      room: widget.room,
      child: Stack(
        children: [
          const Positioned.fill(child: _Backdrop()),
          if (!ready)
            const NetWaiting()
          else
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(kHudInset, 8, 12, 10),
                child: Column(
                  children: [
                    _scoreBar(),
                    const SizedBox(height: 8),
                    Expanded(child: _teamArea(1 - myTeam)),
                    _statusBox(),
                    Expanded(child: _teamArea(myTeam)),
                    _actionBar(),
                  ],
                ),
              ),
            ),
          if (ready) NetBanner(session: session, players: m.players),
          if (ready && m.phase == 'reveal' && !m.over && m.lastTeam >= 0 && !showHelp)
            Positioned.fill(child: IgnorePointer(child: Center(child: _RevealCard(key: ValueKey(revealAt), m: m, myTeam: me >= 0 ? myTeam : -1)))),
          if (ready && showHelp)
            Positioned.fill(
              child: _HowTo(onClose: () {
                Profile.I.markSeen('muhaibes');
                setState(() => showHelp = false);
              }),
            ),
          if (showOver)
            Positioned.fill(
              child: ResultOverlay(
                winner: m.winTeam,
                scores: m.teamScore,
                seats: const [0, 1],
                names: _teamNames,
                menuLabel: 'الغرفة',
                onMenu: roomMenu(context, session),
                session: session,
                againLabel: againLabelOf(session),
                footer: tourFooter(session),
                onAgain: restart,
              ),
            ),
        ],
      ),
    );
  }

  Widget _scoreBar() {
    Widget side(int t) {
      final c = _teamColors[t];
      final mine = me >= 0 && t == myTeam;
      return Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: t == m.holding ? lighten(c, 0.85) : Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: c, width: t == m.holding ? 3 : 1.5),
            boxShadow: [BoxShadow(color: darken(c, 0.35), offset: const Offset(0, 4))],
          ),
          child: Row(
            children: [
              if (t == m.holding) ...[
                const SizedBox(width: 18, height: 18, child: CustomPaint(painter: _RingIcon())),
                const SizedBox(width: 6),
              ],
              Expanded(
                child: Text(mine ? 'فريقك' : _teamNames[t],
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: body(14, weight: FontWeight.w800, color: L.ink)),
              ),
              Text('${m.teamScore[t]}', style: display(28, color: c)),
              Text(' / ${MuhaibesModel.target}', style: body(12, color: L.muted)),
            ],
          ),
        ),
      );
    }

    return Row(children: [
      side(myTeam),
      const SizedBox(width: 8),
      side(1 - myTeam),
      const SizedBox(width: 8),
      Pressable(
        onTap: () => setState(() => showHelp = true),
        child: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(color: Colors.white, shape: BoxShape.circle, boxShadow: [BoxShadow(color: alpha(Colors.black, 0.25), offset: const Offset(0, 3))]),
          child: const Icon(Icons.help_outline_rounded, color: Color(0xFFC2185B), size: 24),
        ),
      ),
    ]);
  }

  Widget _statusBox() {
    final timed = m.phase != 'reveal' && !m.over;
    final total = m.phase == 'hide' ? m.hideSecs : m.moveSecs;
    final b = _banner;
    // دورك: يلمع الإطار حتى ما يفوتك
    final mine = (m.phase == 'hide' && me == m.hider) || (m.phase == 'guess' && me == m.leader);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        children: [
          Container(
            constraints: const BoxConstraints(maxWidth: 460),
            padding: const EdgeInsets.fromLTRB(10, 8, 16, 8),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              border: mine ? Border.all(color: _gold, width: 3) : null,
              boxShadow: [BoxShadow(color: alpha(Colors.black, 0.3), offset: const Offset(0, 4))],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(color: b.c, shape: BoxShape.circle),
                  child: Icon(b.i, color: Colors.white, size: 22),
                ),
                const SizedBox(width: 10),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(b.t, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(15.5, weight: FontWeight.w800, color: L.ink)),
                      Text(b.s, maxLines: 2, overflow: TextOverflow.ellipsis, style: body(12.5, color: L.muted)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (timed) ...[
            const SizedBox(height: 6),
            SizedBox(height: 6, width: 220, child: CustomPaint(painter: _TimerBar(this, total))),
          ],
        ],
      ),
    );
  }

  Widget _teamArea(int team) {
    final ps = [for (var p = team; p < m.players; p += 2) if (!m.out[p]) p];
    final c = _teamColors[team];
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: CustomPaint(
        painter: _RugPainter(c, holding: team == m.holding),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
          child: Column(
            children: [
              _teamChip(team),
              Expanded(
                child: LayoutBuilder(builder: (context, box) {
                  final w = box.maxWidth / math.max(1, ps.length);
                  // قبضتين بالعرض (ويا المسافات) لازم يكفّن حتى بـ8 لاعبين على تلفون صغير
                  final fist = (math.min(w / 2.3, (box.maxHeight - 96) / 1.2)).clamp(16.0, 76.0);
                  return Row(
                    children: [
                      for (final p in ps) Expanded(child: _playerCard(p, fist)),
                    ],
                  );
                }),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// شريط صغير فوق كل سجادة: اسم الفريق، ومن عنده المحبس
  Widget _teamChip(int team) {
    final holding = team == m.holding;
    final mine = me >= 0 && team == myTeam;
    return SizedBox(
      height: 22,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(color: holding ? _gold : alpha(Colors.white, 0.85), borderRadius: BorderRadius.circular(11)),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (holding) ...[const SizedBox(width: 16, height: 16, child: CustomPaint(painter: _RingIcon())), const SizedBox(width: 4)],
                Text(holding ? (mine ? 'فريقك عنده المحبس' : 'المحبس عند هذا الفريق') : (mine ? 'فريقك يبحث' : 'هذا الفريق يبحث'),
                    style: body(11.5, weight: FontWeight.w800, color: holding ? const Color(0xFF5A3A00) : L.ink)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _playerCard(int p, double fist) {
    final room = widget.room;
    final seat = p < room.seats.length ? room.seats[p] : p;
    final col = C.players[seat % C.players.length];
    final role = p == m.hider && m.phase == 'hide'
        ? 'يخبّئ'
        : p == m.leader && m.phase == 'guess'
            ? 'القائد'
            : null;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Container(
          width: 38,
          height: 38,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
            border: Border.all(color: col, width: 3),
            boxShadow: [BoxShadow(color: alpha(Colors.black, 0.3), offset: const Offset(0, 3))],
          ),
          child: Avatar(room.avatarOfSeat(seat), size: 28),
        ),
        const SizedBox(height: 3),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10), boxShadow: [BoxShadow(color: alpha(Colors.black, 0.25), offset: const Offset(0, 2))]),
          child: Text(_name(p), maxLines: 1, overflow: TextOverflow.ellipsis, style: body(11.5, weight: FontWeight.w800, color: L.ink)),
        ),
        SizedBox(
          height: 18,
          child: role == null
              ? null
              : Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    decoration: BoxDecoration(color: _gold, borderRadius: BorderRadius.circular(9)),
                    child: Text(role, style: body(11, weight: FontWeight.w800, color: const Color(0xFF5A3A00))),
                  ),
                ),
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var h = 0; h < 2; h++)
              Padding(
                padding: EdgeInsets.symmetric(horizontal: fist * 0.06),
                child: _fist(p * 2 + h, fist, col),
              ),
          ],
        ),
      ],
    );
  }

  Widget _fist(int f, double size, Color sleeve) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _tapFist(f),
      child: SizedBox(
        width: size,
        height: size * 1.2,
        child: CustomPaint(painter: _FistPainter(this, f, sleeve)),
      ),
    );
  }

  Widget _actionBar() {
    final show = m.phase == 'guess' && me == m.leader && selected >= 0 && !m.over;
    Widget btn(String title, String sub, Color c, Color ink, String a) => Expanded(
          child: Chunky(
            color: c,
            radius: 18,
            edge: 5,
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
            onTap: () => _act(a),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(title, style: display(22, color: ink)),
                Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(11.5, weight: FontWeight.w700, color: alpha(ink, 0.85))),
              ],
            ),
          ),
        );
    return AnimatedSize(
      duration: const Duration(milliseconds: 180),
      child: !show
          ? const SizedBox(width: double.infinity)
          : Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                children: [
                  btn('طالعة', 'فارغة، افتحها', const Color(0xFFFFFFFF), L.ink, 'open'),
                  const SizedBox(width: 10),
                  btn('بات', 'المحبس فيها!', _gold, const Color(0xFF5A3A00), 'bat'),
                ],
              ),
            ),
    );
  }
}

/// بطاقة الكشف بنص الشاشة: تنط، بيها المحبس (أو علامة الخطأ)، وكم نقطة ولمن
class _RevealCard extends StatelessWidget {
  const _RevealCard({super.key, required this.m, required this.myTeam});
  final MuhaibesModel m;
  final int myTeam;

  @override
  Widget build(BuildContext context) {
    final team = m.lastTeam;
    final c = _teamColors[team];
    final bat = m.lastAct == 'bat';
    final good = bat && team != m.holding;
    final title = bat ? (good ? 'بات صحيحة!' : 'بات خاطئة!') : 'طلع المحبس!';
    final who = team == myTeam ? 'لفريقك' : 'لـ${_teamNames[team]}';
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 420),
      curve: Curves.elasticOut,
      builder: (context, t, child) => Transform.scale(scale: 0.4 + 0.6 * t, child: Opacity(opacity: t.clamp(0.0, 1.0), child: child)),
      child: Container(
        width: 230,
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: c, width: 4),
          boxShadow: [BoxShadow(color: darken(c, 0.4), offset: const Offset(0, 6)), BoxShadow(color: alpha(Colors.black, 0.3), blurRadius: 18, offset: const Offset(0, 8))],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: 64,
              width: 64,
              child: bat && !good
                  ? const Icon(Icons.close_rounded, size: 64, color: Color(0xFFFF4D6A))
                  : const CustomPaint(painter: _RingIcon()),
            ),
            const SizedBox(height: 4),
            Text(title, textAlign: TextAlign.center, style: display(26, color: L.ink)),
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(14)),
              child: Text('+${m.lastPts} $who', style: body(16, weight: FontWeight.w800, color: Colors.white)),
            ),
            const SizedBox(height: 6),
            Text(team == m.holding ? 'المحبس يبقى معهم' : 'المحبس ينتقل إليهم', style: body(12.5, color: L.muted)),
          ],
        ),
      ),
    );
  }
}

/// شرح اللعبة (أول مرة، وزر «؟»): 4 بطاقات برسوم
class _HowTo extends StatefulWidget {
  const _HowTo({required this.onClose});
  final VoidCallback onClose;

  @override
  State<_HowTo> createState() => _HowToState();
}

class _HowToState extends State<_HowTo> {
  int page = 0;

  static const _pages = [
    ('فريقان ومحبس واحد', 'لكل لاعب قبضتان. المحبس (الخاتم) مخبّأ في قبضة واحدة عند أحد الفريقين، والفريق الآخر يحاول أن يجده.'),
    ('التخبئة', 'لاعب من الفريق المخبّئ يختار قبضته بالسر. وبقية فريقه يحرّكون قبضاتهم ليضلّلوا الخصم.'),
    ('البحث', 'قائد الفريق الآخر يضغط قبضة: «طالعة» تعني أنها فارغة فتُفتح، و«بات» تعني أن المحبس فيها.'),
    ('النقاط', 'بات صحيحة: يأخذ فريقك نقاطًا بعدد القبضات المغلقة وينتقل المحبس إليك. بات خاطئة: تذهب النقاط للخصم. أول فريق يصل إلى 15 يفوز.'),
  ];

  @override
  Widget build(BuildContext context) {
    final last = page == _pages.length - 1;
    final pg = _pages[page];
    return Material(
      color: alpha(Colors.black, 0.6),
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Container(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(26), boxShadow: [BoxShadow(color: alpha(Colors.black, 0.35), offset: const Offset(0, 6))]),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(height: 120, width: double.infinity, child: CustomPaint(painter: _HowToArt(page))),
                    const SizedBox(height: 10),
                    Text(pg.$1, style: display(24, color: const Color(0xFFC2185B))),
                    const SizedBox(height: 6),
                    Text(pg.$2, textAlign: TextAlign.center, style: body(14.5, color: L.ink)),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        for (var i = 0; i < _pages.length; i++)
                          Container(
                            width: i == page ? 18 : 8,
                            height: 8,
                            margin: const EdgeInsets.symmetric(horizontal: 3),
                            decoration: BoxDecoration(color: i == page ? const Color(0xFFC2185B) : const Color(0xFFE0D0D8), borderRadius: BorderRadius.circular(4)),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        if (!last) ...[
                          Pressable(
                            onTap: widget.onClose,
                            child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10), child: Text('تخطّي', style: body(14, weight: FontWeight.w700, color: L.muted))),
                          ),
                        ],
                        Expanded(
                          child: BigButton(
                            label: last ? 'فهمت، ابدأ' : 'التالي',
                            color: const Color(0xFFC2185B),
                            onTap: () => last ? widget.onClose() : setState(() => page++),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// رسوم الشرح: قبضات بسيطة وخاتم، لكل بطاقة مشهد
class _HowToArt extends CustomPainter {
  _HowToArt(this.page);
  final int page;

  void _fist(Canvas canvas, Offset c, double r, {Color sleeve = const Color(0xFFFF4D6A), bool open = false, bool ring = false, bool mark = false}) {
    final skin = Paint()..color = const Color(0xFFE8A878);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: c.translate(0, r * 0.9), width: r * 1.5, height: r * 0.7), Radius.circular(r * 0.2)), Paint()..color = sleeve);
    if (open) {
      for (var i = 0; i < 4; i++) {
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: c.translate((i - 1.5) * r * 0.42, -r * 0.45), width: r * 0.34, height: r * 0.9), Radius.circular(r * 0.17)), skin);
      }
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: c.translate(0, r * 0.2), width: r * 1.6, height: r * 0.9), Radius.circular(r * 0.3)), skin);
    } else {
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: c, width: r * 1.7, height: r * 1.5), Radius.circular(r * 0.5)), skin);
      for (var i = 0; i < 4; i++) {
        canvas.drawCircle(c.translate((i - 1.5) * r * 0.42, -r * 0.55), r * 0.22, skin);
      }
      canvas.drawArc(Rect.fromCenter(center: c.translate(0, r * 0.1), width: r * 1.2, height: r * 0.5), 0.2, math.pi - 0.4, false, Paint()..style = PaintingStyle.stroke..strokeWidth = 2..color = const Color(0xFF8A5530));
    }
    if (ring) _paintRing(canvas, c.translate(0, r * 0.05), r * 0.3);
    if (mark) {
      final tp = TextPainter(text: TextSpan(text: '؟', style: TextStyle(fontSize: r * 1.1, fontWeight: FontWeight.w900, color: _gold)), textDirection: TextDirection.rtl)..layout();
      tp.paint(canvas, c.translate(-tp.width / 2, -r * 1.9));
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final r = math.min(w / 11, h / 3.2);
    final y = h * 0.55;
    switch (page) {
      case 0:
        for (var i = 0; i < 4; i++) {
          _fist(canvas, Offset(w * (0.2 + i * 0.2), y), r, sleeve: _teamColors[0], ring: false, mark: i == 2);
        }
      case 1:
        for (var i = 0; i < 4; i++) {
          _fist(canvas, Offset(w * (0.2 + i * 0.2), y), r, sleeve: _teamColors[0], ring: i == 1);
        }
      case 2:
        _fist(canvas, Offset(w * 0.28, y), r * 1.1, sleeve: _teamColors[0], open: true);
        _fist(canvas, Offset(w * 0.72, y), r * 1.1, sleeve: _teamColors[0], ring: true);
      default:
        _fist(canvas, Offset(w * 0.25, y), r * 1.1, sleeve: _teamColors[1], ring: true);
        final tp = TextPainter(text: const TextSpan(text: '15', style: TextStyle(fontSize: 44, fontWeight: FontWeight.w900, color: _gold)), textDirection: TextDirection.ltr)..layout();
        tp.paint(canvas, Offset(w * 0.62, y - tp.height * 0.55));
    }
  }

  @override
  bool shouldRepaint(_HowToArt old) => old.page != page;
}

/// خلفية: ديوانية دافية بنقش معينات خفيف (تنرسم مرة)
class _Backdrop extends StatelessWidget {
  const _Backdrop();

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(child: CustomPaint(painter: _BackdropPainter()));
  }
}

class _BackdropPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = kWorld['muhaibes']!;
    final r = Offset.zero & size;
    canvas.drawRect(r, Paint()..shader = RadialGradient(center: const Alignment(0, -0.1), radius: 1.2, colors: [lighten(w, 0.1), darken(w, 0.45)]).createShader(r));
    // نقش معينات
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = alpha(Colors.white, 0.06);
    const g = 46.0;
    for (var y = -g; y < size.height + g; y += g) {
      for (var x = -g; x < size.width + g; x += g) {
        final o = (((y / g).round()) % 2 == 0) ? 0.0 : g / 2;
        final c = Offset(x + o, y);
        canvas.drawPath(Path()..moveTo(c.dx, c.dy - g * 0.32)..lineTo(c.dx + g * 0.32, c.dy)..lineTo(c.dx, c.dy + g * 0.32)..lineTo(c.dx - g * 0.32, c.dy)..close(), p);
      }
    }
  }

  @override
  bool shouldRepaint(_BackdropPainter old) => false;
}

/// سجادة الفريق: بلون الفريق، حاشية بيضاء، نقش معينات، وتوهج إذا هو المخبّي
class _RugPainter extends CustomPainter {
  const _RugPainter(this.c, {this.holding = false});
  final Color c;
  final bool holding;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Offset.zero & size;
    final rr = RRect.fromRectAndRadius(r.deflate(2), const Radius.circular(24));
    if (holding) canvas.drawRRect(rr.inflate(3), Paint()..color = alpha(_gold, 0.9));
    canvas.drawRRect(rr.shift(const Offset(0, 6)), Paint()..color = darken(c, 0.55));
    canvas.drawRRect(
      rr,
      Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [lighten(c, 0.12), darken(c, 0.22)]).createShader(r),
    );
    canvas.save();
    canvas.clipRRect(rr);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = alpha(Colors.white, 0.16);
    const g = 30.0;
    for (var y = 0.0; y < size.height + g; y += g) {
      for (var x = 0.0; x < size.width + g; x += g) {
        final o = (((y / g).round()) % 2 == 0) ? 0.0 : g / 2;
        final m = Offset(x + o, y);
        canvas.drawPath(Path()..moveTo(m.dx, m.dy - g * 0.3)..lineTo(m.dx + g * 0.3, m.dy)..lineTo(m.dx, m.dy + g * 0.3)..lineTo(m.dx - g * 0.3, m.dy)..close(), p);
      }
    }
    canvas.restore();
    canvas.drawRRect(rr.deflate(7), Paint()..style = PaintingStyle.stroke..strokeWidth = 3..color = alpha(Colors.white, 0.75));
    canvas.drawRRect(rr.deflate(12), Paint()..style = PaintingStyle.stroke..strokeWidth = 1.5..color = alpha(Colors.white, 0.35));
  }

  @override
  bool shouldRepaint(_RugPainter old) => old.c != c || old.holding != holding;
}

/// شريط الوقت (يتحدث كل إطار بدون إعادة بناء الواجهة)
class _TimerBar extends CustomPainter {
  _TimerBar(this.s, this.total) : super(repaint: s.frame);
  final _MuhaibesState s;
  final double total;

  @override
  void paint(Canvas canvas, Size size) {
    final r = RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(size.height / 2));
    canvas.drawRRect(r, Paint()..color = alpha(Colors.white, 0.25));
    final f = (s.m.timeLeft / total).clamp(0.0, 1.0);
    final c = f < 0.3 ? const Color(0xFFFF4D6A) : _gold;
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, size.width * f, size.height), Radius.circular(size.height / 2)),
      Paint()..color = c,
    );
  }

  @override
  bool shouldRepaint(_TimerBar old) => true;
}

/// أيقونة المحبس الصغيرة
class _RingIcon extends CustomPainter {
  const _RingIcon();

  @override
  void paint(Canvas canvas, Size size) => _paintRing(canvas, size.center(Offset.zero), size.shortestSide * 0.36);

  @override
  bool shouldRepaint(_RingIcon old) => false;
}

/// خاتم ذهبي بفص أحمر ولمعة
void _paintRing(Canvas canvas, Offset c, double r) {
  canvas.drawCircle(c.translate(0, r * 0.12), r, Paint()..style = PaintingStyle.stroke..strokeWidth = r * 0.46..color = const Color(0xFF9C6A00));
  canvas.drawCircle(c, r, Paint()..style = PaintingStyle.stroke..strokeWidth = r * 0.42..color = _gold);
  canvas.drawArc(Rect.fromCircle(center: c, radius: r), math.pi * 1.05, math.pi * 0.5, false, Paint()..style = PaintingStyle.stroke..strokeWidth = r * 0.14..strokeCap = StrokeCap.round..color = alpha(Colors.white, 0.8));
  final gem = c + Offset(0, -r * 1.05);
  canvas.drawCircle(gem, r * 0.4, Paint()..color = const Color(0xFF8E1230));
  canvas.drawCircle(gem, r * 0.32, Paint()..shader = const RadialGradient(center: Alignment(-0.3, -0.3), colors: [Color(0xFFFF6B88), Color(0xFFE23A5A)]).createShader(Rect.fromCircle(center: gem, radius: r * 0.32)));
  canvas.drawCircle(gem.translate(-r * 0.1, -r * 0.1), r * 0.09, Paint()..color = alpha(Colors.white, 0.9));
}

/// قبضة (مسكّرة أو مفتوحة) مرسومة بالكود. تهتز إذا حرّكها الفريق المخبّي.
class _FistPainter extends CustomPainter {
  _FistPainter(this.s, this.f, this.sleeve) : super(repaint: s.frame);
  final _MuhaibesState s;
  final int f;
  final Color sleeve;

  static const _skinDark = Color(0xFFB97F57);

  @override
  void paint(Canvas canvas, Size size) {
    final m = s.m;
    final w = size.width, h = size.height;
    final open = m.opened[f] || (m.phase == 'reveal' && m.lastFist == f);
    final mine = MuhaibesModel.teamOf(MuhaibesModel.ownerOf(f)) == m.holding;
    final hasRing = m.ring == f;

    // اهتزاز
    final st = s.time - (s.shakeAt[f] ?? -10);
    final dx = st < 0.45 ? math.sin(st * 42) * w * 0.09 * (1 - st / 0.45) : 0.0;
    canvas.save();
    canvas.translate(dx, 0);

    // تحديد: القائد يباوع عليها (الكل يشوف)، أو اخترتها أنا
    final aimed = m.phase == 'guess' && (m.aim == f || s.selected == f);
    if (aimed) {
      final pulse = 0.6 + 0.4 * math.sin(s.time * 6);
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(-w * 0.04, h * 0.02, w * 1.08, h * 0.96), Radius.circular(w * 0.3)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4
          ..color = alpha(_gold, pulse),
      );
    }
    // المخبّي يختار: قبضات فريقه تلمع
    final choosing = m.phase == 'hide' && s.me == m.hider && mine;
    if (choosing) {
      canvas.drawCircle(Offset(w / 2, h * 0.5), w * 0.62, Paint()..color = alpha(_gold, 0.12 + 0.08 * math.sin(s.time * 5)));
    }

    // القائد: قبضات الخصم المغلقة كلها قابلة للضغط، نلمّعها بخفة حتى يعرف وين يضغط
    if (m.phase == 'guess' && s.me == m.leader && mine && !m.opened[f] && !aimed) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(-w * 0.04, h * 0.02, w * 1.08, h * 0.96), Radius.circular(w * 0.3)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..color = alpha(Colors.white, 0.35 + 0.25 * math.sin(s.time * 4)),
      );
    }
    // ظل على الأرض
    canvas.drawOval(Rect.fromCenter(center: Offset(w * 0.5, h * 0.93), width: w * 0.86, height: h * 0.1), Paint()..color = alpha(Colors.black, 0.28));

    // الكم بلون اللاعب مع خط أبيض
    final cuff = RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.16, h * 0.74, w * 0.68, h * 0.22), Radius.circular(w * 0.1));
    canvas.drawRRect(cuff.shift(Offset(0, h * 0.02)), Paint()..color = darken(sleeve, 0.45));
    canvas.drawRRect(cuff, Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [lighten(sleeve, 0.2), sleeve]).createShader(cuff.outerRect));
    canvas.drawLine(Offset(w * 0.2, h * 0.79), Offset(w * 0.8, h * 0.79), Paint()..color = alpha(Colors.white, 0.85)..strokeWidth = math.max(1.5, w * 0.045)..strokeCap = StrokeCap.round);

    Paint skinPaint(Rect r) => Paint()..shader = const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFFFD2A8), Color(0xFFE8A878), Color(0xFFC98458)]).createShader(r);
    final under = Paint()..color = _skinDark;
    final seam = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.2, w * 0.03)
      ..strokeCap = StrokeCap.round
      ..color = alpha(const Color(0xFF8A5530), 0.7);

    if (!open) {
      // قبضة مسكّرة: كف بتدرج، أربع مفاصل بارزة بخطوط ثني، وإبهام فوقهم، ولمعة
      final palm = RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.08, h * 0.2, w * 0.84, h * 0.6), Radius.circular(w * 0.3));
      canvas.drawRRect(palm.shift(Offset(0, h * 0.025)), under);
      canvas.drawRRect(palm, skinPaint(palm.outerRect));
      for (var i = 0; i < 4; i++) {
        final c = Offset(w * (0.215 + i * 0.19), h * 0.3);
        final rr = Rect.fromCircle(center: c, radius: w * 0.115);
        canvas.drawCircle(c.translate(0, h * 0.015), w * 0.115, under);
        canvas.drawCircle(c, w * 0.115, skinPaint(rr));
        // خط الثني تحت كل إصبع
        canvas.drawArc(Rect.fromCenter(center: c.translate(0, h * 0.09), width: w * 0.2, height: h * 0.13), 0.2, math.pi - 0.4, false, seam);
      }
      // الإبهام
      canvas.drawLine(Offset(w * 0.2, h * 0.6), Offset(w * 0.66, h * 0.52), Paint()..color = under.color..strokeWidth = w * 0.21..strokeCap = StrokeCap.round);
      canvas.drawLine(Offset(w * 0.2, h * 0.585), Offset(w * 0.66, h * 0.505), Paint()..shader = skinPaint(Rect.fromLTWH(w * 0.1, h * 0.4, w * 0.6, h * 0.3)).shader..strokeWidth = w * 0.2..strokeCap = StrokeCap.round);
      canvas.drawLine(Offset(w * 0.3, h * 0.55), Offset(w * 0.55, h * 0.505), Paint()..color = alpha(Colors.white, 0.28)..strokeWidth = w * 0.05..strokeCap = StrokeCap.round);
      canvas.drawOval(Rect.fromLTWH(w * 0.16, h * 0.23, w * 0.26, h * 0.07), Paint()..color = alpha(Colors.white, 0.28));
      // فريقي يعرف وين المحبس: لمعة ذهبية صغيرة
      if (hasRing && m.phase != 'reveal') {
        canvas.drawCircle(Offset(w * 0.5, h * 0.68), w * 0.15, Paint()..color = alpha(_gold, 0.4));
        _paintRing(canvas, Offset(w * 0.5, h * 0.68), w * 0.07);
      }
    } else {
      // قبضة مفتوحة: كف وأصابع بتدرج
      final t = (s.time - (s.openAt[f] ?? -10)).clamp(0.0, 0.25) / 0.25;
      final spread = 0.6 + 0.4 * t;
      final palm = RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.14, h * 0.42, w * 0.72, h * 0.4), Radius.circular(w * 0.22));
      for (var i = 0; i < 4; i++) {
        final x = w * (0.24 + i * 0.17 * spread + (1 - spread) * 0.1);
        final finger = RRect.fromRectAndRadius(Rect.fromLTWH(x - w * 0.075, h * (0.1 + (i == 0 || i == 3 ? 0.07 : 0)), w * 0.15, h * 0.42), Radius.circular(w * 0.075));
        canvas.drawRRect(finger.shift(Offset(0, h * 0.015)), under);
        canvas.drawRRect(finger, skinPaint(finger.outerRect));
      }
      final thumb = RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.0, h * 0.5, w * 0.3, h * 0.15), Radius.circular(w * 0.075));
      canvas.drawRRect(thumb.shift(Offset(0, h * 0.015)), under);
      canvas.drawRRect(thumb, skinPaint(thumb.outerRect));
      canvas.drawRRect(palm.shift(Offset(0, h * 0.02)), under);
      canvas.drawRRect(palm, skinPaint(palm.outerRect));
      final revealed = m.phase == 'reveal' && m.ring == f;
      if (revealed) {
        canvas.drawCircle(Offset(w * 0.5, h * 0.62), w * 0.32, Paint()..color = alpha(_gold, 0.35));
        _paintRing(canvas, Offset(w * 0.5, h * 0.62), w * 0.14);
      } else if (m.opened[f]) {
        // طالعة: فارغة، نعتّمها شوية
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(0, h * 0.08, w, h * 0.84), Radius.circular(w * 0.2)),
          Paint()..color = alpha(const Color(0xFF3A1020), 0.4),
        );
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_FistPainter old) => true;
}

/// أيقونة اللعبة بالقائمة: قبضتين ومحبس
class MuhaibesIcon extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final fill = Paint()..color = const Color(0xFFE8B48A);
    final edge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.03
      ..color = const Color(0xFFB97F57);
    for (final x in [0.08, 0.52]) {
      final r = RRect.fromRectAndRadius(Rect.fromLTWH(w * x, h * 0.3, w * 0.4, h * 0.42), Radius.circular(w * 0.12));
      canvas.drawRRect(r, fill);
      canvas.drawRRect(r, edge);
      for (var i = 0; i < 4; i++) {
        canvas.drawCircle(Offset(w * (x + 0.06 + i * 0.093), h * 0.33), w * 0.055, fill);
      }
    }
    _paintRing(canvas, Offset(w * 0.5, h * 0.18), w * 0.08);
  }

  @override
  bool shouldRepaint(MuhaibesIcon old) => false;
}
