import 'dart:math' as math;

import 'package:flutter/material.dart';

/// الأشكال (Skins): لكل لعبة 4 أشكال، الأول مجاني والباقي بالعملات.
/// الشكل = شارة مرسومة بالكود فوق قطعة اللاعب (المضرب، القطعة، اللاعب)، ولونها لون المقعد الثابت.
/// الشكل المختار ينرسل ويا الدخول للغرفة (`skins`) حتى الباقين يشوفونه.
class Skin {
  const Skin(this.name, this.emblem, this.price);
  final String name;
  final Emblem emblem;
  final int price;
}

enum Emblem { none, star, bolt, crown, heart, flower, diamond, stripes, ten, flame }

const kSkinPrices = [0, 60, 120, 200];

/// الألعاب اللي بيها أشكال (بالترتيب اللي يطلع بالمتجر)
const kSkins = <String, List<Skin>>{
  'xo': [
    Skin('الكلاسيكي', Emblem.none, 0),
    Skin('القلب', Emblem.heart, 60),
    Skin('النجمة', Emblem.star, 120),
    Skin('التاج', Emblem.crown, 200),
  ],
  'hockey': [
    Skin('الكلاسيكي', Emblem.none, 0),
    Skin('النجمة', Emblem.star, 60),
    Skin('البرق', Emblem.bolt, 120),
    Skin('التاج', Emblem.crown, 200),
  ],
  'connect4': [
    Skin('الكلاسيكي', Emblem.none, 0),
    Skin('القلب', Emblem.heart, 60),
    Skin('الزهرة', Emblem.flower, 120),
    Skin('الألماسة', Emblem.diamond, 200),
  ],
  'soccer': [
    Skin('الكلاسيكي', Emblem.none, 0),
    Skin('المخطط', Emblem.stripes, 60),
    Skin('رقم 10', Emblem.ten, 120),
    Skin('الشعلة', Emblem.flame, 200),
  ],
};

/// رقم شكل صالح (0 إذا اللعبة ما بيها أشكال أو الرقم غلط)
int validSkin(String game, int i) => (kSkins[game] != null && i >= 0 && i < kSkins[game]!.length) ? i : 0;

/// يرسم شارة الشكل بالنص [c] بنص قطر [r] (فوق قطعة لونها [col])
void paintEmblem(Canvas canvas, Offset c, double r, Emblem e, Color col) {
  if (e == Emblem.none || r <= 0) return;
  final white = Paint()..color = Colors.white;
  final shade = Paint()..color = Color.lerp(col, Colors.black, 0.35)!;
  Path poly(List<Offset> pts) {
    final p = Path()..moveTo(c.dx + pts.first.dx * r, c.dy + pts.first.dy * r);
    for (final q in pts.skip(1)) {
      p.lineTo(c.dx + q.dx * r, c.dy + q.dy * r);
    }
    return p..close();
  }

  void draw(Path p) {
    canvas.drawPath(p.shift(Offset(0, r * 0.08)), shade);
    canvas.drawPath(p, white);
  }

  switch (e) {
    case Emblem.none:
      return;
    case Emblem.star:
      final p = Path();
      for (var k = 0; k < 10; k++) {
        final a = -math.pi / 2 + k * math.pi / 5;
        final rr = (k.isEven ? 0.8 : 0.36) * r;
        final pt = c + Offset(math.cos(a), math.sin(a)) * rr;
        k == 0 ? p.moveTo(pt.dx, pt.dy) : p.lineTo(pt.dx, pt.dy);
      }
      draw(p..close());
    case Emblem.bolt:
      draw(poly(const [Offset(0.15, -0.85), Offset(-0.45, 0.1), Offset(-0.02, 0.1), Offset(-0.15, 0.85), Offset(0.45, -0.12), Offset(0.02, -0.12)]));
    case Emblem.crown:
      draw(poly(const [
        Offset(-0.7, 0.45),
        Offset(-0.75, -0.4),
        Offset(-0.38, -0.05),
        Offset(0, -0.6),
        Offset(0.38, -0.05),
        Offset(0.75, -0.4),
        Offset(0.7, 0.45),
      ]));
    case Emblem.heart:
      draw(Path()
        ..moveTo(c.dx, c.dy + r * 0.7)
        ..cubicTo(c.dx - r * 1.15, c.dy - r * 0.05, c.dx - r * 0.5, c.dy - r * 0.95, c.dx, c.dy - r * 0.3)
        ..cubicTo(c.dx + r * 0.5, c.dy - r * 0.95, c.dx + r * 1.15, c.dy - r * 0.05, c.dx, c.dy + r * 0.7)
        ..close());
    case Emblem.flower:
      final p = Path();
      for (var k = 0; k < 6; k++) {
        final a = k * math.pi / 3;
        p.addOval(Rect.fromCircle(center: c + Offset(math.cos(a), math.sin(a)) * r * 0.42, radius: r * 0.3));
      }
      draw(p);
      canvas.drawCircle(c, r * 0.24, Paint()..color = const Color(0xFFFFC83D));
    case Emblem.diamond:
      draw(poly(const [Offset(0, -0.8), Offset(0.6, -0.2), Offset(0, 0.8), Offset(-0.6, -0.2)]));
      canvas.drawPath(poly(const [Offset(0, -0.8), Offset(0.6, -0.2), Offset(-0.6, -0.2)]), Paint()..color = const Color(0xFFBFE8FF));
    case Emblem.stripes:
      canvas.save();
      canvas.clipPath(Path()..addOval(Rect.fromCircle(center: c, radius: r)));
      for (var k = -2; k <= 2; k++) {
        canvas.drawRect(Rect.fromCenter(center: c.translate(k * r * 0.5, 0), width: r * 0.22, height: r * 2.2), Paint()..color = Colors.white.withValues(alpha: 0.85));
      }
      canvas.restore();
    case Emblem.ten:
      // «10» مرسوم بخطوط (بدون خط) حتى يطلع نفسه بكل مكان
      final w = r * 0.18;
      final stroke = Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = w
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(c.translate(-r * 0.45, -r * 0.45), c.translate(-r * 0.45, r * 0.5), stroke);
      canvas.drawLine(c.translate(-r * 0.62, -r * 0.3), c.translate(-r * 0.45, -r * 0.45), stroke);
      canvas.drawOval(Rect.fromCenter(center: c.translate(r * 0.25, r * 0.02), width: r * 0.6, height: r * 0.95), stroke);
    case Emblem.flame:
      draw(Path()
        ..moveTo(c.dx, c.dy - r * 0.85)
        ..cubicTo(c.dx + r * 0.25, c.dy - r * 0.35, c.dx + r * 0.75, c.dy - r * 0.15, c.dx + r * 0.5, c.dy + r * 0.45)
        ..cubicTo(c.dx + r * 0.35, c.dy + r * 0.8, c.dx - r * 0.35, c.dy + r * 0.8, c.dx - r * 0.5, c.dy + r * 0.45)
        ..cubicTo(c.dx - r * 0.7, c.dy + r * 0.05, c.dx - r * 0.3, c.dy - r * 0.2, c.dx, c.dy - r * 0.85)
        ..close());
      canvas.drawCircle(c.translate(0, r * 0.3), r * 0.22, Paint()..color = const Color(0xFFFFC83D));
  }
}
