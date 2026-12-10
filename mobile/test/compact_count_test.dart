import 'package:abvp_connect/screens/reels_screen.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('view counts read like Instagram', () {
    expect(compactCount(0), '0');
    expect(compactCount(950), '950');
    expect(compactCount(1000), '1K');
    expect(compactCount(1250), '1.3K');
    expect(compactCount(48200), '48K');
    expect(compactCount(3400000), '3.4M');
  });
}
