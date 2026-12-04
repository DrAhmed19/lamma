import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../core/fx.dart';
import '../core/perf.dart';
import '../core/profile.dart';
import '../core/skins.dart';
import '../net/room.dart';
import '../net/session.dart';
import 'icons.dart';
import 'react.dart';
import 'online.dart' show againLabelOf;
import 'share_card.dart';
import 'shop.dart' show CoinsEarned;
import 'theme.dart';

/// زر يصغر شوية عند الضغط.
class Pressable extends StatefulWidget {
  const Pressable({super.key, required this.child, this.onTap, this.scale = 0.95});
  final Widget child;
  final VoidCallback? onTap;
  final double scale;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  /// الإلغاء ممكن يجي وسط إعادة بناء الشاشة (الغرفة تتحدث وزر عليه ضغطة)؛ setState وقتها يكسر
  void _set(bool v) {
    if (!mounted || _down == v) return;
    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase == SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _down = v);
      });
    } else {
      setState(() => _down = v);
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: enabled ? (_) => _set(true) : null,
      onTapCancel: enabled ? () => _set(false) : null,
      onTapUp: enabled ? (_) => _set(false) : null,
      onTap: enabled
          ? () {
              Fx.tap();
              widget.onTap!();
            }
          : null,
      child: AnimatedScale(
        scale: _down ? widget.scale : 1,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}

/// زر رئيسي عريض
class BigButton extends StatelessWidget {
  const BigButton({
    super.key,
    required this.label,
    required this.onTap,
    this.color = C.accent,
    this.icon,
    this.filled = true,
  });
  final String label;
  final VoidCallback onTap;
  final Color color;
  final IconData? icon;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      child: Container(
        height: 56,
        padding: const EdgeInsets.symmetric(horizontal: 22),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          gradient: filled
              ? LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [lighten(color, 0.12), darken(color, 0.12)],
                )
              : null,
          color: filled ? null : alpha(Colors.white, 0.06),
          border: Border.all(
            color: filled ? alpha(Colors.white, 0.18) : C.line,
          ),
          boxShadow: filled
              ? [
                  BoxShadow(
                    color: alpha(color, 0.4),
                    blurRadius: 18,
                    offset: const Offset(0, 6),
                  )
                ]
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon != null) ...[
              Icon(icon, color: Colors.white, size: 22),
              const SizedBox(width: 8),
            ],
            Text(label, style: body(18, weight: FontWeight.w800)),
          ],
        ),
      ),
    );
  }
}

/// زر/بطاقة بحافة سفلية سميكة (نمط لمّة الجديد). [child] داخل المحتوى.
class Chunky extends StatelessWidget {
  const Chunky({super.key, required this.color, required this.onTap, required this.child, this.radius = 22, this.edge = 6, this.padding = const EdgeInsets.all(14)});
  final Color color;
  final VoidCallback? onTap;
  final Widget child;
  final double radius, edge;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final dark = darken(color, 0.28);
    return Pressable(
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.only(bottom: edge),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(radius),
            gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [lighten(color, 0.16), color]),
            boxShadow: [BoxShadow(color: dark, offset: Offset(0, edge)), BoxShadow(color: alpha(const Color(0xFF1E325A), 0.14), blurRadius: 16, offset: Offset(0, edge + 4))],
          ),
          child: child,
        ),
      ),
    );
  }
}

/// زر نصي بحافة سفلية (للقوائم الفاتحة). [filled=false] = زر أبيض هادي.
class ChunkyButton extends StatelessWidget {
  const ChunkyButton({super.key, required this.label, required this.onTap, this.color = const Color(0xFF2E9BF0), this.icon, this.filled = true});
  final String label;
  final VoidCallback onTap;
  final Color color;
  final IconData? icon;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final fg = filled ? Colors.white : L.ink;
    return Chunky(
      color: filled ? color : Colors.white,
      onTap: onTap,
      radius: 18,
      edge: 5,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (icon != null) ...[Icon(icon, color: fg, size: 24), const SizedBox(width: 8)],
          Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: display(23, color: fg, shadows: filled ? const [Shadow(color: Color(0x33000000), offset: Offset(0, 2))] : null))),
        ],
      ),
    );
  }
}

/// زر دائري زجاجي صغير (الإيقاف مثلاً)
class GlassIconButton extends StatelessWidget {
  const GlassIconButton({super.key, required this.icon, required this.onTap, this.size = 44});
  final IconData icon;
  final VoidCallback onTap;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      scale: 0.88,
      // بدون تمويه الخلفية: هذا الزر فوق اللعبة طول الوقت، والتمويه يقطّع بالمتصفح
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Colors.white,
          boxShadow: [BoxShadow(color: alpha(const Color(0xFF1E325A), 0.35), offset: const Offset(0, 3))],
        ),
        child: Icon(icon, color: L.ink, size: size * 0.52),
      ),
    );
  }
}

/// اسم اللاعب [p] بكل الألعاب بنفس الطريقة: على الجهاز «أنت» إذا شخص واحد، والكمبيوتر
/// «الكمبيوتر» (أو «كمبيوتر 2» إذا أكثر من واحد)، والباقي بأسماء الألوان. أونلاين: «أنت» واسمه.
String seatLabel(Session s, int p) {
  if (s is LocalSession) {
    final bots = s.bots;
    if (bots != null && p < bots.length && bots[p]) {
      final k = bots.where((b) => b).length;
      return k == 1 ? 'الكمبيوتر' : 'كمبيوتر ${bots.sublist(0, p + 1).where((b) => b).length}';
    }
    if (bots != null && bots.where((b) => !b).length == 1) return 'أنت';
    return C.playerNames[p % C.playerNames.length];
  }
  return p == s.me ? 'أنت' : s.nameOf(p);
}

/// شكل اللاعب [p] بلعبة [game] (lib/core/skins.dart): أونلاين من الغرفة، وعلى الجهاز
/// شكلي أنا لأول شخص بس (الكمبيوتر والباقين الكلاسيكي)
Emblem emblemOf(Session s, int p, String game) {
  final list = kSkins[game];
  if (list == null) return Emblem.none;
  var i = 0;
  if (s is OnlineSession) {
    i = s.room.skinOf(p, game);
  } else if (s is LocalSession) {
    final bots = s.bots;
    final first = bots == null ? 0 : bots.indexOf(false);
    if (p == first) i = Profile.I.skinFor(game);
  }
  return list[validSkin(game, i)].emblem;
}

/// المسافة اللي يحتاجها لسان الخروج من الحافة اليسرى (الألعاب تخلي هالمسافة فاضية)
const kHudInset = 36.0;

/// غلاف كل لعبة: خلفية + زر إيقاف + زر رجوع الجهاز يفتح الإيقاف.
class GameScaffold extends StatefulWidget {
  const GameScaffold({super.key, required this.child, required this.onPause, this.room, this.showPause = true, this.splitScreen = false});
  final Widget child;

  /// الخروج من اللعبة (بعد الضغط المطوّل على لسان الخروج)
  final VoidCallback onPause;

  /// لسان الخروج يبين؟
  final bool showPause;

  /// (قديم، ما يأثر: اللسان دائماً بنص الحافة)
  final bool splitScreen;

  /// أونلاين: زر التفاعلات السريعة، وتظهر تفاعلات الباقين فوق اللعبة
  final RoomConn? room;

  @override
  State<GameScaffold> createState() => _GameScaffoldState();
}

class _GameScaffoldState extends State<GameScaffold> {
  final _tab = GlobalKey<_ExitTabState>();

  @override
  Widget build(BuildContext context) {
    final room = widget.room;
    return PopScope(
      canPop: false,
      // زر الرجوع بالتلفون ما يطلّع مباشرة (حتى ما يطلع بالغلط بنص اللعب): يذكّره بالضغط المطوّل
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _tab.currentState?.hint();
      },
      child: Scaffold(
        backgroundColor: C.bg,
        body: Stack(
          children: [
            Positioned.fill(child: widget.child),
            if (room != null) Positioned.fill(child: IgnorePointer(child: ReactLayer(room: room))),
            // لسان الخروج بنص الحافة اليسرى، نفس المكان بكل لعبة، ولاصق بالحافة حتى ما يغطي اللعب
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              child: Align(
                alignment: Alignment.centerLeft,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (widget.showPause) ExitTab(key: _tab, onExit: widget.onPause),
                    if (room != null) ...[
                      const SizedBox(height: 12),
                      Padding(padding: const EdgeInsets.only(left: 4), child: ReactButton(room: room)),
                    ],
                  ],
                ),
              ),
            ),
            // عدّاد الأداء: بس بنسخة المطوّر (ما يطلع للاعبين)
            if (kDebugMode)
              Positioned(
                left: 8,
                bottom: 6,
                child: IgnorePointer(
                  child: ValueListenableBuilder<String>(
                    valueListenable: perfText,
                    builder: (_, t, __) => Text(t, textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 10, color: Color(0x99FFFFFF))),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// لسان الخروج: لاصق بحافة الشاشة. ضغطة مستمرة ثانية (حلقة تمتلي) = خروج من اللعبة.
/// ضغطة قصيرة تطلع تلميح «اضغط مطوّلًا للخروج». بدون نافذة إيقاف.
class ExitTab extends StatefulWidget {
  const ExitTab({super.key, required this.onExit});
  final VoidCallback onExit;

  /// وقت الضغط اللازم للخروج
  static const hold = Duration(milliseconds: 900);

  /// عرض اللسان (الألعاب تخلي هالمسافة من الحافة اليسرى)
  static const width = 30.0;

  @override
  State<ExitTab> createState() => _ExitTabState();
}

class _ExitTabState extends State<ExitTab> with TickerProviderStateMixin {
  late final AnimationController _fill = AnimationController(vsync: this, duration: ExitTab.hold)
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed) {
        Fx.mid();
        widget.onExit();
      }
    });
  late final AnimationController _tip = AnimationController(vsync: this, duration: const Duration(milliseconds: 2200));

  /// تلميح «اضغط مطوّلًا للخروج» (ضغطة قصيرة أو زر الرجوع بالتلفون)
  void hint() {
    _tip.forward(from: 0);
  }

  @override
  void dispose() {
    _fill.dispose();
    _tip.dispose();
    super.dispose();
  }

  void _down() {
    Fx.tap();
    _fill.forward(from: 0);
  }

  void _up() {
    if (_fill.isCompleted) return;
    if (_fill.value < 0.35) hint();
    _fill.reverse();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => _down(),
          onTapUp: (_) => _up(),
          onTapCancel: _up,
          child: AnimatedBuilder(
            animation: _fill,
            builder: (context, _) => CustomPaint(
              size: const Size(ExitTab.width + 14, 74),
              painter: _ExitTabPainter(_fill.value),
            ),
          ),
        ),
        // التلميح يطلع جنبه ويختفي
        Positioned(
          left: ExitTab.width + 18,
          top: 20,
          child: AnimatedBuilder(
            animation: _tip,
            builder: (context, child) {
              final v = _tip.value;
              final o = _tip.isAnimating ? (v < 0.1 ? v / 0.1 : (v > 0.85 ? (1 - v) / 0.15 : 1.0)) : 0.0;
              return Opacity(opacity: o.clamp(0.0, 1.0), child: child);
            },
            child: IgnorePointer(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(color: L.ink, borderRadius: BorderRadius.circular(14)),
                child: Text('اضغط مطوّلًا للخروج', softWrap: false, style: body(13.5, weight: FontWeight.w800, color: Colors.white)),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ExitTabPainter extends CustomPainter {
  _ExitTabPainter(this.t);
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    // لسان أبيض نصه لاصق بالحافة (مدوّر من اليمين بس)
    final w = ExitTab.width, h = 64.0;
    final top = (size.height - h) / 2;
    final r = RRect.fromRectAndCorners(Rect.fromLTWH(-1, top, w + 1, h), topRight: const Radius.circular(18), bottomRight: const Radius.circular(18));
    canvas.drawRRect(r.shift(const Offset(0, 3)), Paint()..color = alpha(const Color(0xFF1E325A), 0.3));
    canvas.drawRRect(r, Paint()..color = Colors.white);
    // الحلقة تمتلي أثناء الضغط
    final c = Offset(w / 2, top + h / 2);
    if (t > 0) {
      canvas.drawCircle(c, 12, Paint()..color = alpha(const Color(0xFFF2545B), 0.15));
      canvas.drawArc(Rect.fromCircle(center: c, radius: 12), -math.pi / 2, 2 * math.pi * t, false,
          Paint()
            ..color = const Color(0xFFF2545B)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3.4
            ..strokeCap = StrokeCap.round);
    }
    // علامة الخروج: سهم لليسار (برا اللعبة)
    final p = Paint()
      ..color = t > 0 ? const Color(0xFFF2545B) : L.ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawLine(c + const Offset(5, 0), c + const Offset(-5, 0), p);
    canvas.drawPath(
        Path()
          ..moveTo(c.dx - 1, c.dy - 4.5)
          ..lineTo(c.dx - 5.5, c.dy)
          ..lineTo(c.dx - 1, c.dy + 4.5),
        p);
  }

  @override
  bool shouldRepaint(_ExitTabPainter old) => old.t != t;
}



/// عد تنازلي 3-2-1-يلا. dual = نسخة مقلوبة للاعب المقابل.
class Countdown extends StatefulWidget {
  const Countdown({super.key, required this.onDone, this.dual = false, this.paused = false});
  final VoidCallback onDone;
  final bool dual;

  /// يوقف العد ويا الإيقاف المؤقت للعبة.
  final bool paused;

  @override
  State<Countdown> createState() => _CountdownState();
}

class _CountdownState extends State<Countdown> with SingleTickerProviderStateMixin {
  late final AnimationController _c;
  int _lastStep = -1;
  static const _labels = ['3', '2', '1', 'انطلق!'];

  @override
  void initState() {
    super.initState();
    _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2600))
      ..addListener(_onTick)
      ..addStatusListener((s) {
        if (s == AnimationStatus.completed) widget.onDone();
      })
      ..forward();
    if (widget.paused) _c.stop();
  }

  @override
  void didUpdateWidget(covariant Countdown old) {
    super.didUpdateWidget(old);
    if (widget.paused != old.paused) {
      if (widget.paused) {
        _c.stop();
      } else if (!_c.isCompleted) {
        _c.forward();
      }
    }
  }

  void _onTick() {
    final step = (_c.value * 4).floor().clamp(0, 3);
    if (step != _lastStep) {
      _lastStep = step;
      if (step == 3) {
        Fx.mid();
      } else {
        Fx.tap();
      }
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final t = _c.value * 4;
          final i = t.floor().clamp(0, 3);
          final f = (t - i).clamp(0.0, 1.0);
          final scale = 0.4 + 0.8 * Curves.easeOutBack.transform(math.min(1.0, f * 2.2));
          final op = i == 3 ? (1 - f).clamp(0.0, 1.0) : (f < 0.8 ? 1.0 : (1 - (f - 0.8) / 0.2));
          final color = i == 3 ? C.go : Colors.white;
          final one = Opacity(
            opacity: op.clamp(0.0, 1.0),
            child: Transform.scale(
              scale: scale,
              child: Text(
                _labels[i],
                style: display(i == 3 ? 92.0 : 120.0, color: color, shadows: [
                  // حافة غامقة حتى يبين حتى على الخلفيات الفاتحة
                  Shadow(color: alpha(const Color(0xFF0B1230), 0.55), blurRadius: 3, offset: const Offset(0, 4)),
                  Shadow(color: alpha(color, 0.6), blurRadius: 30),
                ]),
              ),
            ),
          );
          if (!widget.dual) return Center(child: one);
          return Column(
            children: [
              Expanded(child: Center(child: RotatedBox(quarterTurns: 2, child: one))),
              Expanded(child: Center(child: one)),
            ],
          );
        },
      ),
    );
  }
}

/// شاشة النتيجة
class ResultOverlay extends StatelessWidget {
  const ResultOverlay({
    super.key,
    required this.winner,
    required this.scores,
    required this.onAgain,
    this.dual = false,
    this.subtitle,
    this.seats,
    this.menuLabel,
    this.onMenu,
    this.againLabel,
    this.footer,
    this.names,
    this.session,
    this.title,
    this.titleColor,
  });

  /// عنوان خاص بدل «فاز فلان!» (الألعاب التعاونية: «وصلتم إلى الكنز!»)
  final String? title;
  final Color? titleColor;

  /// جلسة اللعبة: لزر "شارك النتيجة" (اسم اللعبة، الصور الرمزية، الإحصائية، البطولة)
  final Session? session;

  /// غرفة عامة (لعب ويا الغرباء)؟
  RoomConn? get _publicRoom {
    final s = session;
    return s is OnlineSession && s.room.isPublic ? s.room : null;
  }

  ShareCardData _shareData() {
    final s = session;
    if (s is OnlineSession) {
      final t = s.room.tour;
      if (t != null && t.done) return tourCard(s.room, t);
    }
    return resultCard(session: s, winner: winner, scores: scores, names: names, colorOf: (i) => C.players[_seat(i)]);
  }

  /// نص زر الإعادة (بالبطولة: "اللعبة التالية")
  final String? againLabel;

  /// شي إضافي تحت النتيجة (ترتيب البطولة مثلاً)
  final Widget? footer;

  /// أسماء اللاعبين (أونلاين). إذا null نستخدم أسماء الألوان.
  final List<String>? names;

  /// الزر الثاني (افتراضياً يرجع للقائمة). أونلاين: يرجع للغرفة.
  final String? menuLabel;
  final VoidCallback? onMenu;

  /// رقم لون كل لاعب (إذا اللعبة تستخدم ألوان غير الترتيب الافتراضي)
  final List<int>? seats;

  int _seat(int i) => seats == null ? i : seats![i];

  /// -1 = تعادل
  final int winner;
  final List<int> scores;
  final VoidCallback onAgain;
  final bool dual;
  final String? subtitle;

  String get _title => title ?? (winner < 0 ? 'تعادل!' : 'فاز ${names != null && winner < names!.length ? names![winner] : C.playerNames[_seat(winner)]}!');
  Color get _color => titleColor ?? (winner < 0 ? L.ink : C.players[_seat(winner)]);

  Widget _banner({bool card = true}) {
    final col = winner < 0 && !card ? Colors.white : _color;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (winner >= 0)
          SizedBox(
            width: 70,
            height: 54,
            child: CustomPaint(painter: CrownPainter(_color)),
          ),
        Text(
          _title,
          textAlign: TextAlign.center,
          style: display(46, color: col, shadows: [
            Shadow(color: alpha(darken(col, 0.4), 0.35), offset: const Offset(0, 3)),
          ]),
        ),
        if (subtitle != null)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(subtitle!, textAlign: TextAlign.center, style: body(16, weight: FontWeight.w800, color: card ? L.muted : Colors.white70)),
          ),
      ],
    );
  }

  Widget _scores() {
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 10,
      runSpacing: 10,
      children: [
        for (var i = 0; i < scores.length; i++)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: i == winner ? alpha(C.players[_seat(i)], 0.16) : L.sky,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: i == winner ? C.players[_seat(i)] : L.sky2, width: 2),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(color: C.players[_seat(i)], shape: BoxShape.circle),
                ),
                const SizedBox(width: 8),
                Text('${scores[i]}', style: display(24, color: L.ink)),
              ],
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final panel = Container(
      padding: const EdgeInsets.fromLTRB(22, 18, 22, 16),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(30), boxShadow: [BoxShadow(color: alpha(Colors.black, 0.3), blurRadius: 30, offset: const Offset(0, 10))]),
      child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _banner(),
        const SizedBox(height: 16),
        _scores(),
        // العملات اللي ربحها هسه (متجر الأشكال)
        const CoinsEarned(),
        if (footer != null) ...[
          const SizedBox(height: 14),
          footer!,
        ],
        const SizedBox(height: 22),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // الغرف العامة: الزر يتحدث وياه (الخصم وافق؟ طلع؟)
            if (_publicRoom != null)
              ListenableBuilder(
                listenable: _publicRoom!,
                builder: (context, _) => ChunkyButton(
                  label: againLabelOf(session!) ?? 'مرة أخرى',
                  icon: Icons.replay_rounded,
                  onTap: onAgain,
                  color: winner >= 0 ? _color : const Color(0xFF2E9BF0),
                ),
              )
            else
              ChunkyButton(label: againLabel ?? 'العب مرة أخرى', icon: Icons.replay_rounded, onTap: onAgain, color: winner >= 0 ? _color : const Color(0xFF2E9BF0)),
            const SizedBox(width: 10),
            ChunkyButton(
              // الغرف العامة: الخروج يرجّع للرئيسية (مو للغرفة)
              label: _publicRoom != null ? 'الرئيسية' : (menuLabel ?? 'الرئيسية'),
              filled: false,
              onTap: onMenu ?? () => Navigator.of(context).pop(),
            ),
          ],
        ),
        if (session != null) ...[
          const SizedBox(height: 6),
          ShareResultButton(data: _shareData),
        ],
      ],
    ),
    );

    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutCubic,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.scale(scale: 0.92 + 0.08 * t, child: child),
      ),
      child: Stack(
        children: [
          // تعتيم بدون تمويه (التمويه فوق لعبة شغالة غالي بالمتصفح)
          Positioned.fill(child: Container(color: alpha(const Color(0xFF14203A), 0.55))),
          // FittedBox: بالشاشات الصغيرة (أو نص الشاشة للاعبين) النتيجة تصغر بدل ما تطلع برا
          if (dual)
            Column(
              children: [
                Expanded(child: Center(child: FittedBox(fit: BoxFit.scaleDown, child: RotatedBox(quarterTurns: 2, child: _banner(card: false))))),
                Expanded(child: Center(child: Padding(padding: const EdgeInsets.all(8), child: FittedBox(fit: BoxFit.scaleDown, child: panel)))),
              ],
            )
          else
            Center(child: Padding(padding: const EdgeInsets.all(12), child: FittedBox(fit: BoxFit.scaleDown, child: panel))),
        ],
      ),
    );
  }
}

/// شريط الدور للعبة بالأدوار (يظهر تحت للاعب الأول وفوق مقلوب للثاني)
class TurnBadge extends StatelessWidget {
  const TurnBadge({super.key, required this.player, required this.active, required this.score, this.label});
  final int player;
  final bool active;
  final int score;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final c = C.players[player];
    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
      decoration: BoxDecoration(
        color: active ? Colors.white : alpha(Colors.white, 0.75),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: active ? c : Colors.transparent, width: 3),
        boxShadow: [BoxShadow(color: active ? darken(c, 0.2) : alpha(const Color(0xFF1E325A), 0.25), offset: const Offset(0, 4))],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 14,
            height: 14,
            decoration: BoxDecoration(color: c, shape: BoxShape.circle),
          ),
          const SizedBox(width: 10),
          Text(
            label ?? (active ? 'دورك' : C.playerNames[player]),
            style: body(18, weight: FontWeight.w800, color: active ? L.ink : L.muted),
          ),
          const SizedBox(width: 14),
          Text('$score', style: display(26, color: darken(c, 0.08))),
        ],
      ),
    );
  }
}
