// test/widget/strap_days_test.dart

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:healthy_tracker/core/storage/app_files.dart';
import 'package:healthy_tracker/features/cooper/heart_rate_monitor.dart';
import 'package:healthy_tracker/features/strap_days/strap_day_screen.dart';
import 'package:healthy_tracker/features/strap_days/strap_day_service.dart';
import 'package:healthy_tracker/features/strap_days/strap_days.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeBand implements HeartRateSource {
  static const device = HeartRateDevice(id: 'AA:BB', name: 'Polar H10 1234ABCD', rssi: -50);
  final _samples = StreamController<HeartRateSample>.broadcast();
  final _connection = ValueNotifier(HeartRateConnection.disconnected);

  void send(int bpm) => _samples.add(HeartRateSample(DateTime.now(), bpm, const [800]));

  @override
  Stream<HeartRateDevice> scan() => Stream.value(device);

  @override
  Future<void> connect(HeartRateDevice device) async => _connection.value = HeartRateConnection.connected;

  @override
  Stream<HeartRateSample> get samples => _samples.stream;

  @override
  ValueListenable<HeartRateConnection> get connection => _connection;

  @override
  Future<void> disconnect() async => _connection.value = HeartRateConnection.disconnected;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeBand band;
  late Directory dir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    band = _FakeBand();
    StrapSession.sourceOverride = band;
    dir = Directory.systemTemp.createTempSync('banda_w');
    AppFiles.baseOverride = dir;
  });

  tearDown(() async {
    await StrapSession.instance.stop();
    StrapSession.instance.recorder = null;
    StrapSession.sourceOverride = null;
    AppFiles.baseOverride = null;
  });

  // Jueves 5/11/2026 es día de banda; el otro, el sábado 7.
  final plan = StrapDayPlan(
    participantId: 'P1',
    firstDay: DateTime(2026, 11, 4),
    days: 7,
    drawnAt: DateTime(2026, 11, 3, 12),
    strapDays: [
      StrapDay(date: DateTime(2026, 11, 5)),
      StrapDay(date: DateTime(2026, 11, 7)),
    ],
  );

  Future<void> pumpUntil(WidgetTester tester, Finder finder) async {
    for (var i = 0; i < 80 && finder.evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    expect(finder, findsWidgets);
  }

  testWidgets('el día de banda conecta la banda, muestra el pulso y termina', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: StrapDayScreen(
          participantId: 'P1',
          plan: plan,
          config: const StrapDaysConfig(enabled: true),
          service: StrapDayService(scheduleReminders: false),
          now: () => DateTime(2026, 11, 5, 8),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('strap_scan')));
    await pumpUntil(tester, find.byKey(const ValueKey('strap_device_AA:BB')));
    await tester.tap(find.byKey(const ValueKey('strap_device_AA:BB')));
    await pumpUntil(tester, find.byKey(const ValueKey('strap_stop')));
    band.send(74);
    await pumpUntil(tester, find.text('74 lpm'));
    expect(StrapSession.instance.recording, isTrue);

    await tester.tap(find.byKey(const ValueKey('strap_stop')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('strap_stop_confirm')));
    await pumpUntil(tester, find.byKey(const ValueKey('strap_scan')));
    expect(StrapSession.instance.recording, isFalse);
    final csv = File('${dir.path}/banda/banda_P1_20261105.csv');
    expect(await tester.runAsync(csv.readAsLines), hasLength(2));
  });

  testWidgets('otro día no ofrece conectar, pero deja cambiar el día una vez', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: StrapDayScreen(
          participantId: 'P1',
          plan: plan,
          config: const StrapDaysConfig(enabled: true),
          service: StrapDayService(scheduleReminders: false),
          now: () => DateTime(2026, 11, 4, 10),
        ),
      ),
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('strap_scan')), findsNothing);
    expect(find.byKey(const ValueKey('strap_swap_1')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('strap_swap_1')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('strap_swap_reason')), 'boda');
    await tester.tap(find.byKey(const ValueKey('strap_swap_confirm')));
    for (var i = 0; i < 80 && find.byKey(const ValueKey('strap_swap_1')).evaluate().isNotEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('strap_swap_1')), findsNothing);
    expect(find.text('domingo 8/11'), findsOneWidget);
    final saved = await tester.runAsync(StrapDayService.loadPlan);
    expect(saved!.strapDays[1].swapReason, 'boda');
    expect(saved.strapDays[1].drawnDate, DateTime(2026, 11, 7));
  });
}
