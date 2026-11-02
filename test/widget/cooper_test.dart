// test/widget/cooper_test.dart

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:healthy_tracker/core/database/database_helper.dart';
import 'package:healthy_tracker/core/export/drive_upload.dart';
import 'package:healthy_tracker/core/export/records_export.dart';
import 'package:healthy_tracker/core/network/redcap_service.dart';
import 'package:healthy_tracker/core/network/redcap_settings.dart';
import 'package:healthy_tracker/features/cooper/cooper_config.dart';
import 'package:healthy_tracker/features/cooper/cooper_repository.dart';
import 'package:healthy_tracker/features/cooper/cooper_screen.dart';
import 'package:healthy_tracker/features/cooper/heart_rate_monitor.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Banda de pecho falsa: aparece al buscar y da el pulso que le digan.
class _FakeBand implements HeartRateSource {
  static const device = HeartRateDevice(id: 'AA:BB', name: 'Polar H10 1234ABCD', rssi: -50);
  final _samples = StreamController<HeartRateSample>.broadcast();
  final _connection = ValueNotifier(HeartRateConnection.disconnected);

  void send(DateTime time, int bpm, [List<int> rr = const []]) => _samples.add(HeartRateSample(time, bpm, rr));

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

class _FakeCues implements CooperCues {
  final scheduled = <DateTime>[];
  var beeps = 0;
  var longBeeps = 0;
  var cancels = 0;
  bool screenOn = false;

  @override
  Future<void> scheduleEnd(DateTime when) async => scheduled.add(when);

  @override
  Future<void> cancelEnd() async => cancels++;

  @override
  void beep() => beeps++;

  @override
  void longBeep() => longBeeps++;

  @override
  Future<void> keepScreenOn(bool on) async => screenOn = on;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const participant = 'COOP_001';

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    await databaseFactory.setDatabasesPath(Directory.systemTemp.createTempSync('cooper_db').path);
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    RedcapSettings.instance = RedcapSettings(fallbackToken: '');
    DriveUploadSettings.instance = DriveUploadSettings();
    final db = await DatabaseHelper.instance.database;
    await db.delete('cooper_tests');
  });

  tearDownAll(() async {
    await DatabaseHelper.instance.close();
  });

  Future<void> showAndTap(WidgetTester tester, Key key) async {
    await tester.scrollUntilVisible(find.byKey(key), 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.byKey(key));
    await tester.pump();
  }

  Future<void> pumpUntil(WidgetTester tester, Finder finder) async {
    for (var i = 0; i < 80 && finder.evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    expect(finder, findsWidgets);
  }

  group('Pulso del servicio estándar (0x2A37)', () {
    final t = DateTime(2026, 11, 3, 10);

    test('8 bits sin RR', () {
      final s = parseHeartRateMeasurement([0x00, 72], t)!;
      expect(s.bpm, 72);
      expect(s.rrMs, isEmpty);
    });

    test('8 bits con RR, como la H10', () {
      // RR 1024/1024 s = 1000 ms y 820/1024 s ≈ 801 ms.
      final s = parseHeartRateMeasurement([0x10, 150, 0x00, 0x04, 0x34, 0x03], t)!;
      expect(s.bpm, 150);
      expect(s.rrMs, [1000, 801]);
    });

    test('16 bits y energía gastada antes de los RR', () {
      final s = parseHeartRateMeasurement([0x19, 0x2C, 0x01, 0x10, 0x00, 0x00, 0x02], t)!;
      expect(s.bpm, 300);
      expect(s.rrMs, [500]);
    });

    test('sin pulso o incompleto', () {
      expect(parseHeartRateMeasurement([0x00], t), isNull);
      expect(parseHeartRateMeasurement([0x00, 0], t), isNull);
      expect(parseHeartRateMeasurement([0x01, 0x50], t), isNull);
    });
  });

  group('Resultado', () {
    final start = DateTime(2026, 11, 3, 10, 0, 10);
    final result = CooperResult(
      participantId: participant,
      start: start,
      end: start.add(const Duration(minutes: 12)),
      completed: true,
      lapMeters: 400,
      laps: 7,
      extraMeters: 150,
      rpe: 9,
      hrDevice: _FakeBand.device.label,
      hr: [
        HeartRateSample(start.subtract(const Duration(seconds: 5)), 90),
        HeartRateSample(start.add(const Duration(minutes: 6)), 170, const [353]),
        HeartRateSample(start.add(const Duration(minutes: 11, seconds: 55)), 190),
        HeartRateSample(start.add(const Duration(minutes: 13)), 150),
      ],
    );

    test('distancia, VO2máx de Cooper y pulso de la prueba', () {
      expect(result.distanceMeters, 2950);
      expect(result.vo2max, closeTo(54.7, 0.05));
      // Solo cuentan las medidas entre el «ya» y el final.
      expect(result.hrMean, 180);
      expect(result.hrMax, 190);
      expect(result.hrEnd, 190);
      final series = jsonDecode(result.hrJson) as List;
      expect(series.first, [-5.0, 90, []]);
      expect(series[1], [360.0, 170, [353]]);
      expect(series, hasLength(4));
    });

    test('fila de REDCap: entry_type 7 con los campos cooper_*', () async {
      final db = await DatabaseHelper.instance.database;
      final id = await CooperRepository().insert(result);
      final row = (await db.query('cooper_tests', where: 'id = ?', whereArgs: [id])).single;
      final record = RedCapService.logRecord('cooper_tests', participant, row);
      expect(record['entry_type'], '7');
      expect(record['redcap_repeat_instrument'], 'healthy_tracker');
      expect(record['cooper_start'], '2026-11-03 10:00:10');
      expect(record['cooper_end'], '2026-11-03 10:12:10');
      expect(record['cooper_status'], '1');
      expect(record['cooper_lap_m'], '400');
      expect(record['cooper_laps'], '7');
      expect(record['cooper_extra_m'], '150');
      expect(record['cooper_distance_m'], '2950');
      expect(record['cooper_rpe'], '9');
      expect(record['cooper_incident'], '0');
      expect(record['cooper_hr_mean'], '180');
      expect(record['cooper_hr_device'], 'Polar H10 1234ABCD (AA:BB)');
      expect(record.containsKey('cooper_vo2max'), isFalse, reason: 'lo calcula REDCap');
      expect(RedCapService.matchFields['7'], ['cooper_start']);
      expect(await RedCapService.pendingCounts(), containsPair('cooper', 1));
    });

    test('va en el archivo de registros', () async {
      await CooperRepository().insert(result);
      final export = await RecordsExport.write(participant, now: DateTime(2026, 11, 3, 11));
      expect(export.counts['cooper'], 1);
      final data = jsonDecode(await export.file.readAsString()) as Map<String, dynamic>;
      final rows = (data['rows'] as List).cast<Map<String, dynamic>>();
      expect(rows.where((r) => r['entry_type'] == '7'), hasLength(1));
      expect((data['match_fields'] as Map)['7'], ['cooper_start']);
    });
  });

  group('Pantalla', () {
    testWidgets('conecta la banda, guía los 12 min y guarda vueltas, metros y pulso', (tester) async {
      var now = DateTime(2026, 11, 3, 10);
      final band = _FakeBand();
      final cues = _FakeCues();
      await tester.pumpWidget(MaterialApp(
        home: CooperScreen(
          participantId: participant,
          config: const CooperConfig(lapMeters: 400),
          source: band,
          cues: cues,
          now: () => now,
          testDuration: const Duration(minutes: 2),
          countdown: const Duration(seconds: 4),
          recovery: const Duration(seconds: 30),
        ),
      ));
      await tester.pump();

      // 1. Conectar: no se puede seguir sin pulso.
      await tester.tap(find.byKey(const ValueKey('cooper_device_AA:BB')));
      await tester.pump();
      await tester.pump();
      expect(tester.widget<FilledButton>(find.byKey(const ValueKey('cooper_next'))).onPressed, isNull);
      band.send(now, 80);
      await tester.pump();
      expect(find.text('80 lpm'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('cooper_next')));
      await tester.pump();

      // 2. Salida: cuenta atrás con pitidos y aviso programado del final.
      await tester.tap(find.byKey(const ValueKey('cooper_start')));
      await tester.pump();
      expect(cues.screenOn, isTrue);
      expect(cues.scheduled, [DateTime(2026, 11, 3, 10, 2, 4)]);
      band.send(now.add(const Duration(seconds: 1)), 95);
      for (var i = 0; i < 5; i++) {
        now = now.add(const Duration(seconds: 1));
        await tester.pump(const Duration(milliseconds: 200));
      }
      expect(cues.beeps, 3);
      expect(cues.longBeeps, 1);
      expect(find.text('¡Corre!'), findsOneWidget);

      // 3. Corriendo: pitido al minuto; atrás y los toques no hacen nada.
      now = DateTime(2026, 11, 3, 10, 1, 4);
      band.send(now, 170, const [350, 352]);
      await tester.pump(const Duration(milliseconds: 200));
      expect(cues.beeps, 4);
      await tester.tap(find.byKey(const ValueKey('cooper_stop')));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('¡Corre!'), findsOneWidget);

      // 4. Final a los 2 min (aquí): se piden vueltas y metros.
      now = DateTime(2026, 11, 3, 10, 2, 5);
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('¡Tiempo!'), findsOneWidget);
      expect(cues.longBeeps, 2);
      expect(cues.screenOn, isFalse);
      band.send(now.add(const Duration(seconds: 5)), 160);
      await tester.enterText(find.byKey(const ValueKey('cooper_laps')), '7');
      await tester.enterText(find.byKey(const ValueKey('cooper_extra')), '150');
      await tester.pump();
      expect(find.text('Distancia: 2950 m'), findsOneWidget);
      await showAndTap(tester, const ValueKey('cooper_rpe_8'));
      await showAndTap(tester, const ValueKey('cooper_save'));
      await pumpUntil(tester, find.textContaining('Prueba guardada'));

      final rows = await tester.runAsync(() => CooperRepository().all(participant));
      final row = rows!.single;
      expect(row['status'], 'done');
      expect(row['start_time'], DateTime(2026, 11, 3, 10, 0, 4).toIso8601String());
      expect(row['end_time'], DateTime(2026, 11, 3, 10, 2, 4).toIso8601String());
      expect(row['distance_m'], 2950);
      expect(row['rpe'], 8);
      expect(row['hr_device'], 'Polar H10 1234ABCD (AA:BB)');
      expect(row['hr_max'], 170);
      // Cuenta atrás, carrera y recuperación; no lo de antes de «Empezar».
      final series = jsonDecode(row['hr_json'] as String) as List;
      expect(series.map((s) => (s as List)[1]), [95, 170, 160]);
    });

    testWidgets('sin pulsómetro y detenida antes de tiempo', (tester) async {
      var now = DateTime(2026, 11, 3, 10);
      final cues = _FakeCues();
      await tester.pumpWidget(MaterialApp(
        home: CooperScreen(
          participantId: participant,
          config: const CooperConfig(lapMeters: 200),
          source: _FakeBand(),
          cues: cues,
          now: () => now,
          countdown: const Duration(seconds: 1),
        ),
      ));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('cooper_without_hr')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('cooper_start')));
      now = now.add(const Duration(seconds: 2));
      await tester.pump(const Duration(milliseconds: 200));
      now = now.add(const Duration(minutes: 5));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.longPress(find.byKey(const ValueKey('cooper_stop')));
      await tester.pump();
      expect(find.text('Prueba detenida'), findsOneWidget);
      expect(cues.cancels, 1);
      await tester.enterText(find.byKey(const ValueKey('cooper_laps')), '5');
      await tester.pump();
      await showAndTap(tester, const ValueKey('cooper_save'));
      await pumpUntil(tester, find.textContaining('Prueba guardada'));

      final row = (await tester.runAsync(() => CooperRepository().all(participant)))!.single;
      expect(row['status'], 'stopped');
      expect(row['incident'], 3);
      expect(row['distance_m'], 1000);
      expect(row['hr_device'], '');
      expect(row['hr_mean'], isNull);
    });
  });
}
