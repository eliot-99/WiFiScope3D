import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wifiscope3d/main.dart';

void main() {
  testWidgets('screenshot 3d', (t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1.0;
    await t.pumpWidget(const WiFiScopeApp());
    await t.pump(const Duration(milliseconds: 600));
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shot-3d.png'));
  });
}
