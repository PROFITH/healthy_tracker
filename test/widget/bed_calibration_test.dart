// test/widget/bed_calibration_test.dart

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:healthy_tracker/core/constants/app_config.dart';
import 'package:healthy_tracker/core/database/database_helper.dart';
import 'package:healthy_tracker/core/export/drive_upload.dart';
import 'package:healthy_tracker/core/network/redcap_settings.dart';
import 'package:healthy_tracker/core/theme/app_theme.dart';
import 'package:healthy_tracker/features/bed_calibration/bed_calibration_config.dart';
import 'package:healthy_tracker/features/bed_calibration/bed_calibration_repository.dart';
import 'package:healthy_tracker/features/bed_calibration/bed_calibration_screen.dart';
import 'package:healthy_tracker/features/ema/ema_config.dart';
import 'package:healthy_tracker/features/home/home_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _FakeAlarm implements BedStepAlarm {
  final scheduled = <(DateTime, BedPhase)>[];
  var rings = 0;
  var cancels = 0;

  @override
  Future<void> schedule(DateTime when, BedPhase phase) async => scheduled.add((when, phase));

  @override
  Future<void> cancel() async => cancels++;

  @override
  void ring() => rings++;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const participant = 'BED_001';

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    // Base de datos propia: los demás archivos de pruebas corren a la vez.
    await databaseFactory.setDatabasesPath(Directory.systemTemp.createTempSync('bed_calibration_db').path);
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    RedcapSettings.instance = RedcapSettings(fallbackToken: '');
    DriveUploadSettings.instance = DriveUploadSettings();
    final db = await DatabaseHelper.instance.database;
    await db.delete('bed_calibrations');
  });

  tearDownAll(() async {
    await DatabaseHelper.instance.close();
  });

  /// Deja correr lo asíncrono real (SQLite) hasta que aparezca [finder].
  Future<void> pumpUntil(WidgetTester tester, Finder finder) async {
    for (var i = 0; i < 80 && finder.evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    expect(finder, findsWidgets);
  }

  group('Ajustes', () {
    test('los pasos siguen los ajustes y se guardan en el teléfono', () async {
      expect(const BedCalibrationConfig().steps.map((s) => s.phase),
          [BedPhase.empty, BedPhase.lying, BedPhase.partner]);
      const sides = BedCalibrationConfig(twoSides: true, partner: false, lyingMinutes: 10);
      expect(sides.steps.map((s) => s.phase), [BedPhase.empty, BedPhase.lyingLeft, BedPhase.lyingRight]);
      expect(sides.steps[1].duration, const Duration(minutes: 5));
      expect(sides.total, const Duration(minutes: 20));

      await const BedCalibrationConfig(enabled: true, emptyMinutes: 5).save();
      final loaded = await BedCalibrationConfig.load();
      expect(loaded.enabled, isTrue);
      expect(loaded.emptyMinutes, 5);
      expect(BedCalibrationConfig.fromMap(jsonDecode('{"emptyMinutes": 0}') as Map<String, dynamic>).emptyMinutes,
          10);
    });
  });

  testWidgets('la prueba guía cada paso, avisa al terminar y guarda las horas de cada fase', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1600));
    var clock = DateTime(2026, 11, 3, 22, 30);
    final alarm = _FakeAlarm();
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light(),
      home: BedCalibrationScreen(
        participantId: participant,
        config: const BedCalibrationConfig(enabled: true),
        alarm: alarm,
        now: () => clock,
      ),
    ));

    await tester.tap(find.byKey(const ValueKey('bed_begin')));
    await tester.pump();
    expect(find.text('Cama vacía'), findsWidgets);

    // Paso 1: cama vacía, 10 min.
    final start1 = clock;
    await tester.tap(find.byKey(const ValueKey('bed_step_start')));
    await tester.pump();
    expect(alarm.scheduled.single, (start1.add(const Duration(minutes: 10)), BedPhase.empty));
    clock = clock.add(const Duration(minutes: 4));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('06:00'), findsOneWidget);

    // La app se entera tarde (pantalla apagada): la fase acaba a su hora.
    clock = clock.add(const Duration(minutes: 7));
    await tester.pump(const Duration(seconds: 1));
    await pumpUntil(tester, find.text('Paso 2 de 3'));
    expect(alarm.rings, 1);

    // Paso 2: tumbado, empieza cuando el participante pulsa.
    final start2 = clock;
    await tester.tap(find.byKey(const ValueKey('bed_step_start')));
    await tester.pump();
    clock = clock.add(const Duration(minutes: 10));
    await tester.pump(const Duration(seconds: 1));
    await pumpUntil(tester, find.text('Paso 3 de 3'));

    // Paso 3: la pareja, que se puede saltar.
    await tester.tap(find.byKey(const ValueKey('bed_skip')));
    await pumpUntil(tester, find.byKey(const ValueKey('bed_close')));
    expect(alarm.rings, 2);

    final rows = await tester.runAsync(() async {
      final db = await DatabaseHelper.instance.database;
      return db.query('bed_calibrations', orderBy: 'id');
    });
    expect(rows!.map((r) => r['phase']), ['vacia', 'tumbado', 'pareja']);
    expect(rows.map((r) => r['status']), ['done', 'done', 'skipped']);
    expect(rows[0]['start_time'], start1.toIso8601String());
    expect(rows[0]['end_time'], start1.add(const Duration(minutes: 10)).toIso8601String());
    expect(rows[1]['start_time'], start2.toIso8601String());
    expect(rows[1]['end_time'], start2.add(const Duration(minutes: 10)).toIso8601String());
    expect(rows.every((r) => r['run_start'] == start1.toIso8601String()), isTrue);
    expect(await tester.runAsync(() => BedCalibrationRepository().lastCompleted(participant)),
        start2.add(const Duration(minutes: 10)));
  });

  testWidgets('dejar la prueba a medias guarda la fase en curso como cancelada', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1600));
    var clock = DateTime(2026, 11, 3, 22, 30);
    final alarm = _FakeAlarm();
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light(),
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => BedCalibrationScreen(
              participantId: participant,
              config: const BedCalibrationConfig(enabled: true),
              alarm: alarm,
              now: () => clock,
            ),
          )),
          child: const Text('abrir'),
        ),
      ),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('bed_begin')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('bed_step_start')));
    await tester.pump();
    clock = clock.add(const Duration(minutes: 3));
    await tester.tap(find.byKey(const ValueKey('bed_cancel')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('bed_cancel_confirm')));
    await pumpUntil(tester, find.text('abrir'));
    expect(alarm.cancels, 1);

    final rows = await tester.runAsync(() async {
      final db = await DatabaseHelper.instance.database;
      return db.query('bed_calibrations');
    });
    expect(rows!.single['status'], 'cancelled');
    expect(rows.single['end_time'], DateTime(2026, 11, 3, 22, 33).toIso8601String());
    expect(await tester.runAsync(() => BedCalibrationRepository().lastCompleted(participant)), isNull);
  });

  testWidgets('la pantalla principal ofrece la prueba activada hasta que se hace', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 2400));
    final config = AppStudyConfig(
      participantId: participant,
      enableNonWear: true,
      enableGenericActivity: true,
      enableEating: true,
      enableSleeping: true,
      nonWearDevices: const ['Muñeca'],
      assignedActivities: const [],
      prefilledMeals: const [],
      ema: const EmaConfig.disabled(),
    );
    SharedPreferences.setMockInitialValues({
      'bed_calibration_settings': jsonEncode(const BedCalibrationConfig(enabled: true).toMap()),
    });
    await tester.pumpWidget(MaterialApp(theme: AppTheme.light(), home: HomeScreen(config: config)));
    await pumpUntil(tester, find.byKey(const ValueKey('home_bed')));

    await tester.runAsync(() async {
      final repository = BedCalibrationRepository();
      final run = DateTime(2026, 11, 3, 22, 30);
      for (final phase in [BedPhase.empty, BedPhase.lying]) {
        await repository.insert(BedPhaseRecord(
          participantId: participant,
          run: run,
          phase: phase,
          start: run,
          end: run.add(const Duration(minutes: 10)),
          status: BedPhaseStatus.done,
        ));
      }
    });
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(MaterialApp(theme: AppTheme.light(), home: HomeScreen(config: config)));
    await pumpUntil(tester, find.byKey(const ValueKey('home_today')));
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    expect(find.byKey(const ValueKey('home_bed')), findsNothing);
  });
}
