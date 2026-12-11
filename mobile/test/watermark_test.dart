import 'dart:io';
import 'dart:ui' as ui;

import 'package:abvp_connect/util/watermark.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('saved photos get the www.abvpconnect.org mark in the corner', (
    tester,
  ) async {
    await tester.runAsync(() async {
      // A plain 800x600 photo.
      final rec = ui.PictureRecorder();
      Canvas(rec).drawRect(
        const Rect.fromLTWH(0, 0, 800, 600),
        Paint()..color = const Color(0xFFF7C79B),
      );
      final img = await rec.endRecording().toImage(800, 600);
      final src = (await img.toByteData(format: ui.ImageByteFormat.png))!.buffer
          .asUint8List();

      final out = await watermarkImage(src);
      expect(out, isNot(equals(src)));
      final decoded = (await (await ui.instantiateImageCodec(
        out,
      )).getNextFrame()).image;
      expect(decoded.width, 800);
      expect(decoded.height, 600);
      final px = (await decoded.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!;
      int at(int x, int y) => px.getUint32((y * 800 + x) * 4);
      // Top-left untouched, bottom-right corner darkened by the mark.
      expect(at(20, 20), at(400, 100));
      expect(at(720, 575) != at(20, 20), isTrue);
      final f = File('${Directory.systemTemp.path}/abvp_wm_test.png');
      await f.writeAsBytes(out);
      // ignore: avoid_print
      print('watermarked sample: ${f.path}');
    });
  });
}
