import 'dart:convert';

import 'package:abvp_connect/brand.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// A 1×1 PNG.
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

void main() {
  tearDown(() => brandLogo.value = null);

  testWidgets('shows the built-in emblem until admin uploads a logo', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: Center(child: BrandLogo(size: 80))),
    );
    final asset = tester.widget<Image>(find.byType(Image));
    expect(asset.image, isA<AssetImage>());

    brandLogo.value = _png;
    await tester.pump();
    expect(tester.widget<Image>(find.byType(Image)).image, isA<MemoryImage>());
    expect(find.byType(ClipOval), findsOneWidget);
    expect(brandLogoImage(), isA<MemoryImage>());

    brandLogo.value = null;
    await tester.pump();
    expect(tester.widget<Image>(find.byType(Image)).image, isA<AssetImage>());
  });
}
