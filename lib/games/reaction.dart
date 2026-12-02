import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/draw.dart';
import '../core/fx.dart';
import '../core/profile.dart';
import '../core/loop.dart';
import '../logic/reaction_logic.dart';
import '../net/room.dart';
import '../net/session.dart';
import '../ui/kit.dart';
import '../ui/online.dart';
import '../ui/theme.dart';

/// أسرع إصبع: 2-4 لاعبين. القواعد بـ ReactionModel (نفسها بالسيرفر).
class ReactionGame extends StatefulWidget {
  const ReactionGame({super.key, required this.players, this.room, this.level = 1, this.bots});
  final int players;

  /// على نفس الجهاز: المستوى ومقاعد الكمبيوتر (من شاشة البداية)
  final int level;
  final List<bool>? bots;
  final RoomConn? room;

  @override
  State<ReactionGame> createState() => _ReactionState();
}

class _Zone {
  const _Zone(this.rect, this.flip);
  final Rect rect;
  final bool flip;
}

class _ReactionState extends LoopState<ReactionGame> {
  late final Session<ReactionModel> session = widget.room != null
      ? OnlineSession<ReactionModel>(widget.room!)
      : LocalSession(ReactionModel(players: widget.players, crazy: false, seed: DateTime.now().microsecondsSinceEpoch, level: widget.level),
          bots: widget.bots, level: widget.level);

  bool isBot(int p) {
    final s = session;
    if (s is LocalSession<ReactionModel>) return s.isBot(p);
    return false;
  }

  ReactionModel get m => session.model;
  @override
  bool get ready => session is! OnlineSession || (session as OnlineSession).ready;
  bool get online => session.online;

  Size size = Size.zero;
  double endAt = 0;
  bool showOver = false;

  int get n => ready ? m.players : widget.players;

  // الرسام يقرا هذني
  GamePhase get phase => !ready || m.counting ? GamePhase.countdown : (showOver ? GamePhase.over : GamePhase.play);
  int get rs => m.rs;
  List<int> get score => m.score;
  List<bool> get fouled => m.fouled;
  int get roundWinner => m.roundWinner;
  int get reactionMs => m.reactionMs;
  bool get wonByFoul => m.wonByFoul;
  double get goAt => m.goAt;
  double get gt => m.time;

  /// أي لاعب بأي مربع. أونلاين: آني دائماً بالمربع الأول (تحت) وكل شي مو مقلوب.
  List<int> get order {
    if (!online || session.me < 0) return [for (var i = 0; i < n; i++) i];
    final me = session.me;
    return [me, for (var i = 0; i < n; i++) if (i != me) i];
  }

  String nameOfPlayer(int p) => seatLabel(session, p);

  List<_Zone> zones(Size s) {
    final w = s.width, h = s.height;
    // النص الفوق مقلوب للشخص اللي گاعد مقابل، بس الكمبيوتر ما يحتاج (نخليه مقروء إلي)
    bool fl(int p) => !online && !isBot(p);
    if (n == 2) {
      return [
        _Zone(Rect.fromLTWH(0, h / 2, w, h / 2), false),
        _Zone(Rect.fromLTWH(0, 0, w, h / 2), fl(1)),
      ];
    }
    final q = [
      _Zone(Rect.fromLTWH(w / 2, h / 2, w / 2, h / 2), false),
      _Zone(Rect.fromLTWH(0, 0, w / 2, h / 2), fl(1)),
      _Zone(Rect.fromLTWH(0, h / 2, w / 2, h / 2), false),
      _Zone(Rect.fromLTWH(w / 2, 0, w / 2, h / 2), fl(3)),
    ];
    return q.sublist(0, n);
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
        case 'go':
          Fx.hit();
        case 'tap':
          Fx.mid();
          // أسرع استجابة (ألقاب الملف الشخصي)
          if (!online || e['p'] == session.me) Profile.I.recordReaction((e['ms'] as num).toInt());
        case 'foul':
          Fx.hit();
        case 'win':
          endAt = time;
          Fx.big();
        case 'again':
          showOver = false;
          setState(() {});
      }
    }
    if (!ready) return;
    final shouldShow = m.over && time - endAt > 0.6;
    if (shouldShow != showOver) setState(() => showOver = shouldShow);
  }

  void _down(PointerDownEvent e) {
    if (!ready || m.counting || m.over || paused) return;
    if (online) {
      if (session.me >= 0) session.input(session.me, {'m': 'tap'});
      return;
    }
    final zs = zones(size);
    var p = -1;
    for (var i = 0; i < zs.length; i++) {
      if (zs[i].rect.contains(e.localPosition)) p = i;
    }
    if (p < 0 || isBot(p)) return;
    session.input(p, {'m': 'tap'});
  }

  @override
  Widget build(BuildContext context) {
    return GameScaffold(
      onPause: openPause,
      room: widget.room,
      // شخصين وجهاً لوجه على نفس الجهاز: الزر بنص الحافة (المكان المحايد)
      splitScreen: !online && [for (var p = 0; p < n; p++) if (!isBot(p)) p].length > 1,
      child: LayoutBuilder(builder: (context, box) {
        size = box.biggest;
        if (!ready) return const NetWaiting();
        return Stack(
          children: [
            Positioned.fill(
              child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: _down,
                child: CustomPaint(painter: _ReactionPainter(this)),
              ),
            ),
            if (m.counting)
              Positioned.fill(
                child: Countdown(
                  key: ValueKey('${m.startAt}'),
                  paused: paused && !online,
                  dual: !online,
                  onDone: () {},
                ),
              ),
            if (online) NetBanner(session: session, players: n),
            if (showOver)
              Positioned.fill(
                child: ResultOverlay(
                  winner: m.winner,
                  scores: m.score,
                  dual: !online,
                  menuLabel: online ? 'الغرفة' : null,
                  onMenu: roomMenu(context, session),
                  session: session,
                  againLabel: againLabelOf(session),
                  footer: tourFooter(session),
                  names: namesOf(session),
                  onAgain: restart,
                ),
              ),
          ],
        );
      }),
    );
  }
}

class _ReactionPainter extends CustomPainter {
  _ReactionPainter(this.s) : super(repaint: s.frame);
  final _ReactionState s;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final zs = s.zones(size);
    final playing = s.phase == GamePhase.play;

    paintWorld(canvas, Offset.zero & size, kWorld['reaction']!);

    final ord = s.order;
    for (var zi = 0; zi < zs.length; zi++) {
      final z = zs[zi];
      final i = ord[zi];
      final col = C.players[i];
      final isWin = s.rs == ReactionModel.roundEnd && s.roundWinner == i;
      final go = playing && s.rs == ReactionModel.go && !s.fouled[i];
      final r = z.rect.deflate(6);
      final rr = RRect.fromRectAndRadius(r, const Radius.circular(28));

      // لوحة الجهاز: معدن غامق بلون اللاعب، بحافة سفلية وبراغي بالزوايا
      final panel = col;
      canvas.drawRRect(rr.shift(const Offset(0, 6)), Paint()..color = darken(col, 0.35));
      canvas.drawRRect(
        rr,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [lighten(panel, 0.22), panel, darken(panel, 0.1)],
          ).createShader(r),
      );
      // إطار أبيض داخلي وبقع لمعان ناعمة
      canvas.drawRRect(rr.deflate(7), Paint()..style = PaintingStyle.stroke..strokeWidth = 3..color = alpha(Colors.white, 0.4));
      canvas.save();
      canvas.clipRRect(rr);
      canvas.drawOval(Rect.fromLTWH(r.left - r.width * 0.2, r.top - r.height * 0.3, r.width * 1.4, r.height * 0.5), Paint()..color = alpha(Colors.white, 0.1));
      canvas.restore();
      for (final pt in [r.topLeft + const Offset(16, 16), r.topRight + const Offset(-16, 16), r.bottomLeft + const Offset(16, -16), r.bottomRight + const Offset(-16, -16)]) {
        canvas.drawCircle(pt, 4.5, Paint()..color = darken(panel, 0.25));
        canvas.drawCircle(pt.translate(-1, -1), 3, Paint()..color = alpha(Colors.white, 0.6));
      }

      final c = r.center;
      canvas.save();
      canvas.translate(c.dx, c.dy);
      if (z.flip) canvas.rotate(math.pi);
      final half = r.height / 2;
      final small = n4(s.n);

      // الزر الكبير (مثل أزرار الأركيد)
      final R = math.min(r.width, r.height) * 0.24;
      final bc = Offset(0, half * 0.06);
      var dome = lighten(col, 0.42);
      var glow = 0.0;
      if (isWin) {
        final k = 0.5 + 0.5 * math.sin(s.time * 14);
        dome = Color.lerp(const Color(0xFFFFD84D), const Color(0xFFFFF1A0), k)!;
        glow = 0.6 + 0.4 * k;
      } else if (s.fouled[i]) {
        dome = const Color(0xFFB9BECD);
      } else if (go) {
        dome = const Color(0xFFFFFFFF);
        glow = 1;
      }
      // الحلقة السودة والقاعدة
      canvas.drawCircle(bc.translate(0, R * 0.14), R * 1.28, Paint()..color = darken(col, 0.4));
      canvas.drawCircle(bc, R * 1.28, Paint()..color = const Color(0xFFF6F8FF));
      canvas.drawCircle(bc, R * 1.12, Paint()..color = darken(col, 0.3));
      if (glow > 0) softGlow(canvas, bc, R * 1.15, alpha(const Color(0xFFFFE066), 0.75 * glow), R * 0.7);
      // سماكة الزر
      canvas.drawCircle(bc.translate(0, R * 0.14), R, Paint()..color = darken(dome, 0.3));
      // القبة اللامعة
      canvas.drawCircle(
        bc,
        R,
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(-0.3, -0.45),
            colors: [lighten(dome, 0.35), dome, darken(dome, 0.15)],
            stops: const [0, 0.55, 1],
          ).createShader(Rect.fromCircle(center: bc, radius: R)),
      );
      canvas.drawOval(Rect.fromCenter(center: bc.translate(-R * 0.22, -R * 0.45), width: R * 0.9, height: R * 0.42), Paint()..color = alpha(Colors.white, 0.35));
      if (s.fouled[i] && playing) {
        final xw = R * 0.35;
        final xp = Paint()
          ..color = alpha(Colors.white, 0.8)
          ..strokeWidth = R * 0.14
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(bc.translate(-xw, -xw), bc.translate(xw, xw), xp);
        canvas.drawLine(bc.translate(xw, -xw), bc.translate(-xw, xw), xp);
      }

      // النص فوق الزر
      String label = '';
      var lc = alpha(Colors.white, 0.95);
      var ls = small ? 26.0 : 36.0;
      if (playing) {
        if (s.fouled[i]) {
          label = 'مبكّر!';
          lc = alpha(Colors.white, 0.8);
        } else if (isWin) {
          label = s.wonByFoul ? 'فزت!' : 'فزت! ${s.reactionMs} ms';
          lc = Colors.white;
        } else if (s.rs == ReactionModel.go) {
          label = 'اضغط!';
          lc = Colors.white;
          ls = small ? 32.0 : 44.0;
        } else if (s.rs == ReactionModel.waiting || s.rs == ReactionModel.decoy) {
          label = 'انتظر...';
          lc = alpha(Colors.white, 0.85);
        }
      }
      if (label.isNotEmpty) {
        final ly = math.max(-half + ls * 0.7, bc.dy - R * 1.25 - ls * 0.75);
        paintText(canvas, label, Offset(0, ly), size: ls, color: lc, maxWidth: r.width - 24, shadows: const [Shadow(color: Color(0x66000000), offset: Offset(0, 2))]);
      }

      // النقاط: لمبات صغيرة تحت الزر
      const dotsCount = ReactionModel.target;
      final dr = small ? 6.5 : 8.5;
      final gap = dr * 2.9;
      final startX = -gap * (dotsCount - 1) / 2;
      final dy = math.min(half - (small ? 40 : 50), bc.dy + R * 1.25 + dr * 2.6);
      for (var d = 0; d < dotsCount; d++) {
        final p = Offset(startX + d * gap, dy);
        canvas.drawCircle(p, dr + 2.5, Paint()..color = const Color(0xFFF6F8FF));
        if (d < s.score[i]) {
          softGlow(canvas, p, dr, alpha(const Color(0xFFFFD84D), 0.9), dr * 0.7);
          canvas.drawCircle(p, dr, Paint()..color = const Color(0xFFFFC21F));
          canvas.drawCircle(p.translate(-dr * 0.3, -dr * 0.3), dr * 0.32, Paint()..color = alpha(Colors.white, 0.85));
        } else {
          canvas.drawCircle(p, dr, Paint()..color = alpha(darken(col, 0.3), 0.55));
        }
      }
      // الاسم بشريط
      final ny = half - (small ? 18 : 22);
      paintText(canvas, s.nameOfPlayer(i), Offset(0, ny), size: small ? 14.0 : 17.0, family: kFont, weight: FontWeight.w800, color: Colors.white, shadows: const [Shadow(color: Color(0x55000000), offset: Offset(0, 1.5))]);
      canvas.restore();
    }

    // المنطقة الفارغة لما يكونون 3
    if (s.n == 3) {
      final r = Rect.fromLTWH(w / 2, 0, w / 2, h / 2).deflate(5);
      canvas.drawRRect(RRect.fromRectAndRadius(r, const Radius.circular(26)), Paint()..color = alpha(Colors.white, 0.03));
      paintText(canvas, 'لمّة', r.center, size: 40, color: alpha(Colors.white, 0.08), flip: true);
    }

    // الإشارة بالنص: ضوء مرور (أحمر انتظر، برتقالي خدعة، أخضر اضغط)
    final c = Offset(w / 2, h / 2);
    final R = math.min(w, h) * 0.075;
    final lamps = [const Color(0xFFFF4D6A), const Color(0xFFFF9F1C), C.go];
    var on = -1;
    if (playing) {
      on = switch (s.rs) {
        ReactionModel.waiting => 0,
        ReactionModel.decoy => 1,
        ReactionModel.go => 2,
        _ => -1,
      };
    }
    final hw = R * 3.4, hh = R * 1.25;
    final house = RRect.fromRectAndRadius(Rect.fromCenter(center: c, width: hw * 2, height: hh * 2), Radius.circular(hh));
    canvas.drawRRect(house.shift(const Offset(0, 6)), Paint()..color = alpha(Colors.black, 0.4));
    canvas.drawRRect(house.inflate(4), Paint()..color = Colors.white);
    canvas.drawRRect(house, Paint()..color = const Color(0xFF2B3252));
    for (var k = 0; k < 3; k++) {
      final lc = Offset(c.dx + (k - 1) * R * 2.25, c.dy);
      final lit = k == on;
      final colr = lit ? lamps[k] : darken(lamps[k], 0.7);
      if (lit) {
        final pulse = k == 2 ? 1.0 : 0.6 + 0.4 * math.sin(s.time * 6);
        softGlow(canvas, lc, R, alpha(lamps[k], 0.8 * pulse), R * 0.8);
        if (k == 2) {
          final t = s.gt - s.goAt;
          for (var q = 0; q < 2; q++) {
            final tt = ((t * 1.6) + q / 2) % 1.0;
            canvas.drawCircle(lc, R * (1 + tt * 2.2), Paint()..style = PaintingStyle.stroke..strokeWidth = 4..color = alpha(lamps[k], 0.6 * (1 - tt)));
          }
        }
      }
      canvas.drawCircle(
        lc,
        R,
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(-0.3, -0.35),
            colors: [lighten(colr, lit ? 0.35 : 0.08), colr],
          ).createShader(Rect.fromCircle(center: lc, radius: R)),
      );
      canvas.drawCircle(lc.translate(-R * 0.3, -R * 0.35), R * 0.22, Paint()..color = alpha(Colors.white, lit ? 0.7 : 0.15));
    }
    // نهاية الجولة: الحلقة بلون الفايز
    if (playing && s.rs == ReactionModel.roundEnd && s.roundWinner >= 0) {
      canvas.drawRRect(house.inflate(4), Paint()..style = PaintingStyle.stroke..strokeWidth = 4..color = C.players[s.roundWinner]);
    }
  }

  bool n4(int n) => n > 2;

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}
