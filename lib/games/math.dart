import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/draw.dart';
import '../core/fx.dart';
import '../core/loop.dart';
import '../core/sfx.dart';
import '../logic/math_logic.dart';
import '../net/room.dart';
import '../net/session.dart';
import '../ui/kit.dart';
import '../ui/online.dart';
import '../ui/theme.dart';

/// سباق الحساب: مسألة و4 أجوبة، أول صح ياخذ نقطة، والغلط يجمّد 3 ثواني. أول من يوصل 10.
/// على جهاز واحد (أكثر من شخص): الشاشة نصّين متقابلين مثل سؤال وجواب، وكل شخص إله أزراره.
class MathGame extends StatefulWidget {
  const MathGame({super.key, this.room, this.level = 0, this.bots});
  final RoomConn? room;
  final int level;
  final List<bool>? bots;

  @override
  State<MathGame> createState() => _MathState();
}

const _ice = Color(0xFF7DD3FC);
const _optColors = [Color(0xFF3B82F6), Color(0xFFFF9F1C), Color(0xFF2FBF71), Color(0xFFFF5C8A)];

class _MathState extends LoopState<MathGame> {
  late final Session<MathModel> session = widget.room != null
      ? OnlineSession<MathModel>(widget.room!)
      : LocalSession(
          MathModel(players: widget.bots?.length ?? 2, crazy: false, seed: DateTime.now().microsecondsSinceEpoch, level: widget.level),
          bots: widget.bots,
          level: widget.level,
        );

  MathModel get m => session.model;
  @override
  bool get ready => session is! OnlineSession || (session as OnlineSession).ready;
  bool get online => session.online;
  double endAt = 0, solvedAt = -10;
  bool showOver = false;

  bool isBot(int p) {
    final s = session;
    return s is LocalSession<MathModel> && s.isBot(p);
  }

  List<int> get humans => [for (var p = 0; p < m.players; p++) if (!isBot(p)) p];

  /// شخص واحد (أونلاين أو ضد الكمبيوتر): الشاشة كلها إله
  int get solo => online ? session.me : (humans.length == 1 ? humans.first : -1);
  bool get split => !online && humans.length > 1;

  Color _col(int p) {
    final r = widget.room;
    final seat = r != null && p < r.seats.length ? r.seats[p] : p;
    return C.players[seat % C.players.length];
  }

  @override
  void initState() {
    super.initState();
    Sfx.preload(const ['pop', 'gold', 'freeze', 'win', 'tick']);
  }

  @override
  void dispose() {
    session.dispose();
    super.dispose();
  }

  @override
  void restart() {
    if (online && !m.over) return;
    session.again();
  }

  @override
  void update(double dt) {
    session.update(dt);
    for (final e in session.takeEvents()) {
      switch (e['e']) {
        case 'q':
          Sfx.play('pop', volume: 0.45);
        case 'reveal':
          final p = e['p'] as int;
          if (p >= 0) {
            solvedAt = time;
            final mine = split ? !isBot(p) : p == solo;
            Sfx.play(mine ? 'gold' : 'pop', volume: mine ? 0.9 : 0.4);
            if (mine) Fx.mid();
          }
        case 'freeze':
          final p = e['p'] as int;
          if (split ? !isBot(p) : p == solo) {
            Sfx.play('freeze', volume: 0.7);
            Fx.hit();
          }
        case 'win':
          endAt = time;
          Sfx.play('win');
          Fx.big();
        case 'again':
          showOver = false;
          setState(() {});
      }
    }
    if (!ready) return;
    final shouldShow = m.over && time - endAt > 0.9;
    if (shouldShow != showOver) setState(() => showOver = shouldShow);
  }

  void _answer(int p, int a) {
    if (!ready || m.phase != 'ask' || paused || p < 0 || isBot(p) || m.isFrozen(p)) return;
    session.input(p, {'m': 'ans', 'a': a});
    Fx.tap();
  }

  @override
  Widget build(BuildContext context) {
    return GameScaffold(
      onPause: openPause,
      room: widget.room,
      child: !ready
          ? const NetWaiting()
          : Stack(
              children: [
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [lighten(kWorld['math']!, 0.1), darken(kWorld['math']!, 0.35)]),
                    ),
                  ),
                ),
                Positioned.fill(
                  child: ValueListenableBuilder<int>(
                    valueListenable: frame,
                    builder: (context, _, __) => m.counting ? const SizedBox() : (split ? _localView() : _soloView(solo)),
                  ),
                ),
                if (m.counting) Positioned.fill(child: Countdown(key: ValueKey('${m.startAt}'), paused: paused && !online, dual: split, onDone: () {})),
                if (online) NetBanner(session: session, players: m.players),
                if (showOver)
                  Positioned.fill(
                    child: ResultOverlay(
                      winner: m.winner,
                      scores: m.score,
                      dual: split && m.players == 2,
                      menuLabel: online ? 'الغرفة' : null,
                      onMenu: roomMenu(context, session),
                      session: session,
                      names: namesOf(session),
                      againLabel: againLabelOf(session),
                      footer: tourFooter(session),
                      onAgain: restart,
                    ),
                  ),
              ],
            ),
    );
  }

  // ------------------------------------------------------------ شخص واحد

  Widget _soloView(int me) {
    final short = MediaQuery.sizeOf(context).height < 680;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(kHudInset, short ? 8 : 12, 14, short ? 8 : 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _scores(),
            SizedBox(height: short ? 6 : 10),
            _timer(),
            Expanded(child: Center(child: FittedBox(fit: BoxFit.scaleDown, child: _question(big: true)))),
            _optionsGrid(me, height: short ? 64 : 84, font: short ? 26 : 32),
          ],
        ),
      ),
    );
  }

  Widget _scores() {
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 6,
      runSpacing: 6,
      children: [
        for (var p = 0; p < m.players; p++)
          if (!m.out[p])
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: m.isFrozen(p) ? const Color(0xFFE0F4FF) : Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: m.solver == p && m.phase == 'reveal' ? const Color(0xFFFFD34D) : _col(p), width: m.solver == p && m.phase == 'reveal' ? 3.5 : 1.5),
                boxShadow: [BoxShadow(color: alpha(_col(p), 0.5), offset: const Offset(0, 3))],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (m.isFrozen(p)) const Padding(padding: EdgeInsets.only(left: 3), child: Icon(Icons.ac_unit_rounded, size: 15, color: Color(0xFF0284C7))),
                  Text(seatLabel(session, p), style: body(13, weight: FontWeight.w800, color: L.ink)),
                  const SizedBox(width: 6),
                  // الرقم والهدف من اليسار لليمين حتى ما يطلع «10/0»
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('${m.score[p]}', style: display(19, color: _col(p))),
                        Text('/${MathModel.target}', style: body(11, color: L.muted)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
      ],
    );
  }

  Widget _timer() {
    final f = m.phase == 'ask' ? m.timeLeft / MathModel.askTime : 0.0;
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: LinearProgressIndicator(value: f, minHeight: 7, backgroundColor: alpha(Colors.white, 0.28), color: f < 0.3 ? const Color(0xFFFF4D6A) : const Color(0xFFFFD84D)),
    );
  }

  Widget _question({bool big = false}) {
    final solved = m.phase == 'reveal' && m.solver >= 0;
    final ans = m.opts.isEmpty ? '' : '${m.opts[m.correct]}';
    return Container(
      padding: EdgeInsets.symmetric(horizontal: big ? 30 : 16, vertical: big ? 18 : 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(big ? 26 : 18),
        border: Border.all(color: solved ? _col(m.solver) : const Color(0xFF0B4F72), width: big ? 4 : 3),
        boxShadow: [BoxShadow(color: alpha(Colors.black, 0.3), offset: Offset(0, big ? 6 : 4))],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(m.phase == 'reveal' ? '${m.q} = $ans' : '${m.q} = ؟', textDirection: TextDirection.ltr, style: display(big ? 46 : 26, color: L.ink)),
          if (m.phase == 'reveal')
            Text(solved ? '${seatLabel(session, m.solver)} +1' : 'لم يجب أحد', style: body(big ? 16 : 12, weight: FontWeight.w800, color: solved ? _col(m.solver) : L.muted)),
        ],
      ),
    );
  }

  Widget _option(int p, int a, {required double height, required double font}) {
    final frozen = p >= 0 && m.isFrozen(p);
    final wrong = p >= 0 && m.tried[p] == a;
    final reveal = m.phase == 'reveal' && a == m.correct;
    final c = _optColors[a];
    final bg = reveal ? const Color(0xFF2FBF71) : (wrong ? const Color(0xFFFFD6DB) : Colors.white);
    return Pressable(
      onTap: p < 0 || frozen || m.phase != 'ask' ? null : () => _answer(p, a),
      scale: 0.95,
      child: Container(
        height: height,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: frozen ? Color.lerp(bg, _ice, 0.55) : bg,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: reveal ? const Color(0xFF1F9A57) : c, width: 3),
          boxShadow: [BoxShadow(color: darken(c, 0.3), offset: const Offset(0, 5))],
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(m.opts.length > a ? '${m.opts[a]}' : '', textDirection: TextDirection.ltr, style: display(font, color: reveal ? Colors.white : L.ink)),
        ),
      ),
    );
  }

  Widget _optionsGrid(int p, {required double height, required double font}) {
    final frozen = p >= 0 && m.isFrozen(p);
    return Stack(
      children: [
        Column(
          children: [
            for (var r = 0; r < 2; r++)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  children: [
                    Expanded(child: _option(p, r * 2, height: height, font: font)),
                    const SizedBox(width: 10),
                    Expanded(child: _option(p, r * 2 + 1, height: height, font: font)),
                  ],
                ),
              ),
          ],
        ),
        if (frozen)
          Positioned.fill(
            child: IgnorePointer(
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  decoration: BoxDecoration(color: const Color(0xFF0284C7), borderRadius: BorderRadius.circular(16)),
                  child: Text('متجمّد! ${(m.frozen[p] - m.time).ceil()}', style: body(16, weight: FontWeight.w900, color: Colors.white)),
                ),
              ),
            ),
          ),
      ],
    );
  }

  // ------------------------------------------------------------ أكثر من شخص على الجهاز

  Widget _localView() {
    final hs = humans;
    final bottom = [for (var i = 0; i < hs.length; i++) if (i.isEven) hs[i]];
    final top = [for (var i = 0; i < hs.length; i++) if (i.isOdd) hs[i]];
    return Column(
      children: [
        Expanded(child: RotatedBox(quarterTurns: 2, child: _half(top))),
        Container(height: 46, color: alpha(Colors.black, 0.18), alignment: Alignment.center, child: _scoresLine()),
        Expanded(child: _half(bottom)),
      ],
    );
  }

  Widget _scoresLine() {
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        children: [
          for (var p = 0; p < m.players; p++) ...[
            Container(width: 10, height: 10, decoration: BoxDecoration(color: _col(p), shape: BoxShape.circle)),
            const SizedBox(width: 4),
            Text('${m.score[p]}', style: display(20, color: Colors.white)),
            const SizedBox(width: 14),
          ],
        ],
      ),
    );
  }

  Widget _half(List<int> ps) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _timer(),
          const SizedBox(height: 6),
          Center(child: FittedBox(fit: BoxFit.scaleDown, child: _question())),
          const SizedBox(height: 6),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final p in ps)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Column(
                        children: [
                          Text('${seatLabel(session, p)}: ${m.score[p]}', style: body(13, weight: FontWeight.w800, color: Colors.white)),
                          const SizedBox(height: 4),
                          Expanded(
                            child: LayoutBuilder(
                              builder: (context, box) {
                                final h = math.max(30.0, (box.maxHeight - 20) / 2);
                                return _optionsGrid(p, height: h, font: math.min(28, h * 0.5));
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// أيقونة اللعبة: لوح فيه عملية حسابية وصاعقة سرعة
class MathIcon extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final board = RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.1, h * 0.18, w * 0.8, h * 0.6), Radius.circular(w * 0.1));
    canvas.drawRRect(board.shift(Offset(0, h * 0.04)), Paint()..color = const Color(0x55000000));
    canvas.drawRRect(board, Paint()..color = Colors.white);
    final ink = Paint()
      ..strokeWidth = w * 0.055
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFF0B4F72);
    // + و × و =
    final c1 = Offset(w * 0.3, h * 0.48);
    canvas.drawLine(c1.translate(-w * 0.08, 0), c1.translate(w * 0.08, 0), ink);
    canvas.drawLine(c1.translate(0, -w * 0.08), c1.translate(0, w * 0.08), ink);
    final c2 = Offset(w * 0.52, h * 0.48);
    canvas.drawLine(c2.translate(-w * 0.06, -w * 0.06), c2.translate(w * 0.06, w * 0.06), ink..color = const Color(0xFFFF8A3D));
    canvas.drawLine(c2.translate(-w * 0.06, w * 0.06), c2.translate(w * 0.06, -w * 0.06), ink);
    final c3 = Offset(w * 0.73, h * 0.48);
    ink.color = const Color(0xFF2FBF71);
    canvas.drawLine(c3.translate(-w * 0.07, -w * 0.035), c3.translate(w * 0.07, -w * 0.035), ink);
    canvas.drawLine(c3.translate(-w * 0.07, w * 0.035), c3.translate(w * 0.07, w * 0.035), ink);
    // صاعقة
    final bolt = Path()
      ..moveTo(w * 0.62, h * 0.62)
      ..lineTo(w * 0.5, h * 0.8)
      ..lineTo(w * 0.58, h * 0.8)
      ..lineTo(w * 0.5, h * 0.96)
      ..lineTo(w * 0.7, h * 0.74)
      ..lineTo(w * 0.61, h * 0.74)
      ..lineTo(w * 0.68, h * 0.62)
      ..close();
    canvas.drawPath(bolt, Paint()..color = const Color(0xFFFFD34D));
    canvas.drawPath(bolt, Paint()..style = PaintingStyle.stroke..strokeWidth = w * 0.015..color = const Color(0xFFB8860B));
  }

  @override
  bool shouldRepaint(MathIcon old) => false;
}
