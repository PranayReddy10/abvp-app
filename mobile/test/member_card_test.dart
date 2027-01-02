import 'dart:io';
import 'dart:ui' as ui;

import 'package:abvp_connect/models.dart';
import 'package:abvp_connect/screens/member_card_screen.dart';
import 'package:abvp_connect/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _font(String family, String file) async {
  final l = FontLoader(family)
    ..addFont(Future.value(ByteData.view(File(file).readAsBytesSync().buffer)));
  await l.load();
}

Profile _profile({Map<String, dynamic>? unit}) => Profile({
  'member_id': 'ABVP-TG-004218',
  'username': 'anusha.r',
  'full_name': 'Anusha Reddy',
  'photo_url': null,
  'membership_status': 'approved',
  'verified': true,
  'blood_group': 'B+',
  'approved_at': '2025-08-14T10:00:00+05:30',
  'org_unit':
      unit ??
      {
        'id': 12,
        'label': 'Telangana › LB Nagar Vibhag › Rangareddy',
        'prant_name': 'Telangana',
        'vibhag_name': 'LB Nagar Vibhag',
      },
});

Widget _wrap(Widget child, GlobalKey key) => MaterialApp(
  theme: buildTheme(),
  home: Scaffold(
    backgroundColor: const Color(0xFFEDE3D6),
    body: Center(
      child: RepaintBoundary(
        key: key,
        child: Padding(padding: const EdgeInsets.all(20), child: child),
      ),
    ),
  ),
);

void main() {
  testWidgets(
    'membership card shows name, member ID, prant, vibhag, blood group and QR',
    (tester) async {
      final shot = Platform.environment['SHOT'];
      if (shot != null) {
        await _font('Anek', 'assets/fonts/AnekDevanagari.ttf');
        for (final f in ['Mukta-Regular', 'Mukta-Bold', 'Mukta-SemiBold']) {
          await _font('Mukta', 'assets/fonts/$f.ttf');
        }
      }
      await tester.binding.setSurfaceSize(const Size(420, 760));
      final key = GlobalKey();
      await tester.pumpWidget(_wrap(MemberCard(profile: _profile()), key));
      await tester.pump();
      for (final s in [
        'Anusha Reddy',
        '@anusha.r',
        'ABVP-TG-004218',
        'B+',
        'Telangana',
        'LB Nagar Vibhag',
        'Aug 2025',
        'abvpconnect.org',
      ]) {
        expect(find.textContaining(s), findsWidgets, reason: s);
      }
      expect(tester.takeException(), isNull);
      if (shot != null) {
        await tester.runAsync(() async {
          final b =
              key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final img = await b.toImage(pixelRatio: 3);
          final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
          File(shot).writeAsBytesSync(bytes!.buffer.asUint8List());
        });
      }
    },
  );

  testWidgets(
    'membership card falls back to the area path on an older server',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(420, 760));
      final key = GlobalKey();
      await tester.pumpWidget(
        _wrap(
          MemberCard(
            profile: _profile(
              unit: {'id': 3, 'label': 'Andhra Pradesh › Vizag Vibhag'},
            ),
          ),
          key,
        ),
      );
      await tester.pump();
      expect(find.text('Andhra Pradesh'), findsOneWidget);
      expect(find.text('Vizag Vibhag'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
