import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/fit.dart';
import '../core/fx.dart';
import '../core/loop.dart';
import '../core/sfx.dart';
import '../logic/ship_logic.dart';
import '../net/room.dart';
import '../net/session.dart';
import '../ui/kit.dart';
import '../ui/online.dart';
import '../ui/theme.dart';

/// سفينة الكنز: لعبة تعاونية، كل واحد بتلفونه وإله دور (الدفة، المجاديف، المراقبة، الإصلاح).
/// النهر ينرسم بالكود، والضباب يغطي البعيد عن الكل إلا المراقب (السيرفر ما يدز الصخور البعيدة).
class ShipGame extends StatefulWidget {
  const ShipGame({super.key, required this.room});
  final RoomConn room;

  @override
  State<ShipGame> createState() => _ShipState();
}

const _water = Color(0xFF1E88C8);
const _gold = Color(0xFFFFC83D);
const _red = Color(0xFFE5484D);
const roleNames = {'helm': 'الدفة', 'oars': 'المجاديف', 'look': 'المراقبة', 'fix': 'الإصلاح'};
const roleHelp = {
  'helm': 'وجّه السفينة يمينًا ويسارًا بعيدًا عن الصخور.',
  'oars': 'اضغط «جدّف» لتسرع السفينة، فهي تبطئ وحدها.',
  'look': 'أنت وحدك ترى البعيد! نبّه الدفة: يسار أو يمين.',
  'fix': 'كل صدمة تفتح ثقبًا يُغرق السفينة. اضغط الثقب 3 مرات لتسدّه.',
};
const roleIcons = {'helm': Icons.explore_rounded, 'oars': Icons.rowing_rounded, 'look': Icons.visibility_rounded, 'fix': Icons.build_rounded};

class _ShipState extends LoopState<ShipGame> {
  late final OnlineSession<ShipModel> session = OnlineSession<ShipModel>(widget.room);

  ShipModel get m => session.model;
  @override
  bool get ready => session.ready;
  int get me => session.me;
  bool has(String r) => me >= 0 && m.has(me, r);

  String _sig = '';
  double endAt = 0, crashAt = -10;
  bool showOver = false;

  @override
  void initState() {
    super.initState();
    Sfx.preload(const ['pop', 'whoosh', 'hit', 'snap', 'gold', 'flap', 'win', 'drum', 'land']);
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
        case 'go':
          Sfx.play('whoosh', volume: 0.7);
        case 'row':
          if (has('oars')) Sfx.play('flap', volume: 0.35);
        case 'crash':
          crashAt = time;
          Sfx.play('hit');
          Fx.hit();
        case 'patch':
          if (has('fix')) Sfx.play('pop', volume: 0.5);
        case 'fixed':
          Sfx.play('snap', volume: 0.7);
        case 'warn':
          Sfx.play('pop', volume: 0.6);
        case 'harbor':
          Sfx.play('gold');
          Fx.mid();
        case 'win':
          endAt = time;
          Sfx.play('win');
          Fx.big();
        case 'sunk':
          endAt = time;
          Sfx.play('drum');
          Fx.big();
        case 'again':
          showOver = false;
      }
    }
    if (!ready) return;
    final sig = '${m.phase}|${m.stage}|${m.roles}|${m.holes.length}|${m.warn}|${me}';
    if (sig != _sig) {
      _sig = sig;
      setState(() {});
    }
    final shouldShow = m.over && time - endAt > 1.4;
    if (shouldShow != showOver) setState(() => showOver = shouldShow);
  }

  void _send(Map<String, dynamic> d) {
    if (!ready || m.phase != 'sail' || me < 0 || paused) return;
    session.input(me, d);
  }

  String _who(int p) => p == me ? 'أنت' : session.nameOf(p);

  @override
  Widget build(BuildContext context) {
    final short = MediaQuery.sizeOf(context).height < 640;
    return GameScaffold(
      onPause: openPause,
      room: widget.room,
      child: Stack(
        children: [
          const Positioned.fill(child: ColoredBox(color: Color(0xFF2E7D4F))),
          if (!ready)
            const NetWaiting()
          else ...[
            Positioned.fill(
              child: Column(
                children: [
                  Expanded(
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: ValueListenableBuilder<int>(
                            valueListenable: frame,
                            builder: (context, _, __) => CustomPaint(
                              painter: _RiverPainter(
                                m: m,
                                dist: session.lerp((s) => s.dist),
                                x: session.lerp((s) => s.x),
                                fog: !has('look') && !m.over,
                                time: time,
                                crash: (time - crashAt).clamp(0, 1).toDouble(),
                              ),
                            ),
                          ),
                        ),
                        SafeArea(bottom: false, child: Padding(padding: const EdgeInsets.fromLTRB(kHudInset, 8, 10, 0), child: _hud())),
                        if (m.warn != 0 && m.phase == 'sail') Align(alignment: const Alignment(0, -0.25), child: _warnSign(m.warn)),
                      ],
                    ),
                  ),
                  if (me >= 0 && !m.over) _controls(short),
                ],
              ),
            ),
            if (m.phase == 'count') Positioned.fill(child: _rolesCard()),
            if (m.phase == 'harbor') Positioned.fill(child: _harborCard()),
            NetBanner(session: session, players: m.players),
            if (showOver)
              Positioned.fill(
                child: ResultOverlay(
                  winner: m.success ? 0 : -1,
                  title: m.success ? 'وصلتم إلى الكنز!' : 'غرقت السفينة!',
                  titleColor: m.success ? _gold : _red,
                  subtitle: m.success ? 'عبرتم المراحل الخمس معًا.' : 'وصلتم إلى المرحلة ${m.stage + 1} من ${ShipModel.stages}.',
                  scores: const [],
                  menuLabel: 'الغرفة',
                  onMenu: roomMenu(context, session),
                  againLabel: againLabelOf(session),
                  footer: _stars(),
                  onAgain: restart,
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _stars() {
    final n = m.stars;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [for (var i = 0; i < 3; i++) Icon(Icons.star_rounded, size: 46, color: i < n ? _gold : const Color(0x33000000))],
        ),
        Text('درجة التعاون · صدمات: ${m.crashes}', style: body(14, weight: FontWeight.w800, color: L.muted)),
        if (tourFooter(session) case final f?) f,
      ],
    );
  }

  // ------------------------------------------------------------ الأعلى

  Widget _hud() {
    final hull = m.hull / 100;
    final hc = hull > 0.5 ? const Color(0xFF2FBF71) : (hull > 0.25 ? const Color(0xFFFF9F1C) : _red);
    final prog = (session.lerp((s) => s.dist) / ShipModel.length).clamp(0.0, 1.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            _pill(Text('المرحلة ${m.stage + 1}/${ShipModel.stages}', style: body(14, weight: FontWeight.w900, color: L.ink))),
            const SizedBox(width: 6),
            Expanded(
              child: _pill(
                Row(
                  children: [
                    Icon(Icons.sailing_rounded, size: 18, color: hc),
                    const SizedBox(width: 6),
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: LinearProgressIndicator(value: hull, minHeight: 10, color: hc, backgroundColor: const Color(0x22000000)),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text('${m.hull.round()}%', style: body(13, weight: FontWeight.w900, color: L.ink)),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(value: prog, minHeight: 6, color: _gold, backgroundColor: const Color(0x55FFFFFF)),
              ),
            ),
            const SizedBox(width: 6),
            Icon(m.stage == ShipModel.stages - 1 ? Icons.diamond_rounded : Icons.anchor_rounded, size: 18, color: Colors.white),
          ],
        ),
        if (me >= 0) ...[
          const SizedBox(height: 6),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: _pill(Text('دورك: ${m.roles[me].map((r) => roleNames[r]).join(' و')}', style: body(13, weight: FontWeight.w800, color: L.ink))),
          ),
        ],
      ],
    );
  }

  Widget _pill(Widget child) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 6, offset: Offset(0, 2))]),
        child: child,
      );

  Widget _warnSign(int d) {
    final who = m.whoHas('look');
    return IgnorePointer(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(color: _gold, borderRadius: BorderRadius.circular(18), border: Border.all(color: Colors.white, width: 3)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          textDirection: TextDirection.ltr,
          children: [
            if (d < 0) const Icon(Icons.arrow_back_rounded, size: 30, color: Color(0xFF3A2A00)),
            Text('${who >= 0 ? _who(who) : 'المراقب'}: ${d < 0 ? 'يسارًا!' : 'يمينًا!'}', style: body(18, weight: FontWeight.w900, color: const Color(0xFF3A2A00))),
            if (d > 0) const Icon(Icons.arrow_forward_rounded, size: 30, color: Color(0xFF3A2A00)),
          ],
        ),
      ),
    );
  }

  // ------------------------------------------------------------ الأزرار حسب الدور

  Widget _controls(bool short) {
    final roles = m.roles[me];
    final h = short ? 104.0 : 128.0;
    return Container(
      color: const Color(0xFF6B4423),
      padding: EdgeInsets.fromLTRB(kHudInset - 4, 8, 8, 8 + MediaQuery.paddingOf(context).bottom),
      child: SizedBox(
        height: h,
        child: Row(
          textDirection: TextDirection.ltr,
          children: [
            for (final r in roles) ...[
              if (r != roles.first) const SizedBox(width: 8),
              Expanded(child: _panel(r)),
            ],
          ],
        ),
      ),
    );
  }

  Widget _panel(String role) {
    final sail = m.phase == 'sail';
    Widget inner;
    switch (role) {
      case 'helm':
        inner = Row(
          textDirection: TextDirection.ltr,
          children: [
            Expanded(child: _hold(Icons.arrow_back_rounded, -1, enabled: sail)),
            const SizedBox(width: 6),
            Expanded(child: _hold(Icons.arrow_forward_rounded, 1, enabled: sail)),
          ],
        );
      case 'oars':
        inner = _btn(label: 'جدّف!', icon: Icons.rowing_rounded, color: const Color(0xFF3B82F6), onDown: () => _send({'a': 'row'}), enabled: sail);
      case 'look':
        inner = Row(
          textDirection: TextDirection.ltr,
          children: [
            Expanded(child: _btn(label: 'يسار', icon: Icons.arrow_back_rounded, color: const Color(0xFFFF9F1C), onDown: () => _send({'a': 'warn', 'd': -1}), enabled: sail)),
            const SizedBox(width: 6),
            Expanded(child: _btn(label: 'يمين', icon: Icons.arrow_forward_rounded, color: const Color(0xFFFF9F1C), onDown: () => _send({'a': 'warn', 'd': 1}), enabled: sail)),
          ],
        );
      default:
        inner = m.holes.isEmpty
            ? Center(child: Text('البدن سليم', style: body(15, weight: FontWeight.w900, color: Colors.white70)))
            : Row(
                textDirection: TextDirection.ltr,
                children: [
                  for (var i = 0; i < m.holes.length; i++) ...[
                    if (i > 0) const SizedBox(width: 4),
                    Expanded(child: _hole(i)),
                  ],
                ],
              );
    }
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(roleIcons[role], size: 14, color: Colors.white70),
            const SizedBox(width: 4),
            Text(roleNames[role]!, style: body(12, weight: FontWeight.w900, color: Colors.white70)),
          ],
        ),
        const SizedBox(height: 4),
        Expanded(child: inner),
      ],
    );
  }

  Widget _hold(IconData icon, int d, {required bool enabled}) {
    final on = m.steer == d;
    return Listener(
      onPointerDown: (_) {
        _send({'a': 'steer', 'd': d});
        Fx.tap();
      },
      onPointerUp: (_) {
        if (m.steer == d) _send({'a': 'steer', 'd': 0});
      },
      onPointerCancel: (_) {
        if (m.steer == d) _send({'a': 'steer', 'd': 0});
      },
      child: Container(
        decoration: BoxDecoration(
          color: enabled ? (on ? const Color(0xFF2FBF71) : Colors.white) : Colors.white54,
          borderRadius: BorderRadius.circular(16),
          border: const Border(bottom: BorderSide(color: Color(0x44000000), width: 4)),
        ),
        child: Center(child: Icon(icon, size: 40, color: on ? Colors.white : L.ink)),
      ),
    );
  }

  Widget _btn({required String label, required IconData icon, required Color color, required VoidCallback onDown, required bool enabled}) {
    return Listener(
      onPointerDown: (_) {
        if (!enabled) return;
        onDown();
        Fx.tap();
      },
      child: Container(
        decoration: BoxDecoration(
          color: enabled ? color : color.withValues(alpha: 0.4),
          borderRadius: BorderRadius.circular(16),
          border: Border(bottom: BorderSide(color: darken(color, 0.3), width: 4)),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 30, color: Colors.white),
                Text(label, style: display(20, color: Colors.white)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _hole(int i) {
    final p = m.holes[i];
    return Listener(
      onPointerDown: (_) {
        _send({'a': 'fix', 'i': i});
        Fx.tap();
      },
      child: Container(
        decoration: BoxDecoration(color: const Color(0xFF3A2614), borderRadius: BorderRadius.circular(14), border: Border.all(color: _red, width: 2)),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Icon(Icons.water_drop_rounded, size: 26, color: const Color(0xFF7DD3FC).withValues(alpha: 1 - p * 0.7)),
            Positioned(
              left: 6,
              right: 6,
              bottom: 6,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(value: p.clamp(0, 1).toDouble(), minHeight: 5, color: _gold, backgroundColor: Colors.white24),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ------------------------------------------------------------ بطاقات

  Widget _card(List<Widget> children) => Container(
        color: const Color(0x66000000),
        alignment: Alignment.center,
        padding: const EdgeInsets.fromLTRB(kHudInset, 16, 16, 16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(22), border: const Border(bottom: BorderSide(color: Color(0x33000000), width: 5))),
            child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: children)),
          ),
        ),
      );

  Widget _rolesCard() {
    final left = (ShipModel.countdown - (m.time - m.phaseAt)).ceil().clamp(1, 9);
    return _card([
      Text('سفينة الكنز', style: display(26, color: _water)),
      const SizedBox(height: 4),
      Text('تعاونوا حتى تصلوا إلى الكنز!', style: body(15, weight: FontWeight.w800, color: L.muted)),
      const SizedBox(height: 10),
      if (me >= 0)
        for (final r in m.roles[me])
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                CircleAvatar(radius: 18, backgroundColor: _water, child: Icon(roleIcons[r], color: Colors.white, size: 20)),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('أنت: ${roleNames[r]}', style: body(16, weight: FontWeight.w900, color: L.ink)),
                      Text(roleHelp[r]!, style: body(13, weight: FontWeight.w700, color: L.muted)),
                    ],
                  ),
                ),
              ],
            ),
          ),
      Wrap(
        spacing: 6,
        runSpacing: 6,
        alignment: WrapAlignment.center,
        children: [
          for (var p = 0; p < m.players; p++)
            if (p != me && m.roles[p].isNotEmpty)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(color: const Color(0xFFEFF6FC), borderRadius: BorderRadius.circular(10)),
                child: Text('${_who(p)}: ${m.roles[p].map((r) => roleNames[r]).join(' و')}', style: body(12, weight: FontWeight.w800, color: L.ink)),
              ),
        ],
      ),
      const SizedBox(height: 10),
      Text('الإبحار بعد $left', style: display(22, color: L.ink)),
    ]);
  }

  Widget _harborCard() {
    return _card([
      const Icon(Icons.anchor_rounded, size: 44, color: _water),
      Text('وصلتم إلى الميناء ${m.stage + 1}!', style: display(24, color: L.ink)),
      const SizedBox(height: 4),
      Text('أُصلح البدن قليلًا. المرحلة التالية أصعب.', textAlign: TextAlign.center, style: body(15, weight: FontWeight.w800, color: L.muted)),
    ]);
  }
}

/// النهر: الضفاف والموج والصخور والسفينة، والضباب فوق.
class _RiverPainter extends CustomPainter {
  _RiverPainter({required this.m, required this.dist, required this.x, required this.fog, required this.time, required this.crash});
  final ShipModel m;
  final double dist, x, time, crash;
  final bool fog;

  @override
  void paint(Canvas canvas, Size size) {
    // قاعدة الملعب: بالتلفون النهر يملي الشاشة، والأعرض (تابلت/كمبيوتر) عمود بالنص والباقي عشب
    final f = fitField(size, (size.width / math.max(1, size.height)).clamp(0.42, 0.75).toDouble());
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF2E7D4F));
    canvas.save();
    canvas.translate(f.left, f.top);
    canvas.clipRect(Offset.zero & f.size);
    _river(canvas, f.size);
    canvas.restore();
  }

  void _river(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final shipY = h * 0.80;
    final k = shipY / 6.5; // بكسل لكل وحدة
    final bank = math.min(w * 0.08, 40.0);
    final rw = w - bank * 2;
    double sx(double v) => bank + v * rw;
    double sy(double wy) => shipY - (wy - dist) * k;

    // ماي
    canvas.drawRect(Offset.zero & size, Paint()..color = _water);
    // موج
    final wave = Paint()
      ..color = const Color(0x40FFFFFF)
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    for (var i = -2; i < 12; i++) {
      final wy = (dist ~/ 0.7) * 0.7 + i * 0.7;
      final y = sy(wy);
      for (var j = 0; j < 4; j++) {
        final ox = bank + ((j * 0.27 + (i * 0.13) % 1) % 1) * rw;
        canvas.drawLine(Offset(ox, y), Offset(ox + 18, y), wave);
      }
    }
    // الضفاف
    final grass = Paint()..color = const Color(0xFF2E7D4F);
    final sand = Paint()..color = const Color(0xFFE8C98A);
    for (final side in [0, 1]) {
      final path = Path();
      final sand2 = Path();
      final edge = side == 0 ? 0.0 : w;
      path.moveTo(edge, -10);
      sand2.moveTo(edge, -10);
      for (var y = -10.0; y <= h + 10; y += 10) {
        final wy = dist + (shipY - y) / k;
        final bump = math.sin(wy * 1.3 + side * 2) * bank * 0.25;
        final bx = side == 0 ? bank + bump : w - bank - bump;
        path.lineTo(bx - (side == 0 ? 4 : -4), y);
        sand2.lineTo(bx, y);
      }
      path.lineTo(edge, h + 10);
      sand2.lineTo(edge, h + 10);
      canvas.drawPath(sand2, sand);
      canvas.drawPath(path, grass);
    }
    // خط الميناء / جزيرة الكنز
    final py = sy(ShipModel.length);
    if (py > -40 && py < h) {
      final last = m.stage == ShipModel.stages - 1;
      canvas.drawRect(Rect.fromLTWH(0, py - 14, w, 14), Paint()..color = last ? const Color(0xFFE8C98A) : const Color(0xFF8B5A2B));
      if (last) {
        final c = Offset(w / 2, py - 24);
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: c, width: 34, height: 22), const Radius.circular(4)), Paint()..color = const Color(0xFF8B5A2B));
        canvas.drawRect(Rect.fromCenter(center: c.translate(0, -6), width: 34, height: 4), Paint()..color = _gold);
      }
    }
    // الصخور
    for (var i = 0; i < m.hit.length; i++) {
      final ry = m.rocks[i * 3 + 1];
      final y = sy(ry);
      if (y < -60 || y > h + 60) continue;
      final r = m.rocks[i * 3 + 2] * rw;
      final c = Offset(sx(m.rocks[i * 3]), y);
      canvas.drawCircle(c.translate(0, r * 0.25), r * 1.05, Paint()..color = const Color(0x33000000));
      canvas.drawCircle(c, r, Paint()..color = m.hit[i] ? const Color(0xFF5A5A5A) : const Color(0xFF7A7F87));
      canvas.drawCircle(c.translate(-r * 0.3, -r * 0.3), r * 0.45, Paint()..color = const Color(0x33FFFFFF));
      canvas.drawCircle(c, r + 4 + math.sin(time * 3 + i) * 2, Paint()
        ..color = const Color(0x55FFFFFF)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2);
    }
    // السفينة
    final shipX = sx(x);
    final sw = ShipModel.shipW * rw;
    final sl = sw * 2.6;
    final shake = crash < 0.4 ? math.sin(crash * 60) * 4 * (1 - crash / 0.4) : 0.0;
    canvas.save();
    canvas.translate(shipX + shake, shipY);
    canvas.rotate(m.steer * 0.12);
    final hull = Path()
      ..moveTo(0, -sl * 0.6)
      ..quadraticBezierTo(sw * 1.1, -sl * 0.2, sw, sl * 0.4)
      ..lineTo(-sw, sl * 0.4)
      ..quadraticBezierTo(-sw * 1.1, -sl * 0.2, 0, -sl * 0.6)
      ..close();
    canvas.drawPath(hull.shift(const Offset(0, 4)), Paint()..color = const Color(0x44000000));
    canvas.drawPath(hull, Paint()..color = const Color(0xFF8B5A2B));
    canvas.drawPath(hull, Paint()
      ..color = const Color(0xFF5C3A1A)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3);
    // الشراع
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(0, -sl * 0.05), width: sw * 1.5, height: sl * 0.32), const Radius.circular(4)), Paint()..color = Colors.white);
    canvas.drawLine(Offset(0, -sl * 0.35), Offset(0, sl * 0.25), Paint()
      ..color = const Color(0xFF3A2614)
      ..strokeWidth = 3);
    // الثقوب
    for (var i = 0; i < m.holes.length; i++) {
      canvas.drawCircle(Offset((i - (m.holes.length - 1) / 2) * sw * 0.5, sl * 0.25), 3.5, Paint()..color = const Color(0xFF7DD3FC));
    }
    canvas.restore();
    // الضباب: كل اللي أبعد من [ShipModel.near]
    if (fog) {
      final fy = sy(dist + ShipModel.near);
      final rect = Rect.fromLTRB(0, 0, w, fy + k * 0.8);
      canvas.drawRect(
        rect,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: const [Color(0xF2DCE7EE), Color(0xE6DCE7EE), Color(0x00DCE7EE)],
            stops: [0, (fy / rect.height).clamp(0.0, 1.0), 1],
          ).createShader(rect),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _RiverPainter old) => true;
}

/// أيقونة اللعبة (احتياط إذا ماكو صورة): سفينة على الماي وصخرة وصندوق كنز.
class ShipIcon extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    canvas.save();
    canvas.translate((size.width - s) / 2, (size.height - s) / 2);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, s, s), Radius.circular(s * 0.22)), Paint()..color = _water);
    final wave = Paint()
      ..color = const Color(0x55FFFFFF)
      ..strokeWidth = s * 0.03
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 3; i++) {
      canvas.drawLine(Offset(s * (0.12 + i * 0.28), s * 0.78), Offset(s * (0.24 + i * 0.28), s * 0.78), wave);
    }
    canvas.drawCircle(Offset(s * 0.78, s * 0.3), s * 0.1, Paint()..color = const Color(0xFF7A7F87));
    // صندوق الكنز
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(s * 0.12, s * 0.16, s * 0.24, s * 0.16), Radius.circular(s * 0.03)), Paint()..color = const Color(0xFF8B5A2B));
    canvas.drawRect(Rect.fromLTWH(s * 0.12, s * 0.21, s * 0.24, s * 0.03), Paint()..color = _gold);
    // السفينة
    final hull = Path()
      ..moveTo(s * 0.22, s * 0.6)
      ..lineTo(s * 0.78, s * 0.6)
      ..lineTo(s * 0.68, s * 0.74)
      ..lineTo(s * 0.32, s * 0.74)
      ..close();
    canvas.drawPath(hull, Paint()..color = const Color(0xFF8B5A2B));
    canvas.drawLine(Offset(s * 0.5, s * 0.6), Offset(s * 0.5, s * 0.3), Paint()
      ..color = const Color(0xFF3A2614)
      ..strokeWidth = s * 0.025);
    final sail = Path()
      ..moveTo(s * 0.52, s * 0.32)
      ..lineTo(s * 0.72, s * 0.56)
      ..lineTo(s * 0.52, s * 0.56)
      ..close();
    canvas.drawPath(sail, Paint()..color = Colors.white);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}
