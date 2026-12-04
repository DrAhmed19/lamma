import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/draw.dart';
import '../core/fx.dart';
import '../core/loop.dart';
import '../core/sfx.dart';
import '../logic/hazura_bank.dart';
import '../logic/hazura_logic.dart';
import '../net/room.dart';
import '../net/session.dart';
import '../ui/art.dart';
import '../ui/kit.dart';
import '../ui/online.dart';
import '../ui/theme.dart';

/// حزورة الكلمة: فريقين، الواصف يوصف بالصوت وفريقه يحزر، والفريق الثاني يراقب الكلمات الممنوعة.
/// أونلاين/محلي بس (كل واحد بتلفونه). القواعد بـ HazuraModel، والسيرفر يخفي الكلمة عن فريق الواصف.
/// بدون موسيقى: اللعبة كلها كلام.
class HazuraGame extends StatefulWidget {
  const HazuraGame({super.key, required this.room});
  final RoomConn room;

  @override
  State<HazuraGame> createState() => _HazuraState();
}

const _teamColors = [Color(0xFFFF4D6A), Color(0xFF3D8BFF)];
const _teamNames = ['الفريق الأحمر', 'الفريق الأزرق'];
const _gold = Color(0xFFFFD34D);
const _green = Color(0xFF2EB872);
const _red = Color(0xFFE5484D);

class _HazuraState extends LoopState<HazuraGame> {
  late final OnlineSession<HazuraModel> session = OnlineSession<HazuraModel>(widget.room);

  HazuraModel get m => session.model;
  @override
  bool get ready => session.ready;
  int get me => session.me;

  String _sig = '';
  int _lastTick = -1;
  double endAt = 0, flashAt = -10;
  Color flash = _green;
  bool showOver = false;

  @override
  void initState() {
    super.initState();
    Sfx.preload(const ['pop', 'whoosh', 'clack', 'gold', 'freeze', 'drum', 'tick', 'win']);
  }

  @override
  void dispose() {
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
        case 'ready':
          Sfx.play('pop');
          showOver = false;
        case 'go':
          Sfx.play('whoosh', volume: 0.7);
        case 'ok':
          Sfx.play('gold');
          flash = _green;
          flashAt = time;
          Fx.mid();
        case 'skip':
          Sfx.play('clack', volume: 0.6);
        case 'foul':
          Sfx.play('freeze', volume: 0.8);
          flash = _red;
          flashAt = time;
          Fx.hit();
        case 'time':
          Sfx.play('drum');
        case 'win':
          endAt = time;
          Sfx.play('win');
          Fx.big();
      }
    }
    if (!ready) return;
    final sig = '${m.phase}|${m.di}|${m.describer}|${m.teamScore}|${m.log.length}|${m.out}|${m.skips}|${m.timeLeft.ceil()}|${m.word}';
    if (sig != _sig) {
      _sig = sig;
      setState(() {});
    }
    if (m.phase == 'play') {
      final left = m.timeLeft.ceil();
      if (left <= 5 && left > 0 && left != _lastTick) {
        _lastTick = left;
        Sfx.play('tick', volume: 0.5);
      }
    }
    final shouldShow = m.over && time - endAt > 1.6;
    if (shouldShow != showOver) setState(() => showOver = shouldShow);
  }

  void _send(String a) {
    if (!ready || m.over || me < 0 || paused) return;
    session.input(me, {'a': a, if (a == 'foul') 'w': m.word});
    Fx.tap();
  }

  // ------------------------------------------------------------ الواجهة

  String _name(int p) => p == me ? 'أنت' : session.nameOf(p);
  int get myTeam => me >= 0 ? HazuraModel.teamOf(me) : -1;
  bool get iDescribe => me >= 0 && me == m.describer;
  bool get iGuess => me >= 0 && !iDescribe && myTeam == m.team;
  bool get iWatch => me >= 0 && myTeam != m.team;

  int _seat(int p) => p < widget.room.seats.length ? widget.room.seats[p] : p;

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
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, box) => Center(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: SizedBox(width: math.min(box.maxWidth, 440), child: _center()),
                          ),
                        ),
                      ),
                    ),
                    _timer(),
                    _actions(),
                  ],
                ),
              ),
            ),
          if (ready) Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: _FlashPainter(this)))),
          if (ready) NetBanner(session: session, players: m.players),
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
      final active = !m.over && m.phase != 'count' && t == m.team;
      return Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: active ? lighten(c, 0.85) : Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: c, width: active ? 3 : 1.5),
            boxShadow: [BoxShadow(color: darken(c, 0.35), offset: const Offset(0, 4))],
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(t == myTeam ? 'فريقك (${_teamNames[t].split(' ').last})' : _teamNames[t],
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: body(14, weight: FontWeight.w800, color: L.ink)),
              ),
              Text('${m.teamScore[t]}', style: display(28, color: c)),
            ],
          ),
        ),
      );
    }

    final a = myTeam >= 0 ? myTeam : 0;
    return Column(
      children: [
        Row(children: [side(a), const SizedBox(width: 8), side(1 - a)]),
        if (m.phase != 'count' && !m.over)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text('الدور ${math.min(m.turn + 1, m.totalTurns)} من ${m.totalTurns}', style: body(13, weight: FontWeight.w800, color: Colors.white)),
          ),
      ],
    );
  }

  Widget _who(int p, {double size = 64}) {
    final col = C.players[_seat(p) % C.players.length];
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
            border: Border.all(color: col, width: 4),
            boxShadow: [BoxShadow(color: alpha(Colors.black, 0.3), offset: const Offset(0, 4))],
          ),
          child: Avatar(widget.room.avatarOfSeat(_seat(p)), size: size * 0.72),
        ),
        const SizedBox(height: 6),
        Text(_name(p), style: body(16, weight: FontWeight.w800, color: Colors.white)),
      ],
    );
  }

  Widget _card({required Widget child, Color edge = Colors.white}) => Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: edge, width: 4),
          boxShadow: [BoxShadow(color: alpha(Colors.black, 0.32), offset: const Offset(0, 7))],
        ),
        child: child,
      );

  Widget _line(String t, {double size = 15, Color color = L.ink}) =>
      Text(t, textAlign: TextAlign.center, style: body(size, weight: FontWeight.w800, color: color));

  Widget _center() {
    if (m.over) return const SizedBox(height: 10);
    switch (m.phase) {
      case 'count':
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('حزورة الكلمة', style: display(44, color: Colors.white)),
            const SizedBox(height: 8),
            _line('صفوا الكلمات بصوتكم دون ذكرها', color: Colors.white),
          ],
        );
      case 'ready':
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _who(m.describer, size: 84),
            const SizedBox(height: 14),
            _card(
              edge: _teamColors[m.team],
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (iDescribe) ...[
                    Text('دورك تصف!', style: display(30, color: _teamColors[m.team])),
                    const SizedBox(height: 6),
                    _line('ستظهر لك كلمة: صِفها لفريقك بصوتك دون أن تقولها. اضغط «صح» عندما يعرفونها.'),
                  ] else if (iGuess) ...[
                    Text('أنتم تخمّنون', style: display(30, color: _teamColors[m.team])),
                    const SizedBox(height: 6),
                    _line('${_name(m.describer)} سيصف لكم كلمات. قولوا الإجابة بصوت عالٍ!'),
                  ] else if (iWatch) ...[
                    Text('أنتم تراقبون', style: display(30, color: _teamColors[1 - m.team])),
                    const SizedBox(height: 6),
                    _line(m.forbidden
                        ? 'سترون الكلمة والكلمات الممنوعة. إذا قال ${_name(m.describer)} واحدة منها اضغطوا «مخالفة».'
                        : 'سترون الكلمة. تأكدوا أن ${_name(m.describer)} لا يقولها.'),
                  ] else
                    _line('${_name(m.describer)} يستعد للوصف'),
                ],
              ),
            ),
          ],
        );
      case 'play':
        if (m.word < 0 || iGuess) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _who(m.describer),
              const SizedBox(height: 12),
              _card(
                edge: _teamColors[m.team],
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('؟', style: display(80, color: _teamColors[m.team])),
                    Text('خمّنوا بصوتكم!', style: display(28, color: L.ink)),
                    const SizedBox(height: 4),
                    _line('${_name(m.describer)} يصف لكم الكلمة', color: L.muted),
                    const SizedBox(height: 10),
                    _line('صحيحة في هذا الدور: ${m.correctThisTurn}', size: 17, color: _green),
                  ],
                ),
              ),
            ],
          );
        }
        final w = m.current;
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!iDescribe) ...[
              _line(iWatch ? 'راقبوا ${_name(m.describer)}' : '${_name(m.describer)} يصف', color: Colors.white, size: 16),
              const SizedBox(height: 8),
            ],
            _card(
              edge: iDescribe ? _gold : _teamColors[1 - m.team],
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                    decoration: BoxDecoration(color: lighten(kWorld['hazura']!, 0.75), borderRadius: BorderRadius.circular(12)),
                    child: Text(hazuraCats[w.$1], style: body(13, weight: FontWeight.w800, color: darken(kWorld['hazura']!, 0.3))),
                  ),
                  const SizedBox(height: 8),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
                    child: Text(w.$2, key: ValueKey(m.di), textAlign: TextAlign.center, style: display(w.$2.length > 16 ? 28 : 40, color: L.ink)),
                  ),
                  if (m.forbidden) ...[
                    const SizedBox(height: 12),
                    _line('ممنوع أن تقول:', size: 13, color: _red),
                    const SizedBox(height: 6),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final f in w.$3)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                            decoration: BoxDecoration(color: const Color(0xFFFFE5E6), borderRadius: BorderRadius.circular(12), border: Border.all(color: _red, width: 1.5)),
                            child: Text(f, style: body(15, weight: FontWeight.w800, color: _red)),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 10),
                  _line('صحيحة في هذا الدور: ${m.correctThisTurn}', size: 14, color: _green),
                ],
              ),
            ),
          ],
        );
      default: // sum
        final items = <Widget>[];
        for (var i = 0; i + 1 < m.log.length; i += 2) {
          final r = m.log[i + 1];
          final c = r == 1 ? _green : (r == -1 ? _red : L.muted);
          items.add(Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(color: alpha(c, 0.12), borderRadius: BorderRadius.circular(12), border: Border.all(color: c, width: 1.5)),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(r == 1 ? Icons.check_rounded : (r == -1 ? Icons.block_rounded : Icons.redo_rounded), size: 16, color: c),
                const SizedBox(width: 4),
                Text(hazuraBank[m.log[i]].$2, style: body(14, weight: FontWeight.w800, color: L.ink)),
              ],
            ),
          ));
        }
        return _card(
          edge: _teamColors[m.team],
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('انتهى الوقت!', style: display(30, color: _teamColors[m.team])),
              const SizedBox(height: 4),
              _line('${m.correctThisTurn} كلمات صحيحة لـ${m.team == myTeam ? 'فريقك' : _teamNames[m.team]}'),
              const SizedBox(height: 10),
              if (items.isEmpty) _line('لم تُعرض كلمات', color: L.muted) else Wrap(alignment: WrapAlignment.center, spacing: 6, runSpacing: 6, children: items),
            ],
          ),
        );
    }
  }

  Widget _timer() {
    final on = (m.phase == 'play' || m.phase == 'ready') && !m.over;
    if (!on) return const SizedBox(height: 4);
    final total = m.phase == 'play' ? m.turnTime : HazuraModel.readyTime;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox(height: 10, width: 220, child: CustomPaint(painter: _TimerBar(this, total))),
          const SizedBox(width: 10),
          SizedBox(width: 34, child: Text('${m.timeLeft.ceil()}', style: display(22, color: Colors.white))),
        ],
      ),
    );
  }

  Widget _actions() {
    if (m.over) return const SizedBox.shrink();
    Widget btn(String title, String sub, Color c, Color ink, VoidCallback? onTap) => Expanded(
          child: Opacity(
            opacity: onTap == null ? 0.45 : 1,
            child: Chunky(
              color: c,
              radius: 18,
              edge: 5,
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
              onTap: onTap,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(title, style: display(24, color: ink)),
                  Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(11.5, weight: FontWeight.w700, color: alpha(ink, 0.85))),
                ],
              ),
            ),
          ),
        );
    Widget row(List<Widget> kids) => Padding(padding: const EdgeInsets.only(top: 4), child: Row(children: kids));
    if (m.phase == 'ready' && iDescribe) {
      return row([btn('ابدأ', 'أنا جاهز', _gold, const Color(0xFF5A3A00), () => _send('go'))]);
    }
    if (m.phase == 'play' && iDescribe) {
      final left = m.maxSkips - m.skips;
      return row([
        btn('تخطّي', m.level == 2 ? 'باقي $left' : 'كلمة أخرى', Colors.white, L.ink, left > 0 ? () => _send('skip') : null),
        const SizedBox(width: 10),
        btn('صح!', 'عرفوها', _green, Colors.white, () => _send('ok')),
      ]);
    }
    if (m.phase == 'play' && iWatch && m.forbidden && m.word >= 0) {
      return row([btn('مخالفة!', m.level == 2 ? 'قال كلمة ممنوعة (-1)' : 'قال كلمة ممنوعة', _red, Colors.white, () => _send('foul'))]);
    }
    return const SizedBox.shrink();
  }
}

/// خلفية: عالم اللعبة بفقاعات كلام خفيفة (تنرسم مرة)
class _Backdrop extends StatelessWidget {
  const _Backdrop();

  @override
  Widget build(BuildContext context) => RepaintBoundary(child: CustomPaint(painter: _BackdropPainter()));
}

class _BackdropPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final r = Offset.zero & size;
    paintWorld(canvas, r, kWorld['hazura']!);
    final p = Paint()..color = alpha(Colors.white, 0.07);
    final rnd = math.Random(4);
    for (var i = 0; i < 14; i++) {
      final c = Offset(rnd.nextDouble() * size.width, rnd.nextDouble() * size.height);
      final s = 30 + rnd.nextDouble() * 50;
      _bubble(canvas, c, s, p);
    }
  }

  @override
  bool shouldRepaint(_BackdropPainter old) => false;
}

void _bubble(Canvas canvas, Offset c, double s, Paint p) {
  canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: c, width: s * 1.5, height: s), Radius.circular(s * 0.45)), p);
  canvas.drawPath(
    Path()
      ..moveTo(c.dx - s * 0.35, c.dy + s * 0.4)
      ..lineTo(c.dx - s * 0.55, c.dy + s * 0.8)
      ..lineTo(c.dx - s * 0.05, c.dy + s * 0.45)
      ..close(),
    p,
  );
}

class _TimerBar extends CustomPainter {
  _TimerBar(this.s, this.total) : super(repaint: s.frame);
  final _HazuraState s;
  final double total;

  @override
  void paint(Canvas canvas, Size size) {
    final r = RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(size.height / 2));
    canvas.drawRRect(r, Paint()..color = alpha(Colors.white, 0.3));
    final f = (s.m.timeLeft / total).clamp(0.0, 1.0);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, size.width * f, size.height), Radius.circular(size.height / 2)),
      Paint()..color = f < 0.2 ? _red : _gold,
    );
  }

  @override
  bool shouldRepaint(_TimerBar old) => true;
}

/// ومضة خفيفة على الحواف: خضرة للصح، حمرة للمخالفة
class _FlashPainter extends CustomPainter {
  _FlashPainter(this.s) : super(repaint: s.frame);
  final _HazuraState s;

  @override
  void paint(Canvas canvas, Size size) {
    final t = s.time - s.flashAt;
    if (t < 0 || t > 0.5) return;
    final a = (1 - t / 0.5) * 0.55;
    canvas.drawRect(
      (Offset.zero & size).deflate(6),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 12
        ..color = alpha(s.flash, a),
    );
  }

  @override
  bool shouldRepaint(_FlashPainter old) => true;
}

/// أيقونة اللعبة: فقاعة كلام بيها علامة سؤال، وبطاقة كلمة
class HazuraIcon extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    // بطاقة
    final card = RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.42, h * 0.32, w * 0.46, h * 0.58), Radius.circular(w * 0.08));
    canvas.save();
    canvas.translate(w * 0.65, h * 0.61);
    canvas.rotate(0.18);
    canvas.translate(-w * 0.65, -h * 0.61);
    canvas.drawRRect(card.shift(Offset(0, h * 0.03)), Paint()..color = const Color(0x55000000));
    canvas.drawRRect(card, Paint()..color = Colors.white);
    for (var i = 0; i < 3; i++) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.5, h * (0.56 + i * 0.1), w * 0.3, h * 0.05), Radius.circular(h * 0.025)),
        Paint()..color = i == 0 ? const Color(0xFF14B8A6) : const Color(0xFFFF8A8E),
      );
    }
    canvas.restore();
    // فقاعة
    final b = Paint()..color = const Color(0xFFFFD34D);
    _bubble(canvas, Offset(w * 0.36, h * 0.34), w * 0.42, b);
    // علامة استفهام مرسومة (بدون خط حتى تطلع بكل مكان)
    final q = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.06
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFF5A3A00);
    final c = Offset(w * 0.36, h * 0.3);
    canvas.drawArc(Rect.fromCircle(center: c, radius: w * 0.075), math.pi * 1.05, math.pi * 1.4, false, q);
    canvas.drawLine(c.translate(w * 0.02, w * 0.075), c.translate(0, w * 0.11), q);
    canvas.drawCircle(c.translate(0, w * 0.17), w * 0.035, Paint()..color = const Color(0xFF5A3A00));
  }

  @override
  bool shouldRepaint(HazuraIcon old) => false;
}
