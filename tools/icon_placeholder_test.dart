// أيقونة مؤقتة مرسومة بالكود لحد ما صاحب المشروع يولّد الصورة بنفس الأسلوب:
// ICON_ID=hazura ICON_OUT=/مسار/x.png flutter test tools/icon_placeholder_test.dart، وبعدين تحويل لـ webp (384×384).
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lamma/core/draw.dart';
import 'package:lamma/games/registry.dart';

void main() {
  test('icon', () async {
    final id = Platform.environment['ICON_ID']!;
    final g = gameById(id)!;
    const s = 384.0;
    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    final r = const Rect.fromLTWH(0, 0, s, s);
    paintWorld(c, r, kWorld[id]!);
    c.save();
    c.translate(s * 0.14, s * 0.14);
    g.icon().paint(c, const Size(s * 0.72, s * 0.72));
    c.restore();
    final img = await rec.endRecording().toImage(s.toInt(), s.toInt());
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    File(Platform.environment['ICON_OUT']!).writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}
