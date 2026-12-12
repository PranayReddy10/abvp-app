import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter/services.dart' show rootBundle;

/// Text in the corner of every photo saved from the app.
const watermarkText = 'www.abvpconnect.org';

/// Saved photos get a small "www.abvpconnect.org" mark with the ABVP emblem in the bottom-right
/// corner, on a soft dark pill so it reads on light and dark photos (the same as the website).
/// Viewing in the app stays clean. If anything goes wrong, the original photo is returned.
Future<Uint8List> watermarkImage(Uint8List bytes, {int maxSide = 2560}) async {
  try {
    final probe = await ui.instantiateImageCodec(bytes);
    final first = (await probe.getNextFrame()).image;
    final scale = math.min(1.0, maxSide / math.max(first.width, first.height));
    final w = (first.width * scale).round(), h = (first.height * scale).round();
    first.dispose();
    final codec = await ui.instantiateImageCodec(
      bytes,
      targetWidth: w,
      targetHeight: h,
    );
    final photo = (await codec.getNextFrame()).image;

    ui.Image? emblem;
    try {
      final data = await rootBundle.load('assets/brand/emblem.png');
      final ec = await ui.instantiateImageCodec(
        data.buffer.asUint8List(),
        targetWidth: 128,
      );
      emblem = (await ec.getNextFrame()).image;
    } catch (_) {
      /* text only */
    }

    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    c.drawImage(photo, Offset.zero, Paint());

    final fs = math.max(
      10.0,
      (math.min(w, h) * 0.02).roundToDouble(),
    ); // small: about 2% of the photo
    final pad = fs * 0.5, gap = fs * 0.35, margin = fs * 0.9;
    final tp = TextPainter(
      text: TextSpan(
        text: watermarkText,
        style: TextStyle(
          color: const Color(0xF2FFFFFF),
          fontSize: fs,
          fontFamily: 'Mukta', // bundled with the app, so it looks the same on every phone
          fontWeight: FontWeight.w700,
          shadows: [
            Shadow(color: const Color(0x59000000), blurRadius: fs * 0.15),
          ],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final iw = emblem != null ? fs * 1.35 : 0.0;
    final bw = pad * 2 + iw + (emblem != null ? gap : 0) + tp.width;
    final bh = fs * 1.35 + pad;
    final x = w - margin - bw, y = h - margin - bh;

    c.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(x, y, bw, bh),
        Radius.circular(bh / 2),
      ),
      Paint()..color = const Color(0x6B000000),
    );
    if (emblem != null) {
      final r = Rect.fromLTWH(x + pad, y + (bh - iw) / 2, iw, iw);
      c.drawCircle(r.center, iw / 2, Paint()..color = const Color(0xFFFFFFFF));
      c.drawImageRect(
        emblem,
        Rect.fromLTWH(0, 0, emblem.width.toDouble(), emblem.height.toDouble()),
        r,
        Paint()..filterQuality = FilterQuality.medium,
      );
    }
    tp.paint(
      c,
      Offset(
        x + pad + iw + (emblem != null ? gap : 0),
        y + (bh - tp.height) / 2,
      ),
    );

    final out = await rec.endRecording().toImage(w, h);
    final png = await out.toByteData(format: ui.ImageByteFormat.png);
    photo.dispose();
    emblem?.dispose();
    out.dispose();
    return png == null ? bytes : png.buffer.asUint8List();
  } catch (_) {
    return bytes;
  }
}
