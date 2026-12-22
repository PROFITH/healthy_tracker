import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:healthy_tracker/core/constants/app_version.dart';
import 'package:healthy_tracker/features/onboarding/onboarding_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('la versión que se muestra es la de pubspec.yaml', () {
    final line = File('pubspec.yaml').readAsLinesSync().firstWhere((l) => l.startsWith('version:'));
    expect(line.replaceFirst('version:', '').trim().split('+').first, appVersion);
  });

  testWidgets('la primera pantalla enseña la versión en la esquina', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const MaterialApp(home: OnboardingScreen()));
    final version = find.text('v$appVersion');
    expect(version, findsOneWidget);
    expect(tester.getBottomLeft(version).dx, lessThan(20));
    expect(tester.getBottomLeft(version).dy, greaterThan(580));
  });
}
