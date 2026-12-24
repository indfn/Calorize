import 'package:calorize/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Android's bars follow the app's theme, even when the phone is set to the other one.
void main() {
  for (final (mode, phone, icons) in [
    ('light', Brightness.dark, Brightness.dark),
    ('dark', Brightness.light, Brightness.light),
    ('system', Brightness.dark, Brightness.light),
    ('system', Brightness.light, Brightness.dark),
  ]) {
    testWidgets('$mode app on a ${phone.name} phone', (tester) async {
      tester.platformDispatcher.platformBrightnessTestValue = phone;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      await tester.pumpWidget(MyApp(showOnboarding: true, themeMode: mode));
      await tester.pumpAndSettle();

      final bars = SystemChrome.latestStyle!;
      expect(bars.systemNavigationBarColor, Colors.transparent);
      expect(bars.systemNavigationBarContrastEnforced, isFalse);
      expect(bars.systemNavigationBarIconBrightness, icons);
      expect(bars.statusBarIconBrightness, icons);
    });
  }
}
