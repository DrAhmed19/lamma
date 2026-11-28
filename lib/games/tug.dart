import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../core/draw.dart';
import '../core/fx.dart';
import '../core/loop.dart';
import '../core/sfx.dart';
import '../logic/tug_logic.dart';
import '../net/room.dart';
import '../net/session.dart';
import '../ui/kit.dart';
import '../ui/online.dart';
import '../ui/theme.dart';

/// شد الحبل: لاعبين، كل واحد يضغط بنصّه.
class TugGame extends StatefulWidget {
  const TugGame({super.key, this.room, this.level = 0, this.bots});
  final RoomConn? room;

  /// على نفس الجهاز: المستوى ومقاعد الكمبيوتر (من شاشة البداية)
  final int level;
  final List<bool>? bots;

  @override
  State<TugGame> createState() => _TugState();
}

class _Ripple {
  _Ripple(this.p, this.color, this.t0);
  final Offset p;
  final Color color;
  final double t0;
}

class _TugState extends LoopState<TugGame> {
  late final Session<TugModel> session = widget.room != null
      ? OnlineSession<TugModel>(widget.room!)
      : LocalSession(TugModel(players: 2, crazy: false, seed: DateTime.now().microsecondsSinceEpoch, level: widget.level),
          bots: widget.bots, level: widget.level);

  bool isBot(int p) {
    final s = session;
    if (s is LocalSession<TugModel>) return s.isBot(p);
    return false;
  }

  double foulAt = -10;

  TugModel get m => session.model;
  @override
  bool get ready => session is! OnlineSession || (session as OnlineSession).ready;
  final _rnd = math.Random();

  double shown = 0;
  final ripples = <_Ripple>[];
  Size size = Size.zero;
  double pulse = 0;
  int round = 0;

  /// العشب والحفرة (ثابتة) كرسمة جاهزة
  ui.Picture? groundPic;
  String groundKey = '';
  bool showOver = false;
  double endAt = 0;

  // الرسام يقرا هذني
  GamePhase get phase => !ready || m.counting ? GamePhase.countdown : (m.over ? GamePhase.over : GamePhase.play);
  List<int> get taps => m.taps;
  List<int> get wins => m.wins;

  /// أونلاين: إذا آني اللاعب الثاني نقلب الشاشة حتى أكون تحت
  bool get flipped => session.online && session.me == 1;

  @override
  void dispose() {
    groundPic?.dispose();
    session.dispose();
    super.dispose();
  }

  @override
  void restart() {
    if (session.online && !m.over) return;
    session.again();
  }

  @override
  void update(double dt) {
    session.update(dt);
    for (final e in session.takeEvents()) {
      switch (e['e']) {
        case 'tap':
          final p = e['p'] as int;
          pulse = 1;
          // مكان الضغطة: بنص اللاعب (أونلاين ما نعرف المكان بالضبط للخصم)
          final h = size.height, w = size.width;
          final bottomHalf = (p == 0) != flipped;
          final y = bottomHalf ? h * (0.55 + 0.4 * _rnd.nextDouble()) : h * (0.05 + 0.4 * _rnd.nextDouble());
          ripples.add(_Ripple(Offset(w * (0.1 + 0.8 * _rnd.nextDouble()), y), C.players[p], time));
          if (!session.online || p == session.me) Fx.tap();
        case 'stop':
          Fx.mid();
        case 'foul':
          if (!session.online || e['p'] == session.me) {
            foulAt = time;
            Fx.hit();
          }
        case 'win':
          endAt = time;
          Fx.big();
          Sfx.play('win');
        case 'again':
          round++;
          showOver = false;
          setState(() {});
      }
    }
    if (!ready) return;
    final target = flipped ? -m.pos : m.pos;
    shown += (target - shown) * (1 - math.exp(-dt * 16));
    ripples.removeWhere((r) => time - r.t0 > 0.6);
    pulse = math.max(0, pulse - dt * 4);
    final shouldShow = m.over && time - endAt > 0.5;
    if (shouldShow != showOver || (m.counting && round == 0)) setState(() => showOver = shouldShow);
  }

  void _down(PointerDownEvent e) {
    if (!ready || m.over || m.counting || paused) return;
    // على نفس الجهاز: النص اللي ضغطت بيه. أونلاين: كل الشاشة إلك.
    final p = session.online ? session.me : (e.localPosition.dy > size.height / 2 ? 0 : 1);
    if (p < 0 || isBot(p)) return;
    session.input(p, {'m': 'tap'});
  }

  @override
  Widget build(BuildContext context) {
    return GameScaffold(
      onPause: openPause,
      room: widget.room,
      child: LayoutBuilder(builder: (context, box) {
        size = box.biggest;
        if (!ready) return const NetWaiting();
        final online = session.online;
        return Stack(
          children: [
            Positioned.fill(
              child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: _down,
                child: CustomPaint(painter: _TugPainter(this)),
              ),
            ),
            // «توقف!»: لا تضغط (المتوسط والصعب)
            if (m.level > 0)
              Positioned.fill(
                child: IgnorePointer(
                  child: ValueListenableBuilder<int>(
                    valueListenable: frame,
                    builder: (context, _, __) {
                      final hit = time - foulAt < 0.4;
                      if (!m.stopping && !hit) return const SizedBox();
                      return Container(
                        color: alpha(const Color(0xFFE5303B), m.stopping ? 0.35 : 0.2),
                        alignment: Alignment.center,
                        child: m.stopping
                            ? Text('توقف!', style: display(84, color: Colors.white, shadows: const [Shadow(color: Color(0x66000000), offset: Offset(0, 4), blurRadius: 8)]))
                            : const SizedBox(),
                      );
                    },
                  ),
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
            if (online) NetBanner(session: session, players: 2),
            if (showOver)
              Positioned.fill(
                child: ResultOverlay(
                  winner: m.winner,
                  scores: m.wins,
                  dual: !online,
                  menuLabel: online ? 'الغرفة' : null,
                  onMenu: roomMenu(context, session),
                  session: session,
                  againLabel: againLabelOf(session),
                  footer: tourFooter(session),
                  names: namesOf(session),
                  subtitle: m.winner >= 0 ? '${m.taps[m.winner]} ضغطة' : null,
                  onAgain: restart,
                ),
              ),
          ],
        );
      }),
    );
  }
}

class _TugPainter extends CustomPainter {
  _TugPainter(this.s) : super(repaint: s.frame);
  final _TugState s;

  static const _mud = Color(0xFF8A5A33);

  /// الأرضية الثابتة: عشب مقصوص بخطوط بلون كل فريق خفيف، وحفرة طين بالنص، وخطوط الفوز بأعلام
  void _ground(Canvas canvas, Size size, Color p0, Color p1, double reach) {
    final w = size.width, h = size.height;
    const g0 = Color(0xFF63C35A), g1 = Color(0xFF55B04D);
    // خطوط العشب (مثل الملاعب)
    final band = h / 14;
    for (var i = 0; i * band < h; i++) {
      final y = i * band;
      final base = i.isEven ? g0 : g1;
      final tint = y + band / 2 > h / 2 ? p0 : p1;
      canvas.drawRect(Rect.fromLTWH(0, y, w, band + 1), Paint()..color = Color.lerp(base, tint, 0.13)!);
    }
    // خصلات عشب صغيرة
    final rnd = math.Random(7);
    final tuft = Paint()
      ..color = const Color(0x33FFFFFF)
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < (w * h / 2600).round(); i++) {
      final p = Offset(rnd.nextDouble() * w, rnd.nextDouble() * h);
      canvas.drawLine(p, p.translate(-2, -6), tuft);
      canvas.drawLine(p, p.translate(2, -6), tuft);
    }

    // حفرة الطين بالنص بحواف متموجة
    final mh = reach * 0.24;
    final top = h / 2 - mh, bot = h / 2 + mh;
    final seg = w / 8;
    final pit = Path()..moveTo(-10, top);
    for (var x = -10.0; x < w + 10; x += seg) {
      pit.quadraticBezierTo(x + seg / 2, top - mh * 0.25, x + seg, top);
    }
    pit.lineTo(w + 10 + seg, bot);
    for (var x = w + 10 + seg; x > -10; x -= seg) {
      pit.quadraticBezierTo(x - seg / 2, bot + mh * 0.25, x - seg, bot);
    }
    pit.close();
    // حافة عشب أغمق حول الطين
    canvas.drawPath(pit.shift(const Offset(0, 4)), Paint()..color = const Color(0xFF3F8A3A));
    canvas.drawPath(pit, Paint()..color = _mud);
    canvas.save();
    canvas.clipPath(pit);
    // بقع طين وفقاعات
    final spot = Paint()..color = darken(_mud, 0.15);
    final shine = Paint()..color = alpha(Colors.white, 0.16);
    for (var i = 0; i < 14; i++) {
      final c = Offset(rnd.nextDouble() * w, top + rnd.nextDouble() * mh * 2);
      canvas.drawOval(Rect.fromCenter(center: c, width: 18 + rnd.nextDouble() * 40, height: 8 + rnd.nextDouble() * 14), spot);
      if (i.isEven) canvas.drawCircle(c.translate(rnd.nextDouble() * 20, -4), 3 + rnd.nextDouble() * 3, shine);
    }
    canvas.drawRect(Rect.fromLTRB(0, top - mh, w, top + mh * 0.5), Paint()..color = alpha(Colors.black, 0.12));
    canvas.restore();

    // خطوط الفوز: خط طباشير وأعلام بلون الفريق
    void winLine(double y, Color col, bool up) {
      final chalk = Paint()
        ..color = alpha(Colors.white, 0.85)
        ..strokeWidth = 4;
      dashedLine(canvas, Offset(0, y), Offset(w, y), chalk);
      for (final x in [18.0, w - 18]) {
        canvas.drawLine(Offset(x, y), Offset(x, y + (up ? -34 : 34)), Paint()
          ..color = const Color(0xFFEFE6D2)
          ..strokeWidth = 3);
        final fy = y + (up ? -34 : 26);
        final dir = x < w / 2 ? 1.0 : -1.0;
        final f = Path()
          ..moveTo(x, fy)
          ..lineTo(x + dir * 22, fy + 5)
          ..lineTo(x, fy + 10)
          ..close();
        canvas.drawPath(f, Paint()..color = col);
      }
    }

    winLine(h / 2 - reach, p1, false);
    winLine(h / 2 + reach, p0, true);
  }

  /// لاعب من فوق: ظل، جسم بلون الفريق، راس، وإيدين على الحبل
  void _puller(Canvas canvas, Offset at, double r, Color col, double lean, double rx, bool facingUp) {
    final dir = facingUp ? -1.0 : 1.0; // صوب الحبل/العقدة
    final c = at.translate(0, -dir * lean);
    canvas.drawOval(Rect.fromCenter(center: c.translate(r * 0.25, r * 0.35), width: r * 2.6, height: r * 2.2), Paint()..color = alpha(Colors.black, 0.2));
    // رجلين لورا
    final leg = Paint()
      ..color = darken(col, 0.45)
      ..strokeWidth = r * 0.42
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(c.translate(-r * 0.45, 0), c.translate(-r * 0.7, -dir * r * 1.15), leg);
    canvas.drawLine(c.translate(r * 0.45, 0), c.translate(r * 0.75, -dir * r * 1.05), leg);
    // الجسم
    final body = Rect.fromCenter(center: c, width: r * 2.1, height: r * 1.7);
    canvas.drawOval(body.shift(Offset(0, r * 0.12)), Paint()..color = darken(col, 0.3));
    canvas.drawOval(
      body,
      Paint()
        ..shader = RadialGradient(center: const Alignment(-0.3, -0.4), colors: [lighten(col, 0.2), col]).createShader(body),
    );
    // إيدين على الحبل
    final arm = Paint()
      ..color = col
      ..strokeWidth = r * 0.4
      ..strokeCap = StrokeCap.round;
    final hy = c.dy + dir * r * 0.9;
    canvas.drawLine(c.translate(-r * 0.8, dir * r * 0.1), Offset(rx - r * 0.25, hy), arm);
    canvas.drawLine(c.translate(r * 0.8, dir * r * 0.1), Offset(rx + r * 0.25, hy + dir * r * 0.35), arm);
    final hand = Paint()..color = const Color(0xFFF2C29B);
    canvas.drawCircle(Offset(rx - r * 0.22, hy), r * 0.26, hand);
    canvas.drawCircle(Offset(rx + r * 0.22, hy + dir * r * 0.35), r * 0.26, hand);
    // الراس (لورا شوية) بشعر
    final head = c.translate(0, -dir * r * 0.2);
    canvas.drawCircle(head, r * 0.62, Paint()..color = const Color(0xFFF2C29B));
    canvas.drawArc(Rect.fromCircle(center: head, radius: r * 0.62), facingUp ? 0 : math.pi, math.pi, true, Paint()..color = const Color(0xFF3A2A20));
    canvas.drawCircle(head.translate(-r * 0.2, -r * 0.2), r * 0.13, Paint()..color = alpha(Colors.white, 0.4));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final reach = h / 2 * 0.86;
    // العقدة تنسحب صوب اللاعب اللي يضغط (الأول تحت، الثاني فوق)
    final by = h / 2 + s.shown * reach;
    // b = اللي تحت، t = اللي فوگ (أونلاين اللاعب الثاني يشوف نفسه تحت)
    final b = s.flipped ? 1 : 0, t = 1 - b;
    final p0 = C.players[b], p1 = C.players[t];

    final key = '${w}x$h|$b';
    if (s.groundPic == null || s.groundKey != key) {
      s.groundPic?.dispose();
      final rec = ui.PictureRecorder();
      _ground(Canvas(rec), size, p0, p1, reach);
      s.groundPic = rec.endRecording();
      s.groundKey = key;
    }
    canvas.drawPicture(s.groundPic!);

    // عدد الضغطات (خفيف بالخلفية)
    paintText(canvas, '${s.taps[b]}', Offset(w / 2, h * 0.8), size: 100, color: alpha(Colors.white, 0.16));
    paintText(canvas, '${s.taps[t]}', Offset(w / 2, h * 0.2), size: 100, color: alpha(Colors.white, 0.16), flip: !s.session.online);

    // الحبل
    final rx = w / 2;
    final ropeW = math.max(14.0, w * 0.04);
    canvas.drawLine(Offset(rx + 5, 0), Offset(rx + 5, h), Paint()
      ..color = alpha(Colors.black, 0.2)
      ..strokeWidth = ropeW + 2);
    canvas.drawLine(Offset(rx, 0), Offset(rx, h), Paint()
      ..color = const Color(0xFF8A6A3D)
      ..strokeWidth = ropeW + 4);
    canvas.drawLine(
      Offset(rx, 0),
      Offset(rx, h),
      Paint()
        ..shader = LinearGradient(colors: const [Color(0xFFC9A066), Color(0xFFF0D29C), Color(0xFFC9A066)]).createShader(Rect.fromLTWH(rx - ropeW / 2, 0, ropeW, h))
        ..strokeWidth = ropeW,
    );
    final braid = Paint()
      ..color = const Color(0xFF9C7643)
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    const gap = 14.0;
    final off = (s.shown * reach) % gap;
    for (var y = -gap + off; y < h + gap; y += gap) {
      canvas.drawLine(Offset(rx - ropeW / 2 + 2, y), Offset(rx + ropeW / 2 - 2, y + gap * 0.6), braid);
    }

    // الفريقين: 3 لاعبين لكل جهة يمشون ويا الحبل، يميلون لورا مع كل ضغطة
    final pr = math.max(15.0, w * 0.05);
    final lean = 4 + 6 * s.pulse;
    for (var i = 0; i < 3; i++) {
      final d = reach * (0.32 + i * 0.2);
      _puller(canvas, Offset(rx + (i.isEven ? -pr * 1.6 : pr * 1.6), by + d), pr, p0, lean, rx, true);
      _puller(canvas, Offset(rx + (i.isEven ? pr * 1.6 : -pr * 1.6), by - d), pr, p1, lean, rx, false);
    }

    // العقدة: شريطة حمرة مربوطة بالحبل
    final k = Offset(rx, by);
    final kr = math.max(16.0, w * 0.045) * (1 + 0.12 * s.pulse);
    softGlow(canvas, k, kr, alpha(Colors.white, 0.3), kr * 0.6);
    final ribbon = Paint()..color = const Color(0xFFE5303B);
    for (final dir in [-1.0, 1.0]) {
      final tail = Path()
        ..moveTo(k.dx, k.dy)
        ..lineTo(k.dx + dir * kr * 1.9, k.dy - kr * 0.8)
        ..lineTo(k.dx + dir * kr * 1.6, k.dy)
        ..lineTo(k.dx + dir * kr * 1.9, k.dy + kr * 0.8)
        ..close();
      canvas.drawPath(tail.shift(const Offset(0, 3)), Paint()..color = darken(const Color(0xFFE5303B), 0.35));
      canvas.drawPath(tail, ribbon);
    }
    canvas.drawCircle(k.translate(0, 3), kr * 0.62, Paint()..color = darken(const Color(0xFFE5303B), 0.35));
    canvas.drawCircle(k, kr * 0.62, Paint()..color = const Color(0xFFFF4D57));
    canvas.drawCircle(k.translate(-kr * 0.2, -kr * 0.2), kr * 0.18, Paint()..color = alpha(Colors.white, 0.6));

    // طشّة طين لمّن العقدة قريبة من الحفرة وأكو ضغط
    if (s.pulse > 0.3 && (by - h / 2).abs() < reach * 0.3) {
      final rnd = math.Random((s.time * 20).floor());
      for (var i = 0; i < 6; i++) {
        final a = rnd.nextDouble() * math.pi * 2;
        canvas.drawCircle(k + Offset(math.cos(a), math.sin(a)) * (kr * (1.5 + rnd.nextDouble() * 2)), 3 + rnd.nextDouble() * 4, Paint()..color = alpha(_mud, 0.8 * s.pulse));
      }
    }

    if (s.phase == GamePhase.play && s.taps[0] + s.taps[1] < 3) {
      paintText(canvas, 'اضغط بسرعة!', Offset(w / 2, h * 0.9), size: 30, color: Colors.white, shadows: const [Shadow(color: Color(0x66000000), offset: Offset(0, 2), blurRadius: 4)]);
      paintText(canvas, 'اضغط بسرعة!', Offset(w / 2, h * 0.1), size: 30, color: Colors.white, flip: true, shadows: const [Shadow(color: Color(0x66000000), offset: Offset(0, 2), blurRadius: 4)]);
    }

    // تموجات الضغط
    for (final r in s.ripples) {
      final t = clamp01((s.time - r.t0) / 0.6);
      canvas.drawCircle(
        r.p,
        16 + 70 * easeOutCubic(t),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4 * (1 - t) + 1
          ..color = alpha(lighten(r.color, 0.5), 0.7 * (1 - t)),
      );
    }

    // نتيجة الجولات بلوحات صغيرة
    void board(Offset at, int v, Color col, bool flip) {
      final box = RRect.fromRectAndRadius(Rect.fromCenter(center: at, width: 48, height: 48), const Radius.circular(12));
      canvas.drawRRect(box.shift(const Offset(0, 4)), Paint()..color = darken(col, 0.4));
      canvas.drawRRect(box, Paint()..color = Colors.white);
      paintText(canvas, '$v', at, size: 28, color: col, flip: flip);
    }

    board(Offset(w - 36, h / 2 + 34), s.wins[b], p0, false);
    board(Offset(w - 36, h / 2 - 34), s.wins[t], p1, !s.session.online);
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}
