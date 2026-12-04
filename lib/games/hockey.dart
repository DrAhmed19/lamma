import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../core/draw.dart';
import '../core/fit.dart';
import '../core/fx.dart';
import '../core/loop.dart';
import '../core/skins.dart';
import '../logic/hockey_logic.dart';
import '../net/room.dart';
import '../net/session.dart';
import '../ui/kit.dart';
import '../ui/online.dart';
import '../ui/theme.dart';

/// هوكي الهواء: لاعبين. القواعد والفيزياء بـ HockeyModel (نفسها بالسيرفر).
/// الطاولة تتكيف ويا حجم الشاشة (تلفون، ايباد، لابتوب) بنفس الشكل.
class HockeyGame extends StatefulWidget {
  const HockeyGame({super.key, this.room, this.level = 0, this.bots});
  final RoomConn? room;

  /// على نفس الجهاز: المستوى ومقاعد الكمبيوتر (من شاشة البداية)
  final int level;
  final List<bool>? bots;

  @override
  State<HockeyGame> createState() => _HockeyState();
}

class _HockeyState extends LoopState<HockeyGame> {
  late final Session<HockeyModel> session = widget.room != null
      ? OnlineSession<HockeyModel>(widget.room!)
      : LocalSession(HockeyModel(players: 2, crazy: false, seed: DateTime.now().microsecondsSinceEpoch, level: widget.level),
          bots: widget.bots, level: widget.level);

  bool isBot(int p) {
    final s = session;
    if (s is LocalSession<HockeyModel>) return s.isBot(p);
    return false;
  }

  bool get anyBot => isBot(0) || isBot(1);

  /// شكل مضرب كل لاعب (متجر الأشكال)
  List<Emblem> get emblems => [emblemOf(session, 0, 'hockey'), emblemOf(session, 1, 'hockey')];

  HockeyModel get m => session.model;
  @override
  bool get ready => session is! OnlineSession || (session as OnlineSession).ready;
  bool get online => session.online;

  /// أونلاين: اللاعب الثاني تنقلب الطاولة حتى يكون تحت
  bool get flipped => online && session.me == 1;

  Size size = Size.zero;
  Rect table = Rect.zero;

  /// الطاولة الثابتة (الإطار، السطح، الخطوط، فتحات الهواء) تنرسم مرة وحدة كرسمة جاهزة
  /// (`ui.Picture`، تشتغل زينة بالويب والتطبيق؛ صورة toImageSync بالويب كانت تسوّد)
  ui.Picture? tablePic;
  String tableKey = '';
  double tw = 1; // عرض الطاولة بالبكسل (= وحدة 1)

  double get rp => HockeyModel.rp * tw;
  double get rk => HockeyModel.rk * tw;
  double get gw => HockeyModel.gw * tw;

  // اللمس (إحداثيات منطقية)
  final owners = <int, int>{};
  final fingerX = [0.0, 0.0], fingerY = [0.0, 0.0];
  final grabX = [0.0, 0.0], grabY = [0.0, 0.0];
  final active = [false, false];
  final targetX = [0.0, 0.0], targetY = [0.0, 0.0];
  double _lastSend = 0;
  double _sentX = -9, _sentY = -9;

  final trail = <Offset>[];
  double hitFlash = 0, goalAt = -10, endAt = 0;
  int lastScorer = -1;
  bool showOver = false;

  GamePhase get phase => !ready || m.counting ? GamePhase.countdown : (showOver ? GamePhase.over : GamePhase.play);
  int get bottomP => flipped ? 1 : 0;

  Offset toScreen(double x, double y) {
    final fx = flipped ? 1 - x : x, fy = flipped ? HockeyModel.h - y : y;
    return Offset(table.left + fx * tw, table.top + fy * tw);
  }

  Offset toLogic(Offset s) {
    var x = (s.dx - table.left) / tw, y = (s.dy - table.top) / tw;
    if (flipped) {
      x = 1 - x;
      y = HockeyModel.h - y;
    }
    return Offset(x, y);
  }

  Offset puckPos() => toScreen(session.lerp((m) => m.puckX), session.lerp((m) => m.puckY));

  Offset padPos(int p) {
    // أونلاين: مضربي يتبع إصبعي مباشرة (بدون انتظار السيرفر)
    if (online && p == session.me && active[p]) return toScreen(m.cx(targetX[p]), m.cy(p, targetY[p]));
    return toScreen(session.lerp((m) => m.padX[p]), session.lerp((m) => m.padY[p]));
  }

  void _layout(Size s) {
    if (s.width <= 0 || s.height <= 0) return;
    size = s;
    // طاولة بنسبة ثابتة: الكل يشوف نفس الملعب مهما كان حجم الشاشة
    table = fitField(s, 1 / HockeyModel.h, margin: 20); // مكان للإطار البارز
    tw = table.width;
  }

  @override
  void dispose() {
    tablePic?.dispose();
    session.dispose();
    super.dispose();
  }

  @override
  void restart() {
    if (online && !m.over) return;
    session.again();
  }

  int _playerOf(Offset local) {
    if (online) return session.me;
    return local.dy > table.center.dy ? 0 : 1;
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
        case 'hit':
          (e['i'] as num) > 2 ? Fx.mid() : Fx.hit();
          hitFlash = 1;
        case 'wall':
          Fx.tap();
        case 'goal':
          lastScorer = e['p'] as int;
          goalAt = time;
          trail.clear();
          Fx.big();
        case 'win':
          endAt = time;
        case 'again':
          showOver = false;
          lastScorer = -1;
          trail.clear();
          setState(() {});
      }
    }
    if (!ready) return;
    hitFlash = math.max(0, hitFlash - dt * 5);

    // المضرب يزحف للإصبع بدل ما يقفز
    for (var p = 0; p < 2; p++) {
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
      trail.add(puckPos());
      if (trail.length > 10) trail.removeAt(0);
    }
    final shouldShow = m.over && time - endAt > 0.5;
    if (shouldShow != showOver) setState(() => showOver = shouldShow);
  }

  void _down(PointerDownEvent e) {
    if (!ready) return;
    final p = _playerOf(e.localPosition);
    if (p < 0 || isBot(p)) return;
    final l = toLogic(e.localPosition);
    owners[e.pointer] = p;
    // نحفظ الفرق حتى المضرب ما ينط لمكان الإصبع
    final cx = active[p] ? targetX[p] : m.padX[p];
    final cy = active[p] ? targetY[p] : m.padY[p];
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

  @override
  Widget build(BuildContext context) {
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
                child: CustomPaint(painter: _HockeyPainter(this)),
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
                  scores: m.goals,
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

class _HockeyPainter extends CustomPainter {
  _HockeyPainter(this.s) : super(repaint: s.frame);
  final _HockeyState s;

  static const _rail = Color(0xFF243553);

  /// الطاولة الثابتة: خلفية الملعب، الإطار البارز، السطح وفتحات الهواء، الخطوط والمرمى
  void _paintTable(Canvas canvas, Size size, Color p0, Color p1) {
    final t = s.table;
    final w = s.tw;
    final c = t.center;
    final world = kWorld['hockey']!;

    // الخلفية: صالة بضوء من فوق
    final bg = Offset.zero & size;
    canvas.drawRect(
      bg,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0, -0.6),
          radius: 1.2,
          colors: [lighten(world, 0.12), world, darken(world, 0.35)],
          stops: const [0, 0.45, 1],
        ).createShader(bg),
    );
    // نقشة خفيفة بالأرضية
    final dots = Paint()..color = alpha(Colors.white, 0.06);
    for (var y = 12.0; y < size.height; y += 28) {
      for (var x = (y ~/ 28).isEven ? 12.0 : 26.0; x < size.width; x += 28) {
        canvas.drawCircle(Offset(x, y), 2.2, dots);
      }
    }

    final rail = w * 0.06;
    // السطح = حدود الفيزياء بالضبط، والإطار برّاه
    final outer = RRect.fromRectAndRadius(t.inflate(rail * 0.85), Radius.circular(w * 0.1));
    final inner = RRect.fromRectAndRadius(t, Radius.circular(w * 0.07));

    // ظل الطاولة على الأرض + سماكتها
    canvas.drawRRect(outer.shift(Offset(0, rail * 0.9)), Paint()..color = alpha(Colors.black, 0.28));
    canvas.drawRRect(outer.shift(Offset(0, rail * 0.45)), Paint()..color = darken(_rail, 0.45));

    // الإطار: معدن غامق بلمعة
    canvas.drawRRect(
      outer,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [lighten(_rail, 0.18), _rail, darken(_rail, 0.2)],
        ).createShader(outer.outerRect),
    );
    canvas.drawRRect(outer.deflate(1.5), Paint()..style = PaintingStyle.stroke..strokeWidth = 2..color = alpha(Colors.white, 0.18));
    // شريط ضوئي بلون كل لاعب على جوانب نصه
    void led(double y0, double y1, Color col) {
      for (final x in [outer.left + rail * 0.42, outer.right - rail * 0.42]) {
        final r = Rect.fromLTRB(x - rail * 0.13, y0, x + rail * 0.13, y1);
        canvas.drawRRect(RRect.fromRectAndRadius(r.inflate(rail * 0.12), Radius.circular(rail)), Paint()..color = alpha(col, 0.28));
        canvas.drawRRect(RRect.fromRectAndRadius(r, Radius.circular(rail)), Paint()..color = lighten(col, 0.1));
      }
    }

    led(c.dy + w * 0.12, inner.bottom - w * 0.1, p0);
    led(inner.top + w * 0.1, c.dy - w * 0.12, p1);

    // السطح
    canvas.drawRRect(inner.inflate(2), Paint()..color = darken(_rail, 0.35));
    canvas.drawRRect(
      inner,
      Paint()
        ..shader = const RadialGradient(
          radius: 0.95,
          colors: [Color(0xFFFFFFFF), Color(0xFFEFF5FC), Color(0xFFDCE8F6)],
          stops: [0, 0.6, 1],
        ).createShader(inner.outerRect),
    );
    canvas.save();
    canvas.clipRRect(inner);
    final r = inner.outerRect;
    // كل نص بلونه بخفة
    canvas.drawRect(Rect.fromLTRB(r.left, c.dy, r.right, r.bottom), Paint()..color = alpha(p0, 0.07));
    canvas.drawRect(Rect.fromLTRB(r.left, r.top, r.right, c.dy), Paint()..color = alpha(p1, 0.07));
    // فتحات الهواء
    final gap = w * 0.05;
    final hole = Paint()..color = const Color(0x1F33507A);
    for (var y = r.top + gap / 2; y < r.bottom; y += gap) {
      for (var x = r.left + gap / 2; x < r.right; x += gap) {
        canvas.drawCircle(Offset(x, y), w * 0.0055, hole);
      }
    }
    // انعكاس ضوء مائل على السطح
    canvas.drawPath(
      Path()
        ..moveTo(r.left, r.top + r.height * 0.18)
        ..lineTo(r.left + r.width * 0.55, r.top)
        ..lineTo(r.left + r.width * 0.8, r.top)
        ..lineTo(r.left, r.top + r.height * 0.32)
        ..close(),
      Paint()..color = alpha(Colors.white, 0.35),
    );

    // الخطوط
    Paint ln(Color col, [double wd = 3.5]) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = wd
      ..color = col;
    canvas.drawLine(Offset(r.left, c.dy), Offset(r.right, c.dy), ln(alpha(const Color(0xFF8A5CF6), 0.55), 4.5));
    canvas.drawCircle(c, w * 0.17, ln(alpha(const Color(0xFF8A5CF6), 0.45)));
    canvas.drawCircle(c, w * 0.035, Paint()..color = alpha(const Color(0xFF8A5CF6), 0.45));
    // دوائر جانبية بكل نص
    for (final (dy, col) in [(w * 0.42, p0), (-w * 0.42, p1)]) {
      for (final dx in [-w * 0.26, w * 0.26]) {
        canvas.drawCircle(c.translate(dx, dy), w * 0.08, ln(alpha(col, 0.28), 3));
        canvas.drawCircle(c.translate(dx, dy), w * 0.014, Paint()..color = alpha(col, 0.35));
      }
    }
    // منطقة المرمى مضللة
    void crease(double y, Color col, double a0) {
      final rc = Rect.fromCircle(center: Offset(c.dx, y), radius: s.gw * 1.3);
      canvas.drawArc(rc, a0, math.pi, true, Paint()..color = alpha(col, 0.12));
      canvas.drawArc(rc, a0, math.pi, false, ln(alpha(col, 0.55)));
    }

    crease(r.top, p1, 0);
    crease(r.bottom, p0, math.pi);
    canvas.restore();

    // حافة داخلية (ظل الإطار على السطح)
    canvas.drawRRect(inner, Paint()..style = PaintingStyle.stroke..strokeWidth = 3..color = alpha(Colors.black, 0.12));

    // فتحات المرمى محفورة بالإطار
    void goal(double y, Color col, bool top) {
      final gr = Rect.fromCenter(center: Offset(c.dx, y), width: s.gw * 2, height: rail * 1.3);
      final rr = RRect.fromRectAndRadius(gr, Radius.circular(rail * 0.5));
      canvas.drawRRect(rr.inflate(3), Paint()..color = col);
      canvas.drawRRect(rr, Paint()..color = const Color(0xFF0B1222));
      // عمق
      canvas.drawRRect(
        rr,
        Paint()
          ..shader = LinearGradient(
            begin: top ? Alignment.topCenter : Alignment.bottomCenter,
            end: top ? Alignment.bottomCenter : Alignment.topCenter,
            colors: [const Color(0xFF000000), alpha(col, 0.35)],
          ).createShader(gr),
      );
    }

    goal(inner.top - rail * 0.3, p1, true);
    goal(inner.bottom + rail * 0.3, p0, false);
  }

  /// لوحة النتيجة على الإطار اليمين (رقمين بلون اللاعبين)
  void _score(Canvas canvas, Offset at, int v, Color col, bool flip) {
    final w = s.tw;
    final box = RRect.fromRectAndRadius(Rect.fromCenter(center: at, width: w * 0.13, height: w * 0.13), Radius.circular(w * 0.03));
    canvas.drawRRect(box.shift(const Offset(0, 3)), Paint()..color = alpha(Colors.black, 0.3));
    canvas.drawRRect(box, Paint()..color = const Color(0xFF0E1526));
    canvas.drawRRect(box, Paint()..style = PaintingStyle.stroke..strokeWidth = 2.5..color = col);
    paintText(canvas, '$v', at, size: w * 0.095, color: lighten(col, 0.15), flip: flip, shadows: [Shadow(color: alpha(col, 0.8), blurRadius: 8)]);
  }

  /// القرص: أسطوانة غامقة بحلقة بيضاء ولمعة
  void _puck(Canvas canvas, Offset p, double r) {
    canvas.drawOval(Rect.fromCenter(center: p.translate(r * 0.12, r * 0.38), width: r * 2.2, height: r * 1.7), Paint()..color = alpha(Colors.black, 0.22));
    canvas.drawCircle(p.translate(0, r * 0.22), r, Paint()..color = const Color(0xFF05070D));
    canvas.drawCircle(
      p,
      r,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.35, -0.4),
          colors: const [Color(0xFF3A4566), Color(0xFF151A2E)],
        ).createShader(Rect.fromCircle(center: p, radius: r)),
    );
    canvas.drawCircle(p, r * 0.72, Paint()..style = PaintingStyle.stroke..strokeWidth = r * 0.14..color = alpha(Colors.white, 0.85));
    canvas.drawCircle(p.translate(-r * 0.35, -r * 0.4), r * 0.18, Paint()..color = alpha(Colors.white, 0.5));
  }

  /// المضرب: قاعدة بلون اللاعب، حافة أغمق تبين السماكة، ومقبض بالنص مرتفع
  void _mallet(Canvas canvas, Offset p, double r, Color col, bool active, [Emblem emblem = Emblem.none]) {
    canvas.drawOval(Rect.fromCenter(center: p.translate(r * 0.15, r * 0.4), width: r * 2.3, height: r * 1.8), Paint()..color = alpha(Colors.black, 0.25));
    if (active) softGlow(canvas, p, r, alpha(col, 0.5), r * 0.4);
    // السماكة
    canvas.drawCircle(p.translate(0, r * 0.2), r, Paint()..color = darken(col, 0.35));
    // السطح
    canvas.drawCircle(
      p,
      r,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.3, -0.4),
          colors: [lighten(col, 0.25), col, darken(col, 0.12)],
          stops: const [0, 0.6, 1],
        ).createShader(Rect.fromCircle(center: p, radius: r)),
    );
    canvas.drawCircle(p, r * 0.92, Paint()..style = PaintingStyle.stroke..strokeWidth = r * 0.07..color = alpha(Colors.white, 0.35));
    // المقبض
    final k = r * 0.46;
    canvas.drawCircle(p.translate(0, k * 0.28), k, Paint()..color = darken(col, 0.3));
    canvas.drawCircle(
      p,
      k,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.35, -0.45),
          colors: [lighten(col, 0.45), lighten(col, 0.05)],
        ).createShader(Rect.fromCircle(center: p, radius: k)),
    );
    canvas.drawCircle(p.translate(-k * 0.3, -k * 0.35), k * 0.28, Paint()..color = alpha(Colors.white, 0.7));
    // الشكل المختار (متجر الأشكال) فوق المقبض
    paintEmblem(canvas, p, k * 0.72, emblem, col);
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (s.tw <= 1 || !s.ready) return;
    final t = s.table;
    final w = s.tw;
    final c = t.center;
    final b = s.bottomP, tp = 1 - b;
    final p0 = C.players[b], p1 = C.players[tp];
    final dual = !s.online && !s.anyBot;
    final goals = s.m.goals;

    // الطاولة الثابتة من الرسمة الجاهزة
    final key = '${size.width}x${size.height}|$t|$b';
    if (s.tablePic == null || s.tableKey != key) {
      s.tablePic?.dispose();
      final rec = ui.PictureRecorder();
      _paintTable(Canvas(rec), size, p0, p1);
      s.tablePic = rec.endRecording();
      s.tableKey = key;
    }
    canvas.drawPicture(s.tablePic!);

    // النتيجة على الإطار
    final sx = t.right - w * 0.1;
    _score(canvas, Offset(sx, c.dy + w * 0.1), goals[b], p0, false);
    _score(canvas, Offset(sx, c.dy - w * 0.1), goals[tp], p1, dual);

    // المصدّات (المتوسط والصعب): تظهر وتختفي بنعومة
    if (s.m.level >= 1 && !s.m.counting) {
      final ph = (s.m.time - s.m.startAt) % HockeyModel.bumpCycle;
      final a = ph < 0.4 ? ph / 0.4 : (ph < HockeyModel.bumpOnFor - 0.6 ? 1.0 : (ph < HockeyModel.bumpOnFor ? (HockeyModel.bumpOnFor - ph) / 0.6 * (0.5 + 0.5 * math.sin(ph * 25)) : 0.0));
      if (a > 0) {
        for (final bp in HockeyModel.bumpers) {
          final bc = s.toScreen(bp.$1, bp.$2);
          final br = HockeyModel.bumpR * w;
          canvas.drawCircle(bc.translate(0, br * 0.25), br * 1.05, Paint()..color = alpha(Colors.black, 0.22 * a));
          canvas.drawCircle(bc.translate(0, br * 0.15), br, Paint()..color = alpha(const Color(0xFFB8541A), a));
          canvas.drawCircle(bc, br, Paint()..color = alpha(const Color(0xFFFF9A3D), a));
          canvas.drawCircle(bc, br * 0.55, Paint()..color = alpha(Colors.white, 0.85 * a));
          canvas.drawCircle(bc.translate(-br * 0.3, -br * 0.35), br * 0.18, Paint()..color = alpha(Colors.white, 0.8 * a));
        }
      }
    }

    // أثر القرص (أزرق ثلجي)
    for (var i = 0; i < s.trail.length; i++) {
      final k = (i + 1) / s.trail.length;
      canvas.drawCircle(s.trail[i], s.rk * (0.35 + 0.55 * k), Paint()..color = alpha(const Color(0xFF6FB6FF), 0.16 * k));
    }

    // القرص
    final puck = s.puckPos();
    if (s.hitFlash > 0) softGlow(canvas, puck, s.rk, alpha(Colors.white, 0.6 * s.hitFlash), s.rk * 0.6);
    _puck(canvas, puck, s.rk);

    // المضارب
    for (var p = 0; p < 2; p++) {
      _mallet(canvas, s.padPos(p), s.rp, C.players[p], s.active[p], s.emblems[p]);
    }

    // هدف!
    final age = s.time - s.goalAt;
    if (age < 1.1 && s.lastScorer >= 0) {
      final k = clamp01(age / 1.1);
      final sc = 0.6 + 0.5 * easeOutBack(clamp01(k * 3));
      final col = C.players[s.lastScorer];
      final op = k > 0.75 ? (1 - k) / 0.25 : 1.0;
      void big(double dy, bool flip) {
        canvas.save();
        canvas.translate(c.dx, c.dy + dy);
        canvas.scale(sc);
        paintText(canvas, 'هدف!', const Offset(0, 4), size: w * 0.17, color: alpha(darken(col, 0.4), op), flip: flip);
        paintText(canvas, 'هدف!', Offset.zero, size: w * 0.17, color: alpha(Colors.white, op), flip: flip, shadows: [Shadow(color: alpha(col, op), blurRadius: 18)]);
        canvas.restore();
      }

      big(w * 0.3, false);
      if (dual) big(-w * 0.3, true);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}
