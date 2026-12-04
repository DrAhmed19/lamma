import 'package:flutter/material.dart';

import '../games/registry.dart';
import '../core/profile.dart';
import 'art.dart';
import 'kit.dart';
import 'theme.dart';

/// أسماء المستويات (نفسها لكل الألعاب)
const kLevelNames = ['سهل', 'متوسط', 'صعب'];
const kLevelColors = [Color(0xFF2BD47A), Color(0xFFFFC53D), Color(0xFFFF4D5E)];

/// خيار جاهز بـ«شلون تلعبون؟»: عنوان، سطر توضيح، والمقاعد (true = كمبيوتر)
class _Opt {
  const _Opt(this.title, this.sub, this.bots);
  final String title, sub;
  final List<bool> bots;
}

/// شاشة البداية «على هذا الجهاز» للألعاب اللي بيها مستويات وكمبيوتر: شاشة وحدة بس
/// (قرار صاحب المشروع: الصفحات الكثيرة تدوّخ). كم شخص ← الطريقة (تبين بس إذا أكثر من وحدة)
/// ← الصعوبة ← «العب». آخر اختيار ينحفظ (`Profile.setupMem`).
class SetupScreen extends StatefulWidget {
  const SetupScreen({super.key, required this.game});
  final GameInfo game;

  @override
  State<SetupScreen> createState() => _SetupState();
}

class _SetupState extends State<SetupScreen> {
  int humans = 1;
  int optIdx = 0;
  int level = 1;

  GameInfo get g => widget.game;

  @override
  void initState() {
    super.initState();
    // آخر اختيار ينحفظ، فالمرة الجاية «العب» مباشرة
    final mem = Profile.I.setupMem[g.id];
    if (mem != null && mem.length == 3) {
      if (mem[0] >= 1 && mem[0] <= maxHumans && _options(mem[0]).isNotEmpty) humans = mem[0];
      optIdx = mem[1];
      level = mem[2].clamp(0, 2);
    }
    if (_options(humans).isEmpty) humans = [for (var h = 1; h <= maxHumans; h++) if (_options(h).isNotEmpty) h].first;
    optIdx = optIdx.clamp(0, _options(humans).length - 1);
  }

  int get maxHumans => g.maxPlayers < 4 ? g.maxPlayers : 4;
  bool get fourTeams => g.teamsAt.contains(4) && g.fits(4);

  List<_Opt> get opts => _options(humans);
  List<bool> get bots => opts[optIdx.clamp(0, opts.length - 1)].bots;
  bool get hasBots => bots.contains(true);

  /// الطرق الجاهزة حسب عدد الأشخاص
  List<_Opt> _options(int h) {
    final o = <_Opt>[];
    if (h == 1) {
      if (g.fits(2)) o.add(const _Opt('ضد الكمبيوتر', 'وجهًا لوجه', [false, true]));
      if (fourTeams) {
        o.add(const _Opt('أنا وكمبيوتر ضد كمبيوترين', 'فريقان', [false, true, true, true]));
      } else if (g.maxPlayers > 2 && g.fits(g.maxPlayers)) {
        o.add(_Opt('ضد ${g.maxPlayers - 1} كمبيوتر', '${g.maxPlayers} لاعبين', [false, for (var i = 1; i < g.maxPlayers; i++) true]));
      }
    } else {
      if (g.fits(h)) o.add(_Opt('بينكم فقط', h == 2 ? 'واحد ضد واحد' : '$h لاعبين', List.filled(h, false)));
      if (h == 2 && fourTeams) {
        // الفرق بالمقاعد: 0 و2 فريق، 1 و3 فريق
        o.add(const _Opt('أنتما فريق', 'ضد كمبيوترين', [false, true, false, true]));
        o.add(const _Opt('كل واحد معه كمبيوتر', 'اثنان ضد اثنين', [false, false, true, true]));
      } else if (h == 3 && fourTeams) {
        o.add(const _Opt('مع كمبيوتر', 'فريقان', [false, false, false, true]));
      } else if (h < g.maxPlayers && g.fits(h + 1)) {
        o.add(_Opt('مع كمبيوتر', '${h + 1} لاعبين', [...List.filled(h, false), true]));
      } else if (h < g.maxPlayers && g.fits(g.maxPlayers)) {
        // مثل الدومينو (2 أو 4 بس): نكمّل بكمبيوترات لحد الأكثر
        final k = g.maxPlayers - h;
        o.add(_Opt(k == 1 ? 'مع كمبيوتر' : 'مع $k كمبيوتر', '${g.maxPlayers} لاعبين', [...List.filled(h, false), ...List.filled(k, true)]));
      }
    }
    return o;
  }

  void _pickHumans(int h) {
    if (_options(h).isEmpty) return;
    setState(() {
      humans = h;
      optIdx = 0;
    });
  }

  void _play() {
    Profile.I.rememberSetup(g.id, [humans, optIdx, level]);
    final b = List.of(bots);
    Navigator.of(context).pushReplacement(PageRouteBuilder(
      transitionDuration: const Duration(milliseconds: 380),
      reverseTransitionDuration: const Duration(milliseconds: 260),
      pageBuilder: (_, __, ___) => g.play!(level, b),
      transitionsBuilder: (_, anim, __, child) {
        final t = Curves.easeOutCubic.transform(anim.value);
        return Opacity(opacity: t, child: Transform.scale(scale: 1.06 - 0.06 * t, child: child));
      },
    ));
  }

  void _help() {
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460, maxHeight: 560),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('كيف تلعب؟', textAlign: TextAlign.center, style: display(30, color: L.ink)),
                const SizedBox(height: 10),
                Text(g.howTo, style: body(15, weight: FontWeight.w700, color: L.ink)),
                const SizedBox(height: 12),
                for (var i = 0; i < 3; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text.rich(
                      TextSpan(children: [
                        TextSpan(text: '${kLevelNames[i]}: ', style: body(15, weight: FontWeight.w900, color: kLevelColors[i])),
                        TextSpan(text: g.levels![i], style: body(14.5, weight: FontWeight.w700, color: L.ink)),
                      ]),
                    ),
                  ),
                const SizedBox(height: 10),
                ChunkyButton(label: 'فهمت', onTap: () => Navigator.pop(ctx)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// شاشة وحدة: كم شخص (أزرار كبيرة) ← الطريقة إذا أكثر من وحدة ← الصعوبة إذا بيها كمبيوتر ← «العب»
  @override
  Widget build(BuildContext context) {
    final col = kLevelColors[level];
    return Scaffold(
      backgroundColor: L.sky,
      body: Stack(children: [
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: 230,
          child: ClipRRect(
            borderRadius: BorderRadius.vertical(bottom: Radius.elliptical(MediaQuery.sizeOf(context).width, 60)),
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [lighten(g.colors[0], 0.15), g.colors[0]]),
              ),
              child: RepaintBoundary(child: GamePattern(id: g.id, fallback: g.icon)),
            ),
          ),
        ),
        SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Column(children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 6, 10, 0),
                  child: Row(children: [
                    _round(Icons.arrow_forward_rounded, () => Navigator.pop(context)),
                    const Spacer(),
                    _round(Icons.question_mark_rounded, _help),
                  ]),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
                    child: Column(children: [
                      // الرأس صغير شوية حتى كل الاختيارات ووصف المستوى تبين بتلفون عادي بدون تمرير
                      _Pop(child: GameArt(g.id, fallback: g.icon, size: 80, radius: 24)),
                      const SizedBox(height: 4),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(g.title, style: display(30, shadows: const [Shadow(color: Color(0x33000000), offset: Offset(0, 3))])),
                      ),
                      const SizedBox(height: 12),
                      _card(
                        'كم شخص يلعب؟',
                        Row(children: [
                          for (var h = 1; h <= maxHumans; h++)
                            if (_options(h).isNotEmpty)
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 4),
                                  child: _humanBtn(h),
                                ),
                              ),
                        ]),
                      ),
                      AnimatedSize(
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOutCubic,
                        child: opts.length > 1
                            ? _card(
                                humans == 1 ? 'ضد من؟' : 'كيف تلعبون؟',
                                Column(children: [
                                  for (var i = 0; i < opts.length; i++)
                                    Padding(padding: EdgeInsets.only(top: i == 0 ? 0 : 8), child: _optBtn(i)),
                                ]),
                              )
                            : const SizedBox(width: double.infinity),
                      ),
                      _card(
                        'الصعوبة',
                        Column(children: [
                          Row(children: [
                            for (var i = 0; i < 3; i++)
                              Expanded(
                                child: Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: _levelBtn(i)),
                              ),
                          ]),
                          const SizedBox(height: 8),
                          AnimatedSwitcher(
                            duration: const Duration(milliseconds: 200),
                            child: Text(g.levels![level], key: ValueKey(level), textAlign: TextAlign.center, style: body(13.5, weight: FontWeight.w700, color: L.muted)),
                          ),
                        ]),
                      ),
                    ]),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 4, 18, 14),
                  child: SizedBox(
                    width: double.infinity,
                    child: Chunky(
                      color: hasBots ? col : const Color(0xFF2BD47A),
                      onTap: _play,
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                        const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 34),
                        const SizedBox(width: 6),
                        Text('العب', style: display(32, shadows: const [Shadow(color: Color(0x40000000), offset: Offset(0, 2))])),
                      ]),
                    ),
                  ),
                ),
              ]),
            ),
          ),
        ),
      ]),
    );
  }

  Widget _card(String title, Widget child) => Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(24),
          boxShadow: const [BoxShadow(color: L.sky2, offset: Offset(0, 5)), BoxShadow(color: Color(0x141E325A), blurRadius: 18, offset: Offset(0, 10))],
        ),
        child: Column(children: [
          Text(title, style: display(20, color: L.ink)),
          const SizedBox(height: 10),
          child,
        ]),
      );

  /// زر عدد الأشخاص: رقم كبير وأشخاص صغار بألوان المقاعد
  Widget _humanBtn(int h) {
    final sel = h == humans;
    final c = C.players[h - 1];
    return Pressable(
      onTap: () => _pickHumans(h),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        height: 84,
        margin: EdgeInsets.only(top: sel ? 0 : 4, bottom: sel ? 4 : 0),
        decoration: BoxDecoration(
          color: sel ? c : const Color(0xFFF1F5FA),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: sel ? darken(c, 0.2) : const Color(0xFFDCE4EE), width: 2),
          boxShadow: [BoxShadow(color: sel ? darken(c, 0.3) : const Color(0xFFDCE4EE), offset: Offset(0, sel ? 4 : 2))],
        ),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Text('$h', style: display(34, color: sel ? Colors.white : L.ink)),
          FittedBox(
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              for (var k = 0; k < h; k++) Icon(Icons.person_rounded, size: 18, color: sel ? Colors.white : C.players[k]),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _optBtn(int i) {
    final sel = i == optIdx.clamp(0, opts.length - 1);
    final o = opts[i];
    const blue = Color(0xFF2E9BF0);
    return Pressable(
      onTap: () => setState(() => optIdx = i),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: sel ? alpha(blue, 0.12) : const Color(0xFFF6F8FB),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: sel ? blue : const Color(0xFFDCE4EE), width: sel ? 2.5 : 1.5),
        ),
        child: Row(children: [
          Icon(sel ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded, color: sel ? blue : const Color(0xFFB4C0CF)),
          const SizedBox(width: 8),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(o.title, style: body(15.5, weight: FontWeight.w900, color: L.ink)),
              Text(o.sub, style: body(12.5, weight: FontWeight.w700, color: L.muted)),
            ]),
          ),
          _preview(o.bots),
        ]),
      ),
    );
  }

  /// زر الصعوبة: وجه الكمبيوتر صغير يتغير (مبتسم ← جدّي ← معصّب)
  Widget _levelBtn(int i) {
    final sel = i == level;
    final c = kLevelColors[i];
    return Pressable(
      onTap: () => setState(() => level = i),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        height: 92,
        margin: EdgeInsets.only(top: sel ? 0 : 4, bottom: sel ? 4 : 0),
        decoration: BoxDecoration(
          color: sel ? c : const Color(0xFFF1F5FA),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: sel ? darken(c, 0.2) : const Color(0xFFDCE4EE), width: 2),
          boxShadow: [BoxShadow(color: sel ? darken(c, 0.3) : const Color(0xFFDCE4EE), offset: Offset(0, sel ? 4 : 2))],
        ),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(color: Colors.white, shape: BoxShape.circle),
            child: Padding(padding: const EdgeInsets.all(4), child: CustomPaint(painter: BotFace(i.toDouble()))),
          ),
          const SizedBox(height: 4),
          Text(kLevelNames[i], style: body(15, weight: FontWeight.w900, color: sel ? Colors.white : L.ink)),
        ]),
      ),
    );
  }

  /// صور مصغّرة: الأشخاص بألوان مقاعدهم، و«+» والكمبيوترات
  Widget _preview(List<bool> b) {
    Widget dot(Color c, IconData i) => Container(
          width: 26,
          height: 26,
          margin: const EdgeInsets.symmetric(horizontal: 1),
          decoration: BoxDecoration(color: c, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2)),
          child: Icon(i, size: 15, color: Colors.white),
        );
    var hs = [for (var i = 0; i < b.length; i++) if (!b[i]) dot(C.players[i], Icons.person_rounded)];
    var bs = [for (var i = 0; i < b.length; i++) if (b[i]) dot(const Color(0xFF8FA0BD), Icons.smart_toy_rounded)];
    // كمبيوترات كثيرة (ألعاب الثمانية): وحدة و«×7» حتى ما تطلع برا بالتلفون الصغير
    if (hs.length > 4) hs = [...hs.take(3), Text('+${hs.length - 3}', style: display(15, color: L.muted))];
    if (bs.length > 3) bs = [bs.first, Text('×${bs.length}', style: display(15, color: L.muted))];
    return Row(mainAxisSize: MainAxisSize.min, children: [
      ...hs,
      if (bs.isNotEmpty) Padding(padding: const EdgeInsets.symmetric(horizontal: 2), child: Text('+', style: display(16, color: L.muted))),
      ...bs,
    ]);
  }

  Widget _round(IconData icon, VoidCallback onTap) => Pressable(
        onTap: onTap,
        child: Container(
          width: 46,
          height: 46,
          decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle, boxShadow: [BoxShadow(color: L.sky2, offset: Offset(0, 4))]),
          child: Icon(icon, color: L.ink, size: 24),
        ),
      );
}

/// دخول بنطّة صغيرة (مرة وحدة)
class _Pop extends StatelessWidget {
  const _Pop({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0.6, end: 1),
        duration: const Duration(milliseconds: 520),
        curve: Curves.elasticOut,
        builder: (_, v, c) => Transform.scale(scale: v, child: c),
        child: child,
      );
}

/// وجه الكمبيوتر: [v] من 0 (سهل: مبتسم أخضر) لـ 2 (صعب: معصّب أحمر بقرون)
class BotFace extends CustomPainter {
  BotFace(this.v);
  final double v;

  Color _col() {
    final x = v.clamp(0.0, 2.0);
    return x <= 1 ? Color.lerp(kLevelColors[0], kLevelColors[1], x)! : Color.lerp(kLevelColors[1], kLevelColors[2], x - 1)!;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final c = size.center(Offset.zero);
    final col = _col();
    final hard = ((v - 1).clamp(0.0, 1.0)).toDouble();
    final easy = ((1 - v).clamp(0.0, 1.0)).toDouble();
    // قرون (الصعب)
    if (hard > 0.05) {
      final horn = Paint()..color = darken(col, 0.25);
      for (final sx in [-1.0, 1.0]) {
        final path = Path()
          ..moveTo(c.dx + sx * s * 0.18, c.dy - s * 0.3)
          ..lineTo(c.dx + sx * s * 0.34, c.dy - s * (0.32 + 0.16 * hard))
          ..lineTo(c.dx + sx * s * 0.3, c.dy - s * 0.18)
          ..close();
        canvas.drawPath(path, horn);
      }
    }
    // هوائي (السهل والمتوسط)
    if (hard < 0.95) {
      final a = Paint()
        ..color = alpha(Colors.white, 1 - hard)
        ..strokeWidth = s * 0.03
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(Offset(c.dx, c.dy - s * 0.32), Offset(c.dx, c.dy - s * 0.44), a);
      canvas.drawCircle(Offset(c.dx, c.dy - s * 0.46), s * 0.04, Paint()..color = alpha(col, 1 - hard));
    }
    // الراس
    final head = RRect.fromRectAndRadius(Rect.fromCenter(center: c, width: s * 0.74, height: s * 0.64), Radius.circular(s * 0.2));
    canvas.drawRRect(head.shift(Offset(0, s * 0.03)), Paint()..color = alpha(Colors.black, 0.3));
    canvas.drawRRect(head, Paint()..color = col);
    final screen = RRect.fromRectAndRadius(Rect.fromCenter(center: c, width: s * 0.6, height: s * 0.48), Radius.circular(s * 0.14));
    canvas.drawRRect(screen, Paint()..color = const Color(0xFF151A2E));
    // العيون
    final eye = Paint()..color = Colors.white;
    for (final sx in [-1.0, 1.0]) {
      final e = Offset(c.dx + sx * s * 0.13, c.dy - s * 0.05);
      canvas.drawCircle(e, s * (0.06 - 0.015 * hard), eye);
      // الحواجب: معصّبة بالصعب
      final brow = Paint()
        ..color = Colors.white
        ..strokeWidth = s * 0.03
        ..strokeCap = StrokeCap.round;
      final tilt = (hard * 0.06 - easy * 0.02) * s;
      canvas.drawLine(Offset(e.dx - s * 0.06, e.dy - s * 0.1 - sx * tilt * -1), Offset(e.dx + s * 0.06, e.dy - s * 0.1 + sx * tilt * -1), brow);
    }
    // الحلگ: ابتسامة ← مستقيم ← ابتسامة شريرة بأسنان
    final mouth = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * 0.035
      ..strokeCap = StrokeCap.round;
    final my = c.dy + s * 0.12;
    final curve = (easy * 0.07 + hard * 0.05) * s;
    final path = Path()
      ..moveTo(c.dx - s * 0.13, my)
      ..quadraticBezierTo(c.dx, my + curve, c.dx + s * 0.13, my);
    canvas.drawPath(path, mouth);
    if (hard > 0.4) {
      final tooth = Paint()..color = Colors.white;
      for (final sx in [-0.06, 0.06]) {
        canvas.drawPath(
          Path()
            ..moveTo(c.dx + sx * s - s * 0.02, my + curve * 0.4)
            ..lineTo(c.dx + sx * s + s * 0.02, my + curve * 0.4)
            ..lineTo(c.dx + sx * s, my + curve * 0.4 + s * 0.045 * hard)
            ..close(),
          tooth,
        );
      }
    }
    // خدود (السهل)
    if (easy > 0.05) {
      for (final sx in [-1.0, 1.0]) {
        canvas.drawCircle(Offset(c.dx + sx * s * 0.22, c.dy + s * 0.08), s * 0.04, Paint()..color = alpha(const Color(0xFFFF8FA3), 0.6 * easy));
      }
    }
  }

  @override
  bool shouldRepaint(BotFace old) => old.v != v;
}
