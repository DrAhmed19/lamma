import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../core/draw.dart';
import '../core/fit.dart';
import '../core/fx.dart';
import '../core/loop.dart';
import '../core/skins.dart';
import '../core/sfx.dart';
import '../logic/soccer_logic.dart';
import '../net/room.dart';
import '../net/session.dart';
import '../ui/kit.dart';
import '../ui/online.dart';
import '../ui/theme.dart';

/// كرة قدم صغيرة: 1 ضد 1 أو 2 ضد 2، ملعب من فوق. القواعد والفيزياء بـ SoccerModel (نفسها بالسيرفر).
/// فريقي دائماً تحت (أونلاين الفريق الثاني تنقلب شاشته). على نفس الجهاز كل لاعب يتحكم من جهته.
class SoccerGame extends StatefulWidget {
  const SoccerGame({super.key, this.room, this.level = 0, this.bots});
  final RoomConn? room;
  final int level;
  final List<bool>? bots;

  @override
  State<SoccerGame> createState() => _SoccerState();
}

const _teamNames = ['الفريق الأحمر', 'الفريق الأزرق'];

class _SoccerState extends LoopState<SoccerGame> {
  late final Session<SoccerModel> session = widget.room != null
      ? OnlineSession<SoccerModel>(widget.room!)
      : LocalSession(
          SoccerModel(players: widget.bots?.length ?? 2, crazy: false, seed: DateTime.now().microsecondsSinceEpoch, level: widget.level),
          bots: widget.bots,
          level: widget.level,
        );

  SoccerModel get m => session.model;
  @override
  bool get ready => session is! OnlineSession || (session as OnlineSession).ready;
  bool get online => session.online;
  int get n => m.players;

  bool isBot(int p) {
    final s = session;
    return s is LocalSession<SoccerModel> && s.isBot(p);
  }

  /// أونلاين: الفريق الثاني تنقلب شاشته حتى يكون تحت
  bool get flipped => online && session.me >= 0 && SoccerModel.teamOf(session.me) == 1;

  Size size = Size.zero;
  Rect field = Rect.zero;
  double fw = 1;
  ui.Picture? pitchPic;
  String pitchKey = '';

  final owners = <int, int>{};
  late final fingerX = List.filled(4, 0.0), fingerY = List.filled(4, 0.0);
  late final grabX = List.filled(4, 0.0), grabY = List.filled(4, 0.0);
  late final targetX = List.filled(4, 0.0), targetY = List.filled(4, 0.0);
  late final active = List.filled(4, false);
  double _lastSend = 0, _sentX = -9, _sentY = -9;

  final trail = <Offset>[];
  double goalAt = -10, endAt = 0;
  int lastScorer = -1;
  bool showOver = false;
  String _hud = '';

  Color colorOf(int p) {
    final r = widget.room;
    final seat = r != null && p < r.seats.length ? r.seats[p] : p;
    return C.players[seat % C.players.length];
  }

  Color teamColor(int t) => C.players[t];

  Offset toScreen(double x, double y) {
    final fx = flipped ? 1 - x : x, fy = flipped ? SoccerModel.h - y : y;
    return Offset(field.left + fx * fw, field.top + fy * fw);
  }

  Offset toLogic(Offset s) {
    var x = (s.dx - field.left) / fw, y = (s.dy - field.top) / fw;
    if (flipped) {
      x = 1 - x;
      y = SoccerModel.h - y;
    }
    return Offset(x, y);
  }

  Offset ballPos() => toScreen(session.lerp((m) => m.bx), session.lerp((m) => m.by));

  Offset playerPos(int p) {
    if (online && p == session.me && active[p]) return toScreen(m.cx(targetX[p]), m.cy(targetY[p]));
    return toScreen(session.lerp((m) => m.px[p]), session.lerp((m) => m.py[p]));
  }

  void _layout(Size s) {
    if (s.width <= 0 || s.height <= 0) return;
    size = s;
    field = fitField(s, 1 / SoccerModel.h, margin: 18);
    fw = field.width;
  }

  @override
  void initState() {
    super.initState();
    Sfx.preload(const ['hit', 'tada', 'win', 'clack']);
  }

  @override
  void dispose() {
    pitchPic?.dispose();
    session.dispose();
    super.dispose();
  }

  @override
  void restart() {
    if (online && !m.over) return;
    session.again();
  }

  /// على نفس الجهاز: كل لاعب بجهته من الشاشة (الفريق الأحمر تحت)
  int _playerOf(Offset local) {
    if (online) return session.me;
    final bottom = local.dy > field.center.dy;
    if (n == 2) return bottom ? 0 : 1;
    final left = local.dx < field.center.dx;
    return bottom ? (left ? 0 : 2) : (left ? 3 : 1);
  }

  void _send(int p, {bool force = false}) {
    final x = targetX[p], y = targetY[p];
    if (!online) {
      session.input(p, {'m': 'pad', 'x': x, 'y': y});
      return;
    }
    if (!force && (time - _lastSend < 0.033 || (x - _sentX).abs() + (y - _sentY).abs() < 0.002)) return;
    _lastSend = time;
    _sentX = x;
    _sentY = y;
    session.input(p, {'m': 'pad', 'x': double.parse(x.toStringAsFixed(4)), 'y': double.parse(y.toStringAsFixed(4))});
  }

  @override
  void update(double dt) {
    session.update(dt);
    for (final e in session.takeEvents()) {
      switch (e['e']) {
        case 'kick':
          final i = (e['i'] as num).toDouble();
          Sfx.play('hit', volume: (0.25 + i * 0.15).clamp(0.2, 0.9));
          i > 2 ? Fx.mid() : Fx.tap();
        case 'save':
          Sfx.play('clack', volume: 0.6);
        case 'goal':
          lastScorer = e['p'] as int;
          goalAt = time;
          trail.clear();
          Sfx.play('tada');
          Fx.big();
        case 'golden':
          Sfx.play('clack');
        case 'win':
          endAt = time;
          Sfx.play('win');
        case 'again':
          showOver = false;
          lastScorer = -1;
          trail.clear();
          setState(() {});
      }
    }
    if (!ready) return;
    for (var p = 0; p < n; p++) {
      if (!active[p]) continue;
      final f = math.exp(-dt * 10);
      grabX[p] *= f;
      grabY[p] *= f;
      targetX[p] = fingerX[p] + grabX[p];
      targetY[p] = fingerY[p] + grabY[p];
      _send(p);
    }
    if (m.counting || m.over) {
      trail.clear();
    } else {
      trail.add(ballPos());
      if (trail.length > 8) trail.removeAt(0);
    }
    final hud = '${m.goals}|${m.clock.ceil()}|${m.golden}|${m.counting}';
    if (hud != _hud) setState(() => _hud = hud);
    final shouldShow = m.over && time - endAt > 0.8;
    if (shouldShow != showOver) setState(() => showOver = shouldShow);
  }

  void _down(PointerDownEvent e) {
    if (!ready) return;
    final p = _playerOf(e.localPosition);
    if (p < 0 || p >= n || isBot(p) || m.out[p]) return;
    final l = toLogic(e.localPosition);
    owners[e.pointer] = p;
    final cx = active[p] ? targetX[p] : m.px[p];
    final cy = active[p] ? targetY[p] : m.py[p];
    grabX[p] = cx - l.dx;
    grabY[p] = cy - l.dy;
    fingerX[p] = l.dx;
    fingerY[p] = l.dy;
    targetX[p] = cx;
    targetY[p] = cy;
    active[p] = true;
    _send(p, force: true);
  }

  void _move(PointerMoveEvent e) {
    final p = owners[e.pointer];
    if (p == null) return;
    final l = toLogic(e.localPosition);
    fingerX[p] = l.dx;
    fingerY[p] = l.dy;
  }

  void _up(int pointer) {
    final p = owners.remove(pointer);
    if (p != null && !owners.containsValue(p)) {
      active[p] = false;
      session.input(p, {'m': 'rel'});
    }
  }

  String get _clock {
    final c = m.clock.ceil();
    return '${c ~/ 60}:${(c % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final bottomTeam = flipped ? 1 : 0;
    return GameScaffold(
      onPause: openPause,
      room: widget.room,
      child: LayoutBuilder(builder: (context, box) {
        _layout(box.biggest);
        if (!ready) return const NetWaiting();
        return Stack(
          children: [
            Positioned.fill(
              child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: _down,
                onPointerMove: _move,
                onPointerUp: (e) => _up(e.pointer),
                onPointerCancel: (e) => _up(e.pointer),
                child: CustomPaint(painter: _SoccerPainter(this)),
              ),
            ),
            // النتيجة والوقت (فوق الملعب بالنص)
            Positioned(
              top: field.top + 6,
              left: 0,
              right: 0,
              child: IgnorePointer(
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    decoration: BoxDecoration(color: alpha(Colors.white, 0.92), borderRadius: BorderRadius.circular(16), boxShadow: [BoxShadow(color: alpha(Colors.black, 0.25), offset: const Offset(0, 3))]),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('${m.goals[1 - bottomTeam]}', style: display(22, color: teamColor(1 - bottomTeam))),
                        Text('  -  ', style: display(18, color: L.muted)),
                        Text('${m.goals[bottomTeam]}', style: display(22, color: teamColor(bottomTeam))),
                        if (m.timed) ...[
                          const SizedBox(width: 10),
                          Text(m.golden ? 'هدف ذهبي!' : _clock, style: body(14, weight: FontWeight.w900, color: m.golden ? const Color(0xFFB8860B) : L.ink)),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (m.counting)
              Positioned.fill(
                child: Countdown(
                  key: ValueKey('${m.startAt}'),
                  paused: paused && !online,
                  dual: !online && !isBot(1) && n == 2,
                  onDone: () {},
                ),
              ),
            if (online) NetBanner(session: session, players: n),
            if (showOver)
              Positioned.fill(
                child: ResultOverlay(
                  winner: m.winner,
                  scores: m.goals,
                  dual: !online && n == 2 && !isBot(1),
                  seats: n == 4 ? const [0, 1] : null,
                  names: n == 4 ? _teamNames : namesOf(session),
                  menuLabel: online ? 'الغرفة' : null,
                  onMenu: roomMenu(context, session),
                  session: session,
                  againLabel: againLabelOf(session),
                  footer: tourFooter(session),
                  onAgain: restart,
                ),
              ),
          ],
        );
      }),
    );
  }
}

class _SoccerPainter extends CustomPainter {
  _SoccerPainter(this.s) : super(repaint: s.frame);
  final _SoccerState s;

  /// الملعب الثابت: العشب بخطوط، الخطوط البيضاء، والمرميين (ينرسم مرة كرسمة جاهزة)
  ui.Picture _pitch(Size size) {
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec);
    final f = s.field, w = s.fw, m = s.m;
    final world = kWorld['soccer']!;
    final bg = Offset.zero & size;
    canvas.drawRect(bg, Paint()..shader = RadialGradient(radius: 1.2, colors: [lighten(world, 0.05), darken(world, 0.4)]).createShader(bg));
    // سياج خفيف حول الملعب
    final outer = RRect.fromRectAndRadius(f.inflate(w * 0.035), Radius.circular(w * 0.05));
    canvas.drawRRect(outer.shift(Offset(0, w * 0.025)), Paint()..color = alpha(Colors.black, 0.25));
    canvas.drawRRect(outer, Paint()..color = darken(world, 0.25));
    // العشب بخطوط
    canvas.save();
    canvas.clipRect(f);
    final stripes = 10;
    for (var i = 0; i < stripes; i++) {
      final r = Rect.fromLTWH(f.left, f.top + f.height * i / stripes, f.width, f.height / stripes + 1);
      canvas.drawRect(r, Paint()..color = i.isEven ? const Color(0xFF4CB85C) : const Color(0xFF43A853));
    }
    canvas.restore();
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(2, w * 0.01)
      ..color = alpha(Colors.white, 0.9);
    canvas.drawRect(f.deflate(line.strokeWidth / 2), line);
    canvas.drawLine(Offset(f.left, f.center.dy), Offset(f.right, f.center.dy), line);
    canvas.drawCircle(f.center, w * 0.16, line);
    canvas.drawCircle(f.center, w * 0.012, Paint()..color = Colors.white);
    final gw = m.gw * w;
    for (final top in [true, false]) {
      final y = top ? f.top : f.bottom;
      final dir = top ? 1.0 : -1.0;
      // منطقة الجزاء
      final box = Rect.fromLTRB(f.center.dx - gw * 1.8, math.min(y, y + dir * w * 0.22), f.center.dx + gw * 1.8, math.max(y, y + dir * w * 0.22));
      canvas.drawRect(box, line);
      // المرمى: شبكة برا الخط
      final net = Rect.fromLTRB(f.center.dx - gw, top ? y - w * 0.06 : y, f.center.dx + gw, top ? y : y + w * 0.06);
      canvas.drawRect(net, Paint()..color = alpha(Colors.white, 0.35));
      final netLine = Paint()
        ..strokeWidth = 1
        ..color = alpha(Colors.white, 0.6);
      for (var x = net.left; x <= net.right; x += w * 0.025) {
        canvas.drawLine(Offset(x, net.top), Offset(x, net.bottom), netLine);
      }
      canvas.drawRect(net, Paint()..style = PaintingStyle.stroke..strokeWidth = math.max(3, w * 0.014)..color = Colors.white);
    }
    // الزوايا المقطوعة (نفس SoccerModel.corner): مثلثات بلون السياج وخط أبيض
    final cw = SoccerModel.corner * w;
    for (final c in [f.topLeft, f.topRight, f.bottomLeft, f.bottomRight]) {
      final sx = c.dx == f.left ? 1.0 : -1.0, sy = c.dy == f.top ? 1.0 : -1.0;
      final a1 = c.translate(sx * cw, 0), a2 = c.translate(0, sy * cw);
      canvas.drawPath(Path()..moveTo(c.dx, c.dy)..lineTo(a1.dx, a1.dy)..lineTo(a2.dx, a2.dy)..close(), Paint()..color = darken(world, 0.25));
      canvas.drawLine(a1, a2, line);
    }
    return rec.endRecording();
  }

  void _disc(Canvas canvas, Offset c, double r, Color col, {Color? ring, Emblem emblem = Emblem.none}) {
    canvas.drawOval(Rect.fromCenter(center: c.translate(0, r * 0.35), width: r * 2.1, height: r * 1.4), Paint()..color = alpha(Colors.black, 0.25));
    canvas.drawCircle(c, r, Paint()..color = ring ?? darken(col, 0.3));
    canvas.drawCircle(c, r * 0.82, Paint()..shader = RadialGradient(center: const Alignment(-0.3, -0.4), colors: [lighten(col, 0.25), col]).createShader(Rect.fromCircle(center: c, radius: r)));
    canvas.drawCircle(c, r * 0.42, Paint()..style = PaintingStyle.stroke..strokeWidth = r * 0.1..color = alpha(Colors.white, 0.7));
    paintEmblem(canvas, c, r * 0.6, emblem, col);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final key = '${size.width}x${size.height}|${s.flipped}|${s.m.gw}';
    if (s.pitchPic == null || s.pitchKey != key) {
      s.pitchPic?.dispose();
      s.pitchPic = _pitch(size);
      s.pitchKey = key;
    }
    canvas.drawPicture(s.pitchPic!);
    final m = s.m, w = s.fw;
    // الحارسين
    if (m.keepers) {
      for (var t = 0; t < 2; t++) {
        final c = s.toScreen(s.session.lerp((m) => m.kx[t]), t == 0 ? m.keeperY0 : m.keeperY1);
        _disc(canvas, c, SoccerModel.rk * w, const Color(0xFFFFC53D), ring: s.teamColor(t));
      }
    }
    // أثر الكرة
    for (var i = 0; i < s.trail.length; i++) {
      canvas.drawCircle(s.trail[i], SoccerModel.rb * w * (0.4 + 0.5 * i / s.trail.length), Paint()..color = alpha(Colors.white, 0.08 + 0.12 * i / s.trail.length));
    }
    // اللاعبين
    for (var p = 0; p < m.players; p++) {
      if (m.out[p]) continue;
      _disc(canvas, s.playerPos(p), SoccerModel.rp * w, s.colorOf(p), ring: s.teamColor(SoccerModel.teamOf(p)), emblem: emblemOf(s.session, p, 'soccer'));
    }
    // الكرة
    final b = s.ballPos();
    final rb = SoccerModel.rb * w;
    canvas.drawOval(Rect.fromCenter(center: b.translate(0, rb * 0.4), width: rb * 2.2, height: rb * 1.3), Paint()..color = alpha(Colors.black, 0.3));
    canvas.drawCircle(b, rb, Paint()..color = Colors.white);
    final dark = Paint()..color = const Color(0xFF22252B);
    canvas.drawCircle(b, rb * 0.32, dark);
    final spin = (s.session.lerp((m) => m.bx) + s.session.lerp((m) => m.by)) * 9;
    for (var i = 0; i < 5; i++) {
      final a = spin + i * math.pi * 2 / 5;
      canvas.drawCircle(b + Offset(math.cos(a), math.sin(a)) * rb * 0.78, rb * 0.2, dark);
    }
    canvas.drawCircle(b, rb, Paint()..style = PaintingStyle.stroke..strokeWidth = 1.2..color = alpha(Colors.black, 0.4));
    // «هدف!»
    final gt = s.time - s.goalAt;
    if (gt >= 0 && gt < 1.3 && s.lastScorer >= 0) {
      final k = Curves.elasticOut.transform((gt / 0.5).clamp(0.0, 1.0));
      final tp = TextPainter(
        text: TextSpan(text: 'هدف!', style: display(58 * k + 1, color: Colors.white, shadows: [Shadow(color: s.teamColor(s.lastScorer), blurRadius: 0, offset: const Offset(0, 4))])),
        textDirection: TextDirection.rtl,
      )..layout();
      tp.paint(canvas, s.field.center - Offset(tp.width / 2, tp.height / 2));
    }
  }

  @override
  bool shouldRepaint(_SoccerPainter old) => true;
}

/// أيقونة اللعبة: كرة على عشب ومرمى
class SoccerIcon extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    // مرمى
    final goal = Rect.fromLTWH(w * 0.18, h * 0.12, w * 0.64, h * 0.34);
    final net = Paint()
      ..color = alpha(Colors.white, 0.55)
      ..strokeWidth = w * 0.012;
    for (var x = goal.left; x <= goal.right; x += w * 0.06) {
      canvas.drawLine(Offset(x, goal.top), Offset(x, goal.bottom), net);
    }
    for (var y = goal.top; y <= goal.bottom; y += w * 0.06) {
      canvas.drawLine(Offset(goal.left, y), Offset(goal.right, y), net);
    }
    canvas.drawPath(
      Path()
        ..moveTo(goal.left, goal.bottom)
        ..lineTo(goal.left, goal.top)
        ..lineTo(goal.right, goal.top)
        ..lineTo(goal.right, goal.bottom),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.05
        ..strokeCap = StrokeCap.round
        ..color = Colors.white,
    );
    // كرة
    final c = Offset(w * 0.5, h * 0.68);
    final r = w * 0.22;
    canvas.drawOval(Rect.fromCenter(center: c.translate(0, r * 0.95), width: r * 1.8, height: r * 0.4), Paint()..color = const Color(0x44000000));
    canvas.drawCircle(c, r, Paint()..color = Colors.white);
    final dark = Paint()..color = const Color(0xFF22252B);
    canvas.drawPath(_penta(c, r * 0.34, -math.pi / 2), dark);
    for (var i = 0; i < 5; i++) {
      final a = -math.pi / 2 + i * math.pi * 2 / 5;
      canvas.drawPath(_penta(c + Offset(math.cos(a), math.sin(a)) * r * 0.86, r * 0.22, a + math.pi / 2), dark);
    }
    canvas.drawCircle(c, r, Paint()..style = PaintingStyle.stroke..strokeWidth = w * 0.015..color = const Color(0xFF22252B));
  }

  Path _penta(Offset c, double r, double rot) {
    final p = Path();
    for (var i = 0; i < 5; i++) {
      final a = rot + i * math.pi * 2 / 5;
      final pt = c + Offset(math.cos(a), math.sin(a)) * r;
      i == 0 ? p.moveTo(pt.dx, pt.dy) : p.lineTo(pt.dx, pt.dy);
    }
    return p..close();
  }

  @override
  bool shouldRepaint(SoccerIcon old) => false;
}
