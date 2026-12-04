import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/draw.dart';
import '../core/fx.dart';
import '../core/loop.dart';
import '../core/sfx.dart';
import '../logic/memory_logic.dart';
import '../net/room.dart';
import '../net/session.dart';
import '../ui/kit.dart';
import '../ui/online.dart';
import '../ui/theme.dart';

/// ذاكرة الصور: كروت مقلوبة بالدور. نفس الشكل على الجهاز وبالغرفة وضد الكمبيوتر.
class MemoryGame extends StatefulWidget {
  const MemoryGame({super.key, this.room, this.level = 0, this.bots});
  final RoomConn? room;
  final int level;
  final List<bool>? bots;

  @override
  State<MemoryGame> createState() => _MemoryState();
}

/// ألوان الصور (4) — الشكل من 8
const _kindColors = [Color(0xFFE5484D), Color(0xFF3D8BFF), Color(0xFF2EB872), Color(0xFFFF8A3D)];

class _MemoryState extends LoopState<MemoryGame> {
  late final Session<MemoryModel> session = widget.room != null
      ? OnlineSession<MemoryModel>(widget.room!)
      : LocalSession(
          MemoryModel(players: widget.bots?.length ?? 2, crazy: false, seed: DateTime.now().microsecondsSinceEpoch, level: widget.level),
          bots: widget.bots,
          level: widget.level,
        );

  MemoryModel get m => session.model;
  @override
  bool get ready => session is! OnlineSession || (session as OnlineSession).ready;
  bool get online => session.online;

  bool isBot(int p) {
    final s = session;
    if (s is LocalSession<MemoryModel>) return s.isBot(p);
    return widget.room?.isBot(p) ?? false;
  }

  /// متى انقلب كل كارت (للحركة)، ومتى انلگى زوج
  final Map<int, double> flipAt = {};
  final Map<int, double> pairAt = {};
  String _sig = '';
  double endAt = 0;
  bool showOver = false;
  int _lastTick = -1;

  bool get myTurn => !m.over && (online ? m.turn == session.me : !isBot(m.turn));

  @override
  void initState() {
    super.initState();
    Sfx.preload(const ['pop', 'gold', 'clack', 'tick', 'win', 'whoosh']);
    Music.play('music_calm', volume: 0.2);
  }

  @override
  void dispose() {
    Music.stop();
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
        case 'flip':
          flipAt[e['i'] as int] = time;
          Sfx.play('pop', volume: 0.5);
        case 'pair':
          Sfx.play('gold');
          Fx.mid();
        case 'miss':
          Sfx.play('clack', volume: 0.4);
        case 'turn':
          for (var i = 0; i < m.cards.length; i++) {
            if (m.found[i] < 0 && !m.open.contains(i) && flipAt.containsKey(i)) flipAt[i] = time;
          }
        case 'win':
          endAt = time;
          Music.stop();
          Sfx.play('win');
          Fx.big();
        case 'again':
          flipAt.clear();
          pairAt.clear();
          showOver = false;
          Music.play('music_calm', volume: 0.2);
      }
    }
    if (!ready) return;
    // الأزواج اللي انلگت هسة (نعلّمها للحركة)
    for (var i = 0; i < m.found.length; i++) {
      if (m.found[i] >= 0 && !pairAt.containsKey(i)) pairAt[i] = time;
    }
    final sig = '${m.turn}|${m.phase}|${m.open}|${m.score}|${m.out}|${m.timeLeft.ceil()}|${m.cards.length}';
    if (sig != _sig) {
      _sig = sig;
      setState(() {});
    }
    if (myTurn && m.phase == 'play') {
      final left = m.timeLeft.ceil();
      if (left <= 5 && left > 0 && left != _lastTick) {
        _lastTick = left;
        Sfx.play('tick', volume: 0.45);
      }
    }
    final shouldShow = m.over && time - endAt > 1.2;
    if (shouldShow != showOver) setState(() => showOver = shouldShow);
  }

  void _tap(int i) {
    if (!ready || paused || !myTurn || !m.canFlip(i)) return;
    session.input(online ? session.me : m.turn, {'a': 'flip', 'i': i});
    Fx.tap();
  }

  Color _col(int p) {
    final r = widget.room;
    final seat = r != null && p < r.seats.length ? r.seats[p] : p;
    return C.players[seat % C.players.length];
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
                padding: const EdgeInsets.fromLTRB(kHudInset, 8, 10, 10),
                child: Column(
                  children: [
                    _players(),
                    const SizedBox(height: 8),
                    _status(),
                    const SizedBox(height: 8),
                    Expanded(child: _grid()),
                  ],
                ),
              ),
            ),
          if (online) NetBanner(session: session, players: m.players),
          if (showOver)
            Positioned.fill(
              child: ResultOverlay(
                winner: m.winner,
                scores: m.score,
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

  Widget _players() {
    return Row(
      children: [
        for (var p = 0; p < m.players; p++)
          Expanded(
            child: Opacity(
              opacity: m.out[p] ? 0.35 : 1,
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 3),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                decoration: BoxDecoration(
                  color: p == m.turn && !m.over ? lighten(_col(p), 0.82) : Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: _col(p), width: p == m.turn && !m.over ? 3 : 1.5),
                  boxShadow: [BoxShadow(color: darken(_col(p), 0.35), offset: const Offset(0, 3))],
                ),
                child: Column(
                  children: [
                    Text(seatLabel(session, p), maxLines: 1, overflow: TextOverflow.ellipsis, style: body(12, weight: FontWeight.w800, color: L.ink)),
                    Text('${m.score[p]}', style: display(20, color: _col(p))),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _status() {
    String t;
    if (m.over) {
      t = 'انتهت!';
    } else if (isBot(m.turn)) {
      t = '${seatLabel(session, m.turn)} يفكّر...';
    } else if (myTurn) {
      t = online || (widget.bots?.where((b) => !b).length ?? 2) == 1
          ? (m.open.length == 1 ? 'اقلب الكارت الثاني' : 'دورك: اقلب كارتين')
          : 'دور ${seatLabel(session, m.turn)}: اقلب كارتين';
    } else {
      t = 'دور ${seatLabel(session, m.turn)}';
    }
    return Column(
      children: [
        Text(t, style: body(16, weight: FontWeight.w800, color: Colors.white)),
        const SizedBox(height: 4),
        SizedBox(height: 6, width: 200, child: CustomPaint(painter: _TimerBar(this))),
        const SizedBox(height: 2),
        Text('باقي ${m.left} زوج', style: body(12, weight: FontWeight.w700, color: alpha(Colors.white, 0.85))),
      ],
    );
  }

  Widget _grid() {
    final side = m.side;
    return LayoutBuilder(builder: (context, box) {
      // كروت طولية مثل ورق اللعب حتى تملي الشاشة الطويلة (لحد 1.3 من عرضها)
      final cell = math.min(box.maxWidth / side, box.maxHeight / side);
      final ch = math.min(cell * 1.3, box.maxHeight / side);
      final grid = SizedBox(
        width: cell * side,
        height: ch * side,
        child: Stack(
          children: [
            for (var i = 0; i < m.cards.length; i++)
              Positioned(
                left: (i % side) * cell,
                top: (i ~/ side) * ch,
                width: cell,
                height: ch,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _tap(i),
                  child: Padding(
                    padding: EdgeInsets.all(cell * 0.05),
                    child: CustomPaint(painter: _CardPainter(this, i)),
                  ),
                ),
              ),
          ],
        ),
      );
      // 8×8 على التلفون صغير: تكبير بإصبعين
      return Center(
        child: side >= 8 ? InteractiveViewer(maxScale: 2.5, child: grid) : grid,
      );
    });
  }
}

class _TimerBar extends CustomPainter {
  _TimerBar(this.s) : super(repaint: s.frame);
  final _MemoryState s;

  @override
  void paint(Canvas canvas, Size size) {
    final r = RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(size.height / 2));
    canvas.drawRRect(r, Paint()..color = alpha(Colors.white, 0.3));
    if (s.m.phase != 'play' || s.m.over) return;
    final f = (s.m.timeLeft / MemoryModel.turnTime).clamp(0.0, 1.0);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, size.width * f, size.height), Radius.circular(size.height / 2)),
      Paint()..color = f < 0.25 ? const Color(0xFFE5484D) : const Color(0xFFFFD34D),
    );
  }

  @override
  bool shouldRepaint(_TimerBar old) => true;
}

/// كارت: ظهره بلون عالم اللعبة، ووجهه أبيض بيه صورة. ينقلب بحركة (يضيق ويرجع).
class _CardPainter extends CustomPainter {
  _CardPainter(this.s, this.i) : super(repaint: s.frame);
  final _MemoryState s;
  final int i;

  @override
  void paint(Canvas canvas, Size size) {
    final m = s.m;
    if (i >= m.cards.length) return;
    final faceUp = m.found[i] >= 0 || m.open.contains(i);
    final kind = m.cards[i];
    final t = ((s.time - (s.flipAt[i] ?? -10)) / 0.22).clamp(0.0, 1.0);
    // نص الحركة الأول يضيق بالوجه القديم، والثاني يتسع بالجديد
    final showFace = t < 0.5 ? !faceUp : faceUp;
    final sx = (t < 0.5 ? 1 - t * 2 : (t - 0.5) * 2).clamp(0.06, 1.0);
    final found = m.found[i] >= 0;
    final pt = (s.time - (s.pairAt[i] ?? -10)).clamp(0.0, 0.5);
    final pop = found && pt < 0.5 ? 1 + math.sin(pt / 0.5 * math.pi) * 0.12 : 1.0;
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(sx * pop, pop);
    canvas.translate(-size.width / 2, -size.height / 2);
    final r = RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(size.width * 0.16));
    final edge = size.height * 0.07;
    final world = kWorld['memory']!;
    if (!showFace || kind < 0) {
      canvas.drawRRect(r.shift(Offset(0, edge)), Paint()..color = darken(world, 0.45));
      canvas.drawRRect(r, Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [lighten(world, 0.2), world]).createShader(r.outerRect));
      canvas.drawRRect(r.deflate(size.width * 0.1), Paint()..style = PaintingStyle.stroke..strokeWidth = math.max(1, size.width * 0.04)..color = alpha(Colors.white, 0.35));
      // نقشة: معيّنات صغيرة ونجمة بالنص
      final dot = Paint()..color = alpha(Colors.white, 0.14);
      final step = size.width * 0.22;
      for (var y = step * 0.9; y < size.height - step * 0.5; y += step) {
        for (var x = step * 0.9; x < size.width - step * 0.5; x += step) {
          final c = Offset(x, y);
          final d = step * 0.16;
          canvas.drawPath(Path()..moveTo(c.dx, c.dy - d)..lineTo(c.dx + d, c.dy)..lineTo(c.dx, c.dy + d)..lineTo(c.dx - d, c.dy)..close(), dot);
        }
      }
      final c = size.center(Offset.zero);
      canvas.drawCircle(c, size.width * 0.2, Paint()..color = alpha(Colors.white, 0.92));
      final star = Path();
      for (var k = 0; k < 10; k++) {
        final a = -math.pi / 2 + k * math.pi / 5;
        final rr = k.isEven ? size.width * 0.13 : size.width * 0.06;
        final pt = c + Offset(math.cos(a), math.sin(a)) * rr;
        k == 0 ? star.moveTo(pt.dx, pt.dy) : star.lineTo(pt.dx, pt.dy);
      }
      canvas.drawPath(star..close(), Paint()..color = const Color(0xFFFFC83D));
    } else {
      final owner = m.found[i];
      final ring = owner >= 0 ? s._col(owner) : const Color(0xFFFFD34D);
      canvas.drawRRect(r.shift(Offset(0, edge)), Paint()..color = darken(ring, 0.35));
      canvas.drawRRect(r, Paint()..color = Colors.white);
      canvas.drawRRect(r.deflate(1), Paint()..style = PaintingStyle.stroke..strokeWidth = math.max(2, size.width * 0.06)..color = ring);
      paintKind(canvas, size.center(Offset.zero), size.width * 0.3, kind);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CardPainter old) => true;
}

/// صورة رقم [k]: شكل (k % 8) بلون (k ~/ 8)
void paintKind(Canvas canvas, Offset c, double r, int k) {
  final col = _kindColors[(k ~/ 8) % _kindColors.length];
  final fill = Paint()..color = col;
  final shade = Paint()..color = darken(col, 0.3);
  Path star(int n, double inner) {
    final p = Path();
    for (var i = 0; i < n * 2; i++) {
      final a = -math.pi / 2 + i * math.pi / n;
      final rr = i.isEven ? r : r * inner;
      final pt = c + Offset(math.cos(a), math.sin(a)) * rr;
      i == 0 ? p.moveTo(pt.dx, pt.dy) : p.lineTo(pt.dx, pt.dy);
    }
    return p..close();
  }

  Path shape;
  switch (k % 8) {
    case 0:
      shape = Path()..addOval(Rect.fromCircle(center: c, radius: r));
    case 1:
      shape = Path()..addRRect(RRect.fromRectAndRadius(Rect.fromCircle(center: c, radius: r * 0.88), Radius.circular(r * 0.2)));
    case 2:
      shape = Path()
        ..moveTo(c.dx, c.dy - r)
        ..lineTo(c.dx + r * 0.95, c.dy + r * 0.75)
        ..lineTo(c.dx - r * 0.95, c.dy + r * 0.75)
        ..close();
    case 3:
      shape = star(5, 0.45);
    case 4:
      // قلب
      shape = Path()
        ..moveTo(c.dx, c.dy + r * 0.85)
        ..cubicTo(c.dx - r * 1.4, c.dy - r * 0.1, c.dx - r * 0.6, c.dy - r * 1.1, c.dx, c.dy - r * 0.35)
        ..cubicTo(c.dx + r * 0.6, c.dy - r * 1.1, c.dx + r * 1.4, c.dy - r * 0.1, c.dx, c.dy + r * 0.85)
        ..close();
    case 5:
      shape = Path()
        ..moveTo(c.dx, c.dy - r)
        ..lineTo(c.dx + r * 0.75, c.dy)
        ..lineTo(c.dx, c.dy + r)
        ..lineTo(c.dx - r * 0.75, c.dy)
        ..close();
    case 6:
      // هلال
      shape = Path.combine(
        PathOperation.difference,
        Path()..addOval(Rect.fromCircle(center: c, radius: r)),
        Path()..addOval(Rect.fromCircle(center: c.translate(r * 0.45, -r * 0.2), radius: r * 0.82)),
      );
    default:
      // زائد
      final a = r * 0.36;
      shape = Path()
        ..addRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: c, width: r * 2, height: a * 2), Radius.circular(a * 0.5)))
        ..addRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: c, width: a * 2, height: r * 2), Radius.circular(a * 0.5)));
  }
  canvas.drawPath(shape.shift(Offset(0, r * 0.1)), shade);
  canvas.drawPath(shape, fill);
  canvas.drawCircle(c.translate(-r * 0.3, -r * 0.35), r * 0.14, Paint()..color = alpha(Colors.white, 0.6));
}

class _Backdrop extends StatelessWidget {
  const _Backdrop();

  @override
  Widget build(BuildContext context) => RepaintBoundary(child: CustomPaint(painter: _BackdropPainter()));
}

class _BackdropPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) => paintWorld(canvas, Offset.zero & size, kWorld['memory']!);

  @override
  bool shouldRepaint(_BackdropPainter old) => false;
}

/// أيقونة اللعبة: كارتين مكشوفات (نفس الصورة) وكارت مقلوب
class MemoryIcon extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    void card(Offset at, double rot, int kind) {
      canvas.save();
      canvas.translate(at.dx, at.dy);
      canvas.rotate(rot);
      final r = RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: w * 0.34, height: h * 0.44), Radius.circular(w * 0.05));
      canvas.drawRRect(r.shift(Offset(0, h * 0.025)), Paint()..color = const Color(0x55000000));
      if (kind < 0) {
        canvas.drawRRect(r, Paint()..color = const Color(0xFF3F2FB8));
        canvas.drawRRect(r.deflate(w * 0.03), Paint()..style = PaintingStyle.stroke..strokeWidth = w * 0.012..color = const Color(0x88FFFFFF));
      } else {
        canvas.drawRRect(r, Paint()..color = Colors.white);
        paintKind(canvas, Offset.zero, w * 0.1, kind);
      }
      canvas.restore();
    }

    card(Offset(w * 0.5, h * 0.42), 0, -1);
    card(Offset(w * 0.26, h * 0.58), -0.25, 4);
    card(Offset(w * 0.74, h * 0.58), 0.25, 4);
  }

  @override
  bool shouldRepaint(MemoryIcon old) => false;
}
