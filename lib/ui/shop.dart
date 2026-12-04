import 'package:flutter/material.dart';

import '../core/fx.dart';
import '../core/profile.dart';
import '../core/sfx.dart';
import '../core/skins.dart';
import '../games/registry.dart';
import 'background.dart';
import 'kit.dart';
import 'online.dart' show sidePad;
import 'theme.dart';

const _gold = Color(0xFFFFC83D);

/// قطعة نقدية مرسومة (بدون إيموجي حتى تطلع نفسها بكل جهاز)
class CoinIcon extends StatelessWidget {
  const CoinIcon({super.key, this.size = 20});
  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: _CoinPainter());
}

class _CoinPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final r = size.shortestSide / 2;
    final c = size.center(Offset.zero);
    canvas.drawCircle(c.translate(0, r * 0.12), r, Paint()..color = const Color(0xFFC98A00));
    canvas.drawCircle(c, r, Paint()..color = _gold);
    canvas.drawCircle(c, r * 0.68, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = r * 0.16
      ..color = const Color(0xFFFFE08A));
    paintEmblem(canvas, c, r * 0.42, Emblem.star, const Color(0xFFC98A00));
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}

/// عدد العملات بالرئيسية (يفتح المتجر)
class CoinsChip extends StatelessWidget {
  const CoinsChip({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Profile.I,
      builder: (context, _) => Pressable(
        onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ShopScreen())),
        child: Container(
          padding: const EdgeInsets.fromLTRB(10, 6, 8, 6),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            boxShadow: const [BoxShadow(color: Color(0x22000000), offset: Offset(0, 3))],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('${Profile.I.coins}', style: display(18, color: L.ink)),
              const SizedBox(width: 5),
              const CoinIcon(size: 20),
            ],
          ),
        ),
      ),
    );
  }
}

/// «+14» بشاشة النتيجة لمّن اللاعب ربح عملات هسه (ويا مكافأة اليوم إذا أول لعبة)
class CoinsEarned extends StatelessWidget {
  const CoinsEarned({super.key});

  @override
  Widget build(BuildContext context) {
    final p = Profile.I;
    if (p.lastEarn <= 0 || DateTime.now().difference(p.lastEarnAt).inSeconds > 8) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(color: const Color(0xFFFFF4D1), borderRadius: BorderRadius.circular(14), border: Border.all(color: _gold, width: 1.5)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CoinIcon(size: 18),
          const SizedBox(width: 6),
          Text('+${p.lastEarn}', style: display(17, color: const Color(0xFF8A5A00))),
          if (p.lastBonus > 0) ...[
            const SizedBox(width: 6),
            Text('(منها ${p.lastBonus} مكافأة اليوم)', style: body(12, weight: FontWeight.w800, color: const Color(0xFF8A5A00))),
          ],
        ],
      ),
    );
  }
}

/// المتجر: أشكال كل لعبة (واحد مجاني و3 بالعملات)
class ShopScreen extends StatelessWidget {
  const ShopScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          const Positioned.fill(child: LightBackground()),
          SafeArea(
            child: ListenableBuilder(
              listenable: Profile.I,
              builder: (context, _) => ListView(
                padding: EdgeInsets.fromLTRB(sidePad(context), 8, sidePad(context), 28),
                children: [
                  Row(
                    children: [
                      IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.arrow_forward_rounded, color: L.ink)),
                      const SizedBox(width: 4),
                      Expanded(child: Text('المتجر', style: display(34, color: L.ink))),
                      const CoinsChip(),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'اربح العملات باللعب: ${Profile.winCoins} للفوز، و${Profile.playCoins} لكل مباراة أونلاين، و${Profile.practiceCoins} على هذا الجهاز، '
                    'و${Profile.dailyBonus} مكافأة أول لعبة كل يوم، و${Profile.tourCoins} للفوز بالبطولة. الشكل يأخذ لونك في الغرفة، ويراه الجميع.',
                    style: body(14, weight: FontWeight.w700, color: L.muted),
                  ),
                  const SizedBox(height: 14),
                  for (final e in kSkins.entries) _GameSkins(game: e.key, skins: e.value),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _GameSkins extends StatelessWidget {
  const _GameSkins({required this.game, required this.skins});
  final String game;
  final List<Skin> skins;

  @override
  Widget build(BuildContext context) {
    final g = gameById(game);
    final col = g?.colors.first ?? L.ink;
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border(bottom: BorderSide(color: alpha(col, 0.5), width: 5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(g?.title ?? game, style: display(22, color: col)),
          const SizedBox(height: 8),
          Row(
            children: [
              for (var i = 0; i < skins.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(child: _SkinCard(game: game, i: i, skin: skins[i])),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _SkinCard extends StatelessWidget {
  const _SkinCard({required this.game, required this.i, required this.skin});
  final String game;
  final int i;
  final Skin skin;

  @override
  Widget build(BuildContext context) {
    final p = Profile.I;
    final owned = p.ownsSkin(game, i);
    final chosen = p.skinFor(game) == i;
    final afford = p.coins >= skin.price;
    final col = C.players[0];
    return Pressable(
      onTap: () {
        if (owned) {
          p.chooseSkin(game, i);
          Fx.tap();
        } else if (afford) {
          _confirm(context);
        } else {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تحتاج ${skin.price - p.coins} عملة أخرى. العب لتربحها!', style: body(14, color: Colors.white))));
        }
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.fromLTRB(4, 8, 4, 6),
        decoration: BoxDecoration(
          color: chosen ? const Color(0xFFEAF6FF) : const Color(0xFFF6F8FB),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: chosen ? const Color(0xFF2E9BF0) : const Color(0xFFDCE4EE), width: chosen ? 2.5 : 1.5),
        ),
        child: Column(
          children: [
            SizedBox(width: 46, height: 46, child: CustomPaint(painter: SkinPreview(game, skin.emblem, col))),
            const SizedBox(height: 4),
            FittedBox(fit: BoxFit.scaleDown, child: Text(skin.name, style: body(12.5, weight: FontWeight.w900, color: L.ink))),
            const SizedBox(height: 2),
            SizedBox(
              height: 20,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: chosen
                    ? Text('مختار', style: body(12, weight: FontWeight.w900, color: const Color(0xFF2E9BF0)))
                    : owned
                        ? Text('اختر', style: body(12, weight: FontWeight.w800, color: L.muted))
                        : Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text('${skin.price}', style: display(15, color: afford ? L.ink : L.muted)),
                              const SizedBox(width: 3),
                              const CoinIcon(size: 14),
                            ],
                          ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirm(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('شراء «${skin.name}»؟', style: display(22, color: L.ink)),
        content: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(width: 56, height: 56, child: CustomPaint(painter: SkinPreview(game, skin.emblem, C.players[0]))),
            const SizedBox(width: 12),
            Flexible(child: Text('السعر ${skin.price} عملة. سيصبح شكلك في ${gameById(game)?.title ?? ''}.', style: body(15, weight: FontWeight.w700, color: L.ink))),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text('لا', style: body(16, weight: FontWeight.w800, color: L.muted))),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text('اشترِ', style: body(16, weight: FontWeight.w900, color: const Color(0xFF2E9BF0)))),
        ],
      ),
    );
    if (ok == true && Profile.I.buySkin(game, i)) {
      Sfx.play('gold');
      Fx.mid();
    }
  }
}

/// معاينة الشكل: قطعة اللعبة (مضرب، قطعة أربعة بالصف، لاعب الكرة) ويا الشارة
class SkinPreview extends CustomPainter {
  SkinPreview(this.game, this.emblem, this.col);
  final String game;
  final Emblem emblem;
  final Color col;

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.shortestSide / 2 * 0.9;
    final c = size.center(Offset.zero);
    if (game == 'xo') {
      // حلقة O مجسمة
      final ring = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = r * 0.36;
      canvas.drawCircle(c.translate(0, r * 0.1), r * 0.78, ring..color = darken(col, 0.3));
      canvas.drawCircle(c, r * 0.78, ring..color = col);
      paintEmblem(canvas, c, r * 0.48, emblem, col);
      return;
    }
    canvas.drawCircle(c.translate(0, r * 0.14), r, Paint()..color = darken(col, 0.35));
    canvas.drawCircle(c, r, Paint()..shader = RadialGradient(center: const Alignment(-0.3, -0.4), colors: [lighten(col, 0.25), col]).createShader(Rect.fromCircle(center: c, radius: r)));
    switch (game) {
      case 'hockey':
        final k = r * 0.46;
        canvas.drawCircle(c.translate(0, k * 0.28), k, Paint()..color = darken(col, 0.3));
        canvas.drawCircle(c, k, Paint()..color = lighten(col, 0.2));
        paintEmblem(canvas, c, k * 0.9, emblem, col);
      case 'connect4':
        canvas.drawCircle(c, r * 0.62, Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = r * 0.1
          ..color = lighten(col, 0.22));
        paintEmblem(canvas, c, r * 0.52, emblem, col);
      default:
        canvas.drawCircle(c, r, Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = r * 0.16
          ..color = Colors.white);
        paintEmblem(canvas, c, r * 0.68, emblem, col);
    }
  }

  @override
  bool shouldRepaint(covariant SkinPreview old) => old.emblem != emblem || old.col != col || old.game != game;
}
