import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/fx.dart';
import '../net/room.dart';
import 'art.dart';
import 'kit.dart';
import 'theme.dart';

/// الغرفة كـ«مكان» (فكرة غرف Party Animals): اللاعبين واقفين بشخصياتهم على أرضية،
/// كل واحد بلون مقعده وصورته واسمه، يتنفّسون بحركة خفيفة.
/// - تضغط على شخصيتك: تقفز وتطلع قائمة تفاعلات صغيرة، واللي تختاره يطلع فوق راسك عند الكل (`emo`).
/// - تفاعل أي لاعب (من الغرفة أو من اللعبة) يخلّي شخصيته تقفز وفوقها فقاعة.
/// - تضغط على لاعب ثاني: قائمة الإدارة/الإبلاغ (من الغرفة نفسها).
/// - المقاعد الفاضية لحد الحد: ظل ينتظر، وصاحب الغرفة يگدر يضيف كمبيوتر منها.
class LobbyStage extends StatefulWidget {
  const LobbyStage({
    super.key,
    required this.room,
    required this.onPlayer,
    required this.slots,
    this.onAddBot,
  });

  final RoomConn room;

  /// ضغطة على لاعب غيري
  final void Function(NetPlayer p) onPlayer;

  /// كم مقعد يبين (اللاعبين + الفاضي لحد الحد)
  final int slots;

  /// null = ما يگدر يضيف كمبيوتر
  final VoidCallback? onAddBot;

  @override
  State<LobbyStage> createState() => _LobbyStageState();
}

class _Bubble {
  _Bubble(this.text, this.at);
  final String text;
  final DateTime at;
}

class _LobbyStageState extends State<LobbyStage> with SingleTickerProviderStateMixin {
  late final AnimationController _t = AnimationController(vsync: this, duration: const Duration(seconds: 1000))..repeat();
  StreamSubscription<NetEmo>? _sub;
  final _jumps = <int, DateTime>{};
  final _bubbles = <int, _Bubble>{};
  bool _picker = false;

  RoomConn get room => widget.room;

  @override
  void initState() {
    super.initState();
    _sub = room.emos.listen((e) {
      if (!mounted || e.i < 0 || e.i >= kReactions.length) return;
      setState(() {
        _jumps[e.seat] = DateTime.now();
        _bubbles[e.seat] = _Bubble(kReactions[e.i], DateTime.now());
      });
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _t.dispose();
    super.dispose();
  }

  void _tapMe() {
    setState(() {
      _jumps[room.mySeat] = DateTime.now();
      _picker = !_picker;
    });
    Fx.tap();
  }

  void _send(int i) {
    room.emo(i);
    setState(() {
      _picker = false;
      // نبينه فوراً عندي (السيرفر يرجّعه للكل)
      _jumps[room.mySeat] = DateTime.now();
      _bubbles[room.mySeat] = _Bubble(kReactions[i], DateTime.now());
    });
  }

  @override
  Widget build(BuildContext context) {
    final players = room.players;
    final n = math.max(widget.slots, players.length);
    // صفين إذا أكثر من 4 (الصف الورا أصغر شوية)
    final back = n > 4 ? n - (n / 2).ceil() : 0;
    final front = n - back;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: Container(
          height: back > 0 ? 300 : 210,
          decoration: const BoxDecoration(
            boxShadow: [BoxShadow(color: L.sky2, offset: Offset(0, 5))],
          ),
          child: Stack(children: [
            Positioned.fill(child: CustomPaint(painter: _RoomPainter(back > 0 ? 0.4 : 0.62))),
            Positioned.fill(
              child: AnimatedBuilder(
                animation: _t,
                builder: (context, _) {
                  final now = DateTime.now();
                  _bubbles.removeWhere((_, b) => now.difference(b.at).inMilliseconds > 2200);
                  return Column(children: [
                    const Spacer(),
                    if (back > 0) _row(players, front, n, 0.8, now),
                    _row(players, 0, front, 1, now),
                    const SizedBox(height: 10),
                  ]);
                },
              ),
            ),
          ]),
        ),
      ),
      AnimatedSize(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        child: _picker ? _reactions() : const SizedBox(width: double.infinity),
      ),
      if (room.mySeat >= 0 && !_picker)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text('اضغط على شخصيتك لترسل تفاعلًا', style: body(12.5, weight: FontWeight.w700, color: L.muted)),
        ),
    ]);
  }

  Widget _row(List<NetPlayer> players, int from, int to, double scale, DateTime now) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        for (var i = from; i < to; i++)
          Expanded(
            child: i < players.length ? _character(players[i], scale, now) : _empty(scale),
          ),
      ],
    );
  }

  Widget _character(NetPlayer p, double scale, DateTime now) {
    final col = C.players[p.seat % C.players.length];
    final me = p.seat == room.mySeat;
    final t = _t.lastElapsedDuration?.inMilliseconds ?? 0;
    // تنفّس خفيف، كل واحد بطوره
    final breathe = math.sin(t / 520 + p.seat * 1.7);
    // القفزة: نص ثانية
    var jump = 0.0;
    final ja = _jumps[p.seat];
    if (ja != null) {
      final f = now.difference(ja).inMilliseconds / 520;
      if (f >= 0 && f < 1) jump = math.sin(f * math.pi) * 34;
    }
    final bubble = _bubbles[p.seat];
    final off = !p.on;
    final s = 62.0 * scale;
    final torso = Container(
      width: s,
      height: s * 0.82,
      decoration: BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [lighten(col, 0.12), darken(col, 0.08)]),
        borderRadius: BorderRadius.vertical(top: Radius.circular(s * 0.5), bottom: Radius.circular(s * 0.22)),
        border: Border.all(color: darken(col, 0.3), width: 2.5),
      ),
      alignment: const Alignment(0, -0.1),
      child: p.bot
          ? Icon(Icons.smart_toy_rounded, color: Colors.white, size: s * 0.46)
          : Container(
              width: s * 0.62,
              height: s * 0.62,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: alpha(Colors.white, 0.92), shape: BoxShape.circle),
              child: Avatar(p.avatar, size: s * 0.42),
            ),
    );
    final figure = Column(mainAxisSize: MainAxisSize.min, children: [
      // تاج المدير
      SizedBox(
        height: 18 * scale,
        child: p.seat == room.host && !room.isPublic ? Icon(Icons.workspace_premium_rounded, color: const Color(0xFFFFB627), size: 20 * scale) : null,
      ),
      Transform.scale(scaleY: 1 + breathe * 0.025, scaleX: 1 - breathe * 0.015, alignment: Alignment.bottomCenter, child: torso),
      // رجلين
      Row(mainAxisSize: MainAxisSize.min, children: [
        for (var k = 0; k < 2; k++)
          Container(
            width: s * 0.2,
            height: s * 0.11,
            margin: EdgeInsets.symmetric(horizontal: s * 0.08),
            decoration: BoxDecoration(color: darken(col, 0.35), borderRadius: BorderRadius.circular(6)),
          ),
      ]),
    ]);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: me ? _tapMe : () => widget.onPlayer(p),
      child: Opacity(
        opacity: off ? 0.45 : 1,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          // فقاعة التفاعل
          SizedBox(
            height: 34 * scale,
            child: bubble == null
                ? (off ? Text('z z', style: body(14, weight: FontWeight.w900, color: L.muted)) : null)
                : _bubble(bubble, now),
          ),
          Stack(alignment: Alignment.bottomCenter, clipBehavior: Clip.none, children: [
            // ظل على الأرض يصغر بالقفزة
            Positioned(
              bottom: -4,
              child: Container(
                width: s * (0.9 - jump / 140),
                height: 10,
                decoration: BoxDecoration(color: alpha(Colors.black, 0.18), borderRadius: BorderRadius.circular(10)),
              ),
            ),
            Transform.translate(offset: Offset(0, -jump), child: figure),
          ]),
          const SizedBox(height: 6),
          Container(
            constraints: BoxConstraints(maxWidth: s * 1.5),
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(
              color: me ? col : alpha(Colors.white, 0.92),
              borderRadius: BorderRadius.circular(10),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(me ? 'أنت' : p.name, maxLines: 1, style: body(12 * scale + 1, weight: FontWeight.w900, color: me ? Colors.white : L.ink)),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _bubble(_Bubble b, DateTime now) {
    final age = now.difference(b.at).inMilliseconds;
    final pop = Curves.easeOutBack.transform((age / 260).clamp(0.0, 1.0));
    final fade = age > 1800 ? (1 - (age - 1800) / 400).clamp(0.0, 1.0) : 1.0;
    final short = b.text.length <= 2;
    return Opacity(
      opacity: fade,
      child: Transform.scale(
        scale: pop,
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: short ? 6 : 8, vertical: 2),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            boxShadow: const [BoxShadow(color: Color(0x261E325A), blurRadius: 6, offset: Offset(0, 2))],
          ),
          child: FittedBox(child: Text(b.text, style: short ? const TextStyle(fontSize: 20) : body(12, weight: FontWeight.w900, color: L.ink))),
        ),
      ),
    );
  }

  /// مقعد فاضي: ظل ينتظر، أو «+ كمبيوتر» لصاحب الغرفة
  Widget _empty(double scale) {
    final s = 62.0 * scale;
    final add = widget.onAddBot;
    final w = Column(mainAxisSize: MainAxisSize.min, children: [
      SizedBox(height: 34 * scale + 18 * scale),
      Container(
        width: s,
        height: s * 0.82 + s * 0.11,
        decoration: BoxDecoration(
          color: alpha(Colors.white, add != null ? 0.55 : 0.3),
          borderRadius: BorderRadius.vertical(top: Radius.circular(s * 0.5), bottom: Radius.circular(s * 0.22)),
          border: Border.all(color: alpha(Colors.white, 0.8), width: 2),
        ),
        child: Icon(add != null ? Icons.add_rounded : Icons.hourglass_empty_rounded, color: alpha(L.ink, add != null ? 0.6 : 0.3), size: s * 0.4),
      ),
      const SizedBox(height: 6),
      Text(add != null ? 'كمبيوتر' : '...', style: body(11.5, weight: FontWeight.w800, color: alpha(L.ink, 0.55))),
    ]);
    return add == null ? w : Pressable(onTap: add, child: w);
  }

  Widget _reactions() {
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: const [BoxShadow(color: L.sky2, offset: Offset(0, 4))],
      ),
      child: Wrap(
        alignment: WrapAlignment.center,
        spacing: 6,
        runSpacing: 6,
        children: [
          for (var i = 0; i < kReactions.length; i++)
            Pressable(
              onTap: () => _send(i),
              child: Container(
                padding: EdgeInsets.symmetric(horizontal: kReactions[i].length <= 2 ? 8 : 10, vertical: 4),
                decoration: BoxDecoration(color: const Color(0xFFF1F5FA), borderRadius: BorderRadius.circular(14)),
                child: Text(kReactions[i], style: kReactions[i].length <= 2 ? const TextStyle(fontSize: 24) : body(13.5, weight: FontWeight.w800, color: L.ink)),
              ),
            ),
        ],
      ),
    );
  }
}

/// المكان: جدار بلون فاتح ونافذة وأرضية خشب (بالكود)
class _RoomPainter extends CustomPainter {
  const _RoomPainter(this.floorAt);

  /// وين تبدي الأرضية (نسبة من الطول): بصفين تبدي أعلى حتى الصف الورا يوقف عليها
  final double floorAt;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final floorY = h * floorAt;
    // الجدار
    canvas.drawRect(
      Rect.fromLTWH(0, 0, w, floorY),
      Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFBFE3FF), Color(0xFFE3F2FF)]).createShader(Rect.fromLTWH(0, 0, w, floorY)),
    );
    // نقشة نقاط خفيفة على الجدار
    final dot = Paint()..color = const Color(0x22FFFFFF);
    for (var y = 14.0; y < floorY - 10; y += 26) {
      for (var x = (y ~/ 26).isEven ? 14.0 : 27.0; x < w; x += 26) {
        canvas.drawCircle(Offset(x, y), 3, dot);
      }
    }
    // نافذة
    final win = RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.08, floorY * 0.14, w * 0.2, floorY * 0.48), const Radius.circular(12));
    canvas.drawRRect(win.inflate(4), Paint()..color = const Color(0xFFFFFFFF));
    canvas.drawRRect(win, Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF7CC8FF), Color(0xFFCDEBFF)]).createShader(win.outerRect));
    final bar = Paint()
      ..color = Colors.white
      ..strokeWidth = 3;
    canvas.drawLine(Offset(win.center.dx, win.top), Offset(win.center.dx, win.bottom), bar);
    canvas.drawLine(Offset(win.left, win.center.dy), Offset(win.right, win.center.dy), bar);
    // لوحة على الجدار
    final frame = RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.72, floorY * 0.2, w * 0.18, floorY * 0.34), const Radius.circular(8));
    canvas.drawRRect(frame.inflate(4), Paint()..color = const Color(0xFFFFC75A));
    canvas.drawRRect(frame, Paint()..color = const Color(0xFFFFF4D6));
    final hill = Path()
      ..moveTo(frame.left, frame.bottom)
      ..quadraticBezierTo(frame.center.dx - 6, frame.top + frame.height * 0.3, frame.right, frame.bottom)
      ..close();
    canvas.drawPath(hill, Paint()..color = const Color(0xFF7ED492));
    canvas.drawCircle(Offset(frame.right - 10, frame.top + 10), 5, Paint()..color = const Color(0xFFFF9F43));
    // حافة الجدار
    canvas.drawRect(Rect.fromLTWH(0, floorY - 6, w, 6), Paint()..color = const Color(0xFFFFFFFF));
    // الأرضية خشب
    final floor = Rect.fromLTWH(0, floorY, w, h - floorY);
    canvas.drawRect(floor, Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFE9B97A), Color(0xFFD49A5A)]).createShader(floor));
    final plank = Paint()
      ..color = const Color(0x22000000)
      ..strokeWidth = 1.5;
    for (var y = floorY + 16; y < h; y += 18) {
      canvas.drawLine(Offset(0, y), Offset(w, y), plank);
    }
    // سجادة بالنص
    final rug = Rect.fromCenter(center: Offset(w / 2, floorY + (h - floorY) * 0.62), width: w * 0.84, height: (h - floorY) * 0.55);
    canvas.drawOval(rug, Paint()..color = const Color(0xFFFF8FA3));
    canvas.drawOval(rug.deflate(8), Paint()
      ..color = const Color(0xFFFFD0D9)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3);
  }

  @override
  bool shouldRepaint(_RoomPainter old) => old.floorAt != floorAt;
}
