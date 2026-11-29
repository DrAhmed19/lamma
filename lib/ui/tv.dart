import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../games/registry.dart';
import '../net/room.dart';
import 'art.dart';
import 'background.dart';
import 'invite.dart';
import 'kit.dart';
import 'lobby_stage.dart';
import 'theme.dart';

/// وضع التلفزيون: شاشة كبيرة (تلفزيون/حاسبة بمتصفح) تدخل الغرفة بدون مقعد.
/// قبل اللعب تعرض الرمز والـQR واللاعبين، وبعدها اللعبة نفسها كبيرة (كمتفرج، me = -1).
/// التلفونات تبقى لاعبين عاديين وتدخل بالرمز.
class TvScreen extends StatefulWidget {
  const TvScreen({super.key, required this.room});
  final RoomConn room;

  @override
  State<TvScreen> createState() => _TvScreenState();
}

class _TvScreenState extends State<TvScreen> {
  RoomConn get room => widget.room;

  @override
  void initState() {
    super.initState();
    room.addListener(_onRoom);
  }

  void _onRoom() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    room.removeListener(_onRoom);
    room.leave();
    room.dispose();
    super.dispose();
  }

  /// رابط دخول اللاعبين (بالإنترنت رابط الدعوة، وبالشبكة المحلية عنوان التلفون المضيف)
  String get _link =>
      room.isLan ? '${lanOrigin ?? room.server}/?room=${room.code}&lan=1' : roomInviteLink(room.code);

  @override
  Widget build(BuildContext context) {
    final g = gameById(room.game);
    // اللعبة شغالة: نعرضها كبيرة. تتبدل إذا تغيرت اللعبة أو المشاركين (مثل الغرفة)
    if (room.started && g?.online != null && room.status != RoomStatus.closed) {
      return _Zoom(
        child: KeyedSubtree(
          key: ValueKey('${room.game}|${room.seats.join(',')}'),
          child: g!.online!(room),
        ),
      );
    }
    return Scaffold(
      backgroundColor: L.sky,
      body: Stack(children: [
        const Positioned.fill(child: LightBackground()),
        SafeArea(child: _body(g)),
      ]),
    );
  }

  Widget _body(GameInfo? g) {
    if (room.status == RoomStatus.closed && room.error != null) {
      final msg = switch (room.error) {
        'notfound' => 'انتهت هذه الغرفة، أو أن الرمز غير صحيح.',
        'full' => 'وصلت الغرفة إلى أقصى عدد من الشاشات.',
        'tv' => 'لا يمكن عرض غرف اللعب مع لاعبين آخرين على شاشة.',
        _ => 'أُغلقت الغرفة.',
      };
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.tv_off_rounded, size: 64, color: L.muted),
            const SizedBox(height: 12),
            Text(msg, textAlign: TextAlign.center, style: body(20, weight: FontWeight.w800, color: L.ink)),
            const SizedBox(height: 20),
            ChunkyButton(label: 'رجوع', icon: Icons.arrow_back_rounded, onTap: () => Navigator.of(context).pop()),
          ]),
        ),
      );
    }
    if (room.status != RoomStatus.online && room.players.isEmpty) {
      return Center(child: Text('جارٍ الاتصال...', style: body(20, weight: FontWeight.w800, color: L.muted)));
    }
    return LayoutBuilder(builder: (context, c) {
      final wide = c.maxWidth >= c.maxHeight * 1.1 && c.maxWidth >= 640;
      final join = _joinPanel(g, wide ? (c.maxHeight * 0.42).clamp(160.0, 320.0) : 180.0);
      final stage = LobbyStage(room: room, onPlayer: (_) {}, slots: room.cap);
      final top = Row(children: [
        IconButton(
          tooltip: 'خروج',
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Icons.close_rounded, color: L.muted, size: 30),
        ),
        const Spacer(),
        const Icon(Icons.tv_rounded, color: L.muted),
        const SizedBox(width: 6),
        Text('شاشة العرض', style: body(16, weight: FontWeight.w800, color: L.muted)),
        const SizedBox(width: 12),
      ]);
      if (wide) {
        return Column(children: [
          top,
          Expanded(
            child: Row(children: [
              Expanded(flex: 4, child: Center(child: SingleChildScrollView(padding: const EdgeInsets.all(20), child: join))),
              Expanded(flex: 6, child: Padding(padding: const EdgeInsets.fromLTRB(10, 0, 20, 20), child: FittedBox(child: SizedBox(width: 560, child: stage)))),
            ]),
          ),
        ]);
      }
      return Column(children: [
        top,
        Expanded(
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), children: [
            join,
            const SizedBox(height: 12),
            SizedBox(height: 320, child: stage),
          ]),
        ),
      ]);
    });
  }

  Widget _joinPanel(GameInfo? g, double qr) {
    final humans = room.players.where((p) => !p.bot).length;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      if (g != null) ...[
        GameArt(g.id, fallback: g.icon, size: 96, radius: 24),
        const SizedBox(height: 8),
        Text(g.title, textAlign: TextAlign.center, style: display(34, color: L.ink)),
        const SizedBox(height: 10),
      ],
      Text('ادخلوا من هواتفكم', textAlign: TextAlign.center, style: body(18, weight: FontWeight.w800, color: L.muted)),
      const SizedBox(height: 10),
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(24),
          boxShadow: const [BoxShadow(color: Color(0x221E325A), blurRadius: 24, offset: Offset(0, 8))],
        ),
        child: QrImageView(data: _link, size: qr, padding: EdgeInsets.zero),
      ),
      const SizedBox(height: 12),
      Text('أو اكتبوا الرمز في «الانضمام إلى صديق»', textAlign: TextAlign.center, style: body(16, weight: FontWeight.w800, color: L.muted)),
      const SizedBox(height: 6),
      Directionality(
        textDirection: TextDirection.ltr,
        child: Text(room.code, style: display(64, color: L.ink).copyWith(letterSpacing: 10)),
      ),
      const SizedBox(height: 10),
      Text(
        room.started
            ? 'جارٍ تحميل اللعبة...'
            : humans == 0
                ? 'بانتظار اللاعبين...'
                : 'بانتظار مدير الغرفة ليبدأ اللعب',
        textAlign: TextAlign.center,
        style: body(18, weight: FontWeight.w800, color: L.ink),
      ),
    ]);
  }
}

/// الألعاب مصممة للتلفون، فعلى الشاشة الكبيرة تطلع صغيرة. نرسمها كأن الشاشة أصغر
/// (أقصر ضلع ≈ 540) ونكبّرها بنفس النسبة، فكل شي يكبر ويبقى نفس الترتيب.
class _Zoom extends StatelessWidget {
  const _Zoom({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final s = (mq.size.shortestSide / 540).clamp(1.0, 3.0);
    if (s <= 1.01) return child;
    final size = mq.size / s;
    return FittedBox(
      child: SizedBox.fromSize(
        size: size,
        child: MediaQuery(
          data: mq.copyWith(size: size, padding: mq.padding / s, viewPadding: mq.viewPadding / s, devicePixelRatio: mq.devicePixelRatio * s),
          child: child,
        ),
      ),
    );
  }
}
