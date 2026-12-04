import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/draw.dart';
import '../core/fx.dart';
import '../core/loop.dart';
import '../core/sfx.dart';
import '../logic/draw_bank.dart';
import '../logic/draw_logic.dart';
import '../net/room.dart';
import '../net/session.dart';
import '../ui/kit.dart';
import '../ui/online.dart';
import '../ui/theme.dart';

/// سباق الرسم: الرسام يرسم والباقي يكتبون حزراتهم. أونلاين/محلي بس (كل واحد بتلفونه).
/// القواعد بـ DrawModel، والسيرفر يخفي الكلمة عن اللي ما حزروها.
class DrawGame extends StatefulWidget {
  const DrawGame({super.key, required this.room});
  final RoomConn room;

  @override
  State<DrawGame> createState() => _DrawState();
}

/// ألوان القلم (الأخير أبيض = ممحاة)، والسماكات (من 1000 من عرض اللوحة)
const _inks = [Color(0xFF22252B), Color(0xFFE5484D), Color(0xFF3D8BFF), Color(0xFF2EB872), Color(0xFFFFC53D), Color(0xFFFF8A3D), Color(0xFF9B5DE5), Colors.white];
const _widths = [7.0, 15.0, 36.0];
const _gold = Color(0xFFFFD34D);
const _green = Color(0xFF2EB872);

class _DrawState extends LoopState<DrawGame> {
  late final OnlineSession<DrawModel> session = OnlineSession<DrawModel>(widget.room);

  DrawModel get m => session.model;
  @override
  bool get ready => session.ready;
  int get me => session.me;
  bool get iDraw => me >= 0 && me == m.drawer;
  bool get iGot => me >= 0 && me < m.players && m.got[me] >= 0;

  int ink = 0, width = 1;

  /// الخط اللي أرسمه هسة (يبين فوراً قبل ما يرجع من السيرفر)، والنقاط اللي بعد ما انرسلت
  List<int> cur = [];
  final List<int> _buf = [];
  double _sentAt = 0, curUntil = -1;
  bool drawing = false;

  final field = TextEditingController();
  final focus = FocusNode();
  String note = '';
  Color noteColor = Colors.white;
  double noteAt = -10;
  String _sig = '';
  int _lastTick = -1;
  double endAt = 0;
  bool showOver = false;

  @override
  void initState() {
    super.initState();
    Sfx.preload(const ['pop', 'whoosh', 'clack', 'gold', 'tada', 'tick', 'win', 'drum']);
    Music.play('music_calm', volume: 0.18);
  }

  @override
  void dispose() {
    Music.stop();
    field.dispose();
    focus.dispose();
    session.dispose();
    super.dispose();
  }

  @override
  void restart() {
    if (!m.over) return;
    session.again();
  }

  void _note(String t, Color c) {
    note = t;
    noteColor = c;
    noteAt = time;
  }

  @override
  void update(double dt) {
    session.update(dt);
    for (final e in session.takeEvents()) {
      switch (e['e']) {
        case 'choose':
          Sfx.play('pop');
          cur = [];
          _buf.clear();
          showOver = false;
        case 'draw':
          Sfx.play('whoosh', volume: 0.6);
        case 'got':
          final p = e['p'] as int;
          if (p == me) {
            Sfx.play('tada');
            Fx.mid();
            _note('صحيح! عرفتها', _green);
            focus.unfocus();
          } else {
            Sfx.play('gold', volume: 0.6);
            _note('${session.nameOf(p)} عرف الكلمة!', _gold);
          }
        case 'close':
          if (e['p'] == me) _note('قريب جدًا!', _gold);
        case 'miss':
          if (e['p'] == me) {
            Sfx.play('clack', volume: 0.4);
            _note('ليست هي، حاول مرة أخرى', Colors.white);
          }
        case 'reveal':
          Sfx.play('drum');
          focus.unfocus();
        case 'win':
          endAt = time;
          Music.stop();
          Sfx.play('win');
          Fx.big();
      }
    }
    if (!ready) return;
    // النقاط الجديدة تنرسل كل 0.12 ثانية
    if (_buf.isNotEmpty && (time - _sentAt > 0.12 || !drawing)) _flush();
    final sig = '${m.phase}|${m.oi}|${m.got}|${m.score}|${m.out}|${m.word}|${m.mask}|${m.timeLeft.ceil()}|${m.opts.length}|$note';
    if (sig != _sig) {
      _sig = sig;
      setState(() {});
    }
    if (m.phase == 'draw' && (iDraw || !iGot)) {
      final left = m.timeLeft.ceil();
      if (left <= 5 && left > 0 && left != _lastTick) {
        _lastTick = left;
        Sfx.play('tick', volume: 0.45);
      }
    }
    final shouldShow = m.over && time - endAt > 1.6;
    if (shouldShow != showOver) setState(() => showOver = shouldShow);
  }

  void _flush() {
    if (_buf.isEmpty) return;
    session.input(me, {'a': 'more', 'p': List.of(_buf)});
    _buf.clear();
    _sentAt = time;
  }

  // ------------------------------------------------------------ الرسم

  (int, int) _pt(Offset p, Size s) => ((p.dx / s.width * 1000).round().clamp(0, 1000), (p.dy / s.height * 1000).round().clamp(0, 1000));

  void _down(Offset p, Size s) {
    if (!iDraw || m.phase != 'draw' || paused) return;
    final (x, y) = _pt(p, s);
    drawing = true;
    cur = [ink, width, x, y];
    _buf.clear();
    session.input(me, {'a': 'pen', 's': List.of(cur)});
    _sentAt = time;
  }

  void _move(Offset p, Size s) {
    if (!drawing || cur.length < 4) return;
    final (x, y) = _pt(p, s);
    final lx = cur[cur.length - 2], ly = cur[cur.length - 1];
    if ((x - lx).abs() + (y - ly).abs() < 8) return;
    cur.addAll([x, y]);
    _buf.addAll([x, y]);
  }

  void _up() {
    if (!drawing) return;
    drawing = false;
    _flush();
    curUntil = time + 1.2;
  }

  void _cmd(String a) {
    if (!iDraw || m.phase != 'draw') return;
    session.input(me, {'a': a});
    cur = [];
    Fx.tap();
  }

  void _guess() {
    final t = field.text.trim();
    if (t.isEmpty || me < 0 || iDraw || iGot || m.phase != 'draw') return;
    session.input(me, {'a': 'guess', 't': t.length > 40 ? t.substring(0, 40) : t});
    field.clear();
  }

  // ------------------------------------------------------------ الواجهة

  String _name(int p) => p == me ? 'أنت' : session.nameOf(p);
  Color _col(int p) {
    final seats = widget.room.seats;
    return C.players[(p < seats.length ? seats[p] : p) % C.players.length];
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
                padding: const EdgeInsets.fromLTRB(kHudInset, 6, 10, 8),
                child: Column(
                  children: [
                    _players(),
                    const SizedBox(height: 6),
                    _wordLine(),
                    const SizedBox(height: 6),
                    Expanded(child: _board()),
                    const SizedBox(height: 6),
                    _bottom(),
                  ],
                ),
              ),
            ),
          if (ready && m.phase == 'reveal' && !m.over) Positioned.fill(child: IgnorePointer(child: Center(child: _revealCard()))),
          if (ready) NetBanner(session: session, players: m.players),
          if (showOver)
            Positioned.fill(
              child: ResultOverlay(
                winner: m.winner,
                scores: m.score,
                menuLabel: 'الغرفة',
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
    return SizedBox(
      height: 34,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          for (final p in m.alive)
            Container(
              margin: const EdgeInsets.only(left: 6),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(
                color: m.got[p] >= 0 ? const Color(0xFFDDF7E7) : Colors.white,
                borderRadius: BorderRadius.circular(17),
                border: Border.all(color: _col(p), width: 2.5),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (p == m.drawer && m.phase != 'count') const Icon(Icons.brush_rounded, size: 15, color: L.ink),
                  if (m.got[p] >= 0) const Icon(Icons.check_circle_rounded, size: 15, color: _green),
                  const SizedBox(width: 3),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 70),
                    child: Text(_name(p), maxLines: 1, overflow: TextOverflow.ellipsis, style: body(12.5, weight: FontWeight.w800, color: L.ink)),
                  ),
                  const SizedBox(width: 5),
                  Text('${m.score[p]}', style: body(13, weight: FontWeight.w900, color: darken(_col(p), 0.2))),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _wordLine() {
    String t;
    if (m.phase == 'count' || m.over) {
      t = 'سباق الرسم';
    } else if (m.phase == 'choose') {
      t = iDraw ? 'اختر كلمة لترسمها' : '${_name(m.drawer)} يختار كلمة...';
    } else if (m.word >= 0) {
      t = drawBank[m.word].$2;
    } else {
      t = m.mask;
    }
    final timed = m.phase == 'draw' || m.phase == 'choose';
    return Row(
      children: [
        Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), boxShadow: [BoxShadow(color: alpha(Colors.black, 0.25), offset: const Offset(0, 4))]),
            child: Column(
              children: [
                if (m.phase == 'draw')
                  Text(
                    iDraw ? 'ارسم: (لا تكتب حروفًا)' : (iGot ? 'عرفتها! انتظر الباقين' : 'خمّن الكلمة (عدد الحروف):'),
                    style: body(11.5, weight: FontWeight.w700, color: L.muted),
                  ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(t, textDirection: TextDirection.rtl, style: display(m.phase == 'draw' && m.word < 0 ? 24 : 26, color: L.ink)),
                ),
              ],
            ),
          ),
        ),
        if (timed) ...[
          const SizedBox(width: 8),
          SizedBox(width: 46, height: 46, child: CustomPaint(painter: _Clock(this))),
        ],
      ],
    );
  }

  Widget _board() {
    if (m.phase == 'choose' && iDraw && m.opts.length == 3) {
      return Center(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('اختر كلمة', style: display(30, color: Colors.white)),
              const SizedBox(height: 10),
              for (var i = 0; i < 3; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: SizedBox(
                    width: 260,
                    child: BigButton(label: drawBank[m.opts[i]].$2, color: const Color(0xFFF59E0B), onTap: () => session.input(me, {'a': 'pick', 'i': i})),
                  ),
                ),
            ],
          ),
        ),
      );
    }
    return LayoutBuilder(builder: (context, box) {
      final side = math.min(box.maxWidth, box.maxHeight);
      final size = Size(side, side);
      return Center(
        child: Container(
          width: side,
          height: side,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            boxShadow: [BoxShadow(color: alpha(Colors.black, 0.3), offset: const Offset(0, 6))],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanStart: (d) => _down(d.localPosition, size),
              onPanUpdate: (d) => _move(d.localPosition, size),
              onPanEnd: (_) => _up(),
              onPanCancel: _up,
              child: Stack(
                children: [
                  Positioned.fill(child: CustomPaint(painter: _Paper(this))),
                  if (m.phase == 'choose' && !iDraw)
                    Center(child: Text('${_name(m.drawer)} يختار...', style: body(16, weight: FontWeight.w800, color: L.muted))),
                  if (m.phase == 'count')
                    Center(child: Text('استعدّوا!', style: display(34, color: L.muted))),
                ],
              ),
            ),
          ),
        ),
      );
    });
  }

  Widget _bottom() {
    if (m.over || m.phase == 'count' || m.phase == 'reveal') return const SizedBox(height: 50);
    if (iDraw) {
      if (m.phase != 'draw') return const SizedBox(height: 50);
      return SizedBox(
        height: 50,
        child: Row(
          children: [
            Expanded(
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (var i = 0; i < _inks.length; i++)
                    GestureDetector(
                      onTap: () => setState(() => ink = i),
                      child: Container(
                        width: 34,
                        height: 34,
                        margin: const EdgeInsets.symmetric(horizontal: 3, vertical: 8),
                        decoration: BoxDecoration(
                          color: _inks[i],
                          shape: BoxShape.circle,
                          border: Border.all(color: i == ink ? _gold : (i == 7 ? L.muted : Colors.white), width: i == ink ? 4 : 2),
                        ),
                        child: i == 7 ? const Icon(Icons.auto_fix_normal_rounded, size: 17, color: L.ink) : null,
                      ),
                    ),
                ],
              ),
            ),
            _tool(Icons.line_weight_rounded, () => setState(() => width = (width + 1) % 3), label: '${width + 1}'),
            _tool(Icons.undo_rounded, () => _cmd('undo')),
            _tool(Icons.delete_outline_rounded, () => _cmd('clear')),
          ],
        ),
      );
    }
    final fresh = time - noteAt < 2.5;
    if (m.phase != 'draw' || iGot || me < 0) {
      return SizedBox(
        height: 50,
        child: Center(
          child: Text(fresh ? note : (me < 0 ? 'أنت تتفرّج' : (iGot ? 'عرفتها! انتظر البقية' : '')), style: body(15, weight: FontWeight.w800, color: fresh ? noteColor : Colors.white)),
        ),
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (fresh) Text(note, style: body(13.5, weight: FontWeight.w800, color: noteColor)),
        SizedBox(
          height: 50,
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: field,
                  focusNode: focus,
                  maxLength: 40,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) {
                    _guess();
                    focus.requestFocus();
                  },
                  style: body(16, weight: FontWeight.w800, color: L.ink),
                  decoration: InputDecoration(
                    counterText: '',
                    hintText: 'اكتب تخمينك...',
                    filled: true,
                    fillColor: Colors.white,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _tool(Icons.send_rounded, _guess, color: _green),
            ],
          ),
        ),
      ],
    );
  }

  Widget _tool(IconData i, VoidCallback onTap, {String? label, Color color = Colors.white}) => Pressable(
        onTap: onTap,
        child: Container(
          width: 44,
          height: 44,
          margin: const EdgeInsets.only(right: 6),
          decoration: BoxDecoration(color: color, shape: BoxShape.circle, boxShadow: [BoxShadow(color: alpha(Colors.black, 0.25), offset: const Offset(0, 3))]),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Icon(i, color: color == Colors.white ? L.ink : Colors.white, size: 22),
              if (label != null) Positioned(bottom: 2, child: Text(label, style: body(10, weight: FontWeight.w900, color: L.ink))),
            ],
          ),
        ),
      );

  Widget _revealCard() {
    final w = m.word >= 0 ? drawBank[m.word].$2 : '';
    final gains = [for (final p in m.alive) if (m.gain[p] > 0) p];
    return Container(
      width: 260,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: _gold, width: 4),
        boxShadow: [BoxShadow(color: alpha(Colors.black, 0.35), offset: const Offset(0, 6))],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('الكلمة كانت', style: body(14, weight: FontWeight.w700, color: L.muted)),
          FittedBox(fit: BoxFit.scaleDown, child: Text(w, style: display(34, color: L.ink))),
          const SizedBox(height: 6),
          if (gains.isEmpty)
            Text('لم يعرفها أحد!', style: body(15, weight: FontWeight.w800, color: const Color(0xFFE5484D)))
          else
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final p in gains)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(color: lighten(_col(p), 0.8), borderRadius: BorderRadius.circular(10)),
                    child: Text('${_name(p)} +${m.gain[p]}', style: body(13, weight: FontWeight.w800, color: L.ink)),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

/// ورقة الرسم: الخطوط من السيرفر + الخط اللي أرسمه هسة
class _Paper extends CustomPainter {
  _Paper(this.s) : super(repaint: s.frame);
  final _DrawState s;

  void _stroke(Canvas canvas, Size size, List<int> st) {
    if (st.length < 4) return;
    final k = size.width / 1000;
    final p = Paint()
      ..color = _inks[st[0].clamp(0, _inks.length - 1)]
      ..strokeWidth = _widths[st[1].clamp(0, 2)] * k
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    if (st.length == 4) {
      canvas.drawCircle(Offset(st[2] * k, st[3] * k), p.strokeWidth / 2, p..style = PaintingStyle.fill);
      return;
    }
    final path = Path()..moveTo(st[2] * k, st[3] * k);
    for (var i = 4; i + 1 < st.length; i += 2) {
      path.lineTo(st[i] * k, st[i + 1] * k);
    }
    canvas.drawPath(path, p);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final m = s.m;
    for (final st in m.strokes) {
      _stroke(canvas, size, st);
    }
    if (s.cur.isNotEmpty && (s.drawing || s.time < s.curUntil) && m.phase == 'draw') _stroke(canvas, size, s.cur);
  }

  @override
  bool shouldRepaint(_Paper old) => true;
}

/// ساعة الوقت الدائرية
class _Clock extends CustomPainter {
  _Clock(this.s) : super(repaint: s.frame);
  final _DrawState s;

  @override
  void paint(Canvas canvas, Size size) {
    final m = s.m;
    final total = m.phase == 'draw' ? m.drawTime : DrawModel.chooseTime;
    final f = (m.timeLeft / total).clamp(0.0, 1.0);
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2 - 3;
    canvas.drawCircle(c, r + 3, Paint()..color = Colors.white);
    canvas.drawArc(Rect.fromCircle(center: c, radius: r - 2), -math.pi / 2, math.pi * 2 * f, false,
        Paint()..style = PaintingStyle.stroke..strokeWidth = 5..strokeCap = StrokeCap.round..color = f < 0.2 ? const Color(0xFFE5484D) : const Color(0xFFF59E0B));
    final tp = TextPainter(text: TextSpan(text: '${m.timeLeft.ceil()}', style: body(15, weight: FontWeight.w900, color: L.ink)), textDirection: TextDirection.ltr)..layout();
    tp.paint(canvas, c - Offset(tp.width / 2, tp.height / 2));
  }

  @override
  bool shouldRepaint(_Clock old) => true;
}

class _Backdrop extends StatelessWidget {
  const _Backdrop();

  @override
  Widget build(BuildContext context) => RepaintBoundary(child: CustomPaint(painter: _BackdropPainter()));
}

class _BackdropPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    paintWorld(canvas, Offset.zero & size, kWorld['draw']!);
    // خربشات أقلام خفيفة
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round
      ..color = alpha(Colors.white, 0.08);
    final rnd = math.Random(7);
    for (var i = 0; i < 9; i++) {
      final o = Offset(rnd.nextDouble() * size.width, rnd.nextDouble() * size.height);
      final path = Path()..moveTo(o.dx, o.dy);
      for (var k = 0; k < 5; k++) {
        path.relativeQuadraticBezierTo(20 + rnd.nextDouble() * 30, -30 + rnd.nextDouble() * 60, 40 + rnd.nextDouble() * 30, 0);
      }
      canvas.drawPath(path, p);
    }
  }

  @override
  bool shouldRepaint(_BackdropPainter old) => false;
}

/// أيقونة اللعبة: ورقة عليها رسمة بيت وقلم
class DrawIcon extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final paper = RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.1, h * 0.14, w * 0.66, h * 0.7), Radius.circular(w * 0.07));
    canvas.drawRRect(paper.shift(Offset(0, h * 0.035)), Paint()..color = const Color(0x55000000));
    canvas.drawRRect(paper, Paint()..color = Colors.white);
    final ln = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.035
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    // بيت
    canvas.drawPath(
      Path()
        ..moveTo(w * 0.22, h * 0.48)
        ..lineTo(w * 0.43, h * 0.3)
        ..lineTo(w * 0.64, h * 0.48),
      ln..color = const Color(0xFFE5484D),
    );
    canvas.drawRect(Rect.fromLTWH(w * 0.27, h * 0.48, w * 0.32, h * 0.25), ln..color = const Color(0xFF3D8BFF));
    canvas.drawCircle(Offset(w * 0.62, h * 0.26), w * 0.05, ln..color = const Color(0xFFFFC53D));
    // قلم
    canvas.save();
    canvas.translate(w * 0.72, h * 0.62);
    canvas.rotate(0.7);
    final body = RRect.fromRectAndRadius(Rect.fromLTWH(-w * 0.06, -h * 0.34, w * 0.12, h * 0.4), Radius.circular(w * 0.03));
    canvas.drawRRect(body, Paint()..color = const Color(0xFFFFD34D));
    canvas.drawRect(Rect.fromLTWH(-w * 0.06, -h * 0.34, w * 0.12, h * 0.06), Paint()..color = const Color(0xFFFF8A8E));
    canvas.drawPath(
      Path()
        ..moveTo(-w * 0.06, h * 0.06)
        ..lineTo(w * 0.06, h * 0.06)
        ..lineTo(0, h * 0.16)
        ..close(),
      Paint()..color = const Color(0xFFF5D6A8),
    );
    canvas.drawCircle(Offset(0, h * 0.145), w * 0.018, Paint()..color = const Color(0xFF22252B));
    canvas.restore();
  }

  @override
  bool shouldRepaint(DrawIcon old) => false;
}
