// test/unit/strap_days_test.dart

import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:healthy_tracker/features/cooper/heart_rate_monitor.dart';
import 'package:healthy_tracker/features/strap_days/strap_day_service.dart';
import 'package:healthy_tracker/features/strap_days/strap_days.dart';
import 'package:healthy_tracker/features/strap_days/strap_recorder.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeBand implements HeartRateSource {
  static const device = HeartRateDevice(id: 'AA:BB', name: 'Polar H10 1234ABCD', rssi: -50);
  final _samples = StreamController<HeartRateSample>.broadcast();
  final _connection = ValueNotifier(HeartRateConnection.disconnected);
  int connects = 0;

  void send(DateTime time, int bpm, [List<int> rr = const []]) => _samples.add(HeartRateSample(time, bpm, rr));
  void drop() => _connection.value = HeartRateConnection.disconnected;

  @override
  Stream<HeartRateDevice> scan() => Stream.value(device);

  @override
  Future<void> connect(HeartRateDevice device) async {
    connects++;
    _connection.value = HeartRateConnection.connected;
  }

  @override
  Stream<HeartRateSample> get samples => _samples.stream;

  @override
  ValueListenable<HeartRateConnection> get connection => _connection;

  @override
  Future<void> disconnect() async => _connection.value = HeartRateConnection.disconnected;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Martes 3/11/2026: el periodo va del miércoles 4 al martes 10.
  final firstDay = DateTime(2026, 11, 4);

  group('Sorteo', () {
    test('un laborable y un día de fin de semana dentro del periodo, con cualquier semilla', () {
      for (var seed = 0; seed < 200; seed++) {
        final plan = StrapDayPlan.draw(participantId: 'P1', firstDay: firstDay, random: Random(seed));
        expect(plan.strapDays, hasLength(2));
        final types = plan.strapDays.map((d) => d.type).toSet();
        expect(types, {StrapDayType.weekday, StrapDayType.weekend});
        for (final d in plan.strapDays) {
          expect(plan.period, contains(d.date));
        }
        expect(plan.strapDays.first.date.isBefore(plan.strapDays.last.date), isTrue);
      }
    });

    test('todos los días posibles salen alguna vez (no hay días preferidos)', () {
      final seen = <DateTime>{};
      for (var seed = 0; seed < 500; seed++) {
        seen.addAll(
          StrapDayPlan.draw(participantId: 'P1', firstDay: firstDay, random: Random(seed)).strapDays.map((d) => d.date),
        );
      }
      expect(seen, StrapDayPlan.draw(participantId: 'P1', firstDay: firstDay).period.toSet());
    });

    test('sin fin de semana en el periodo, los dos salen de lo que hay', () {
      final plan = StrapDayPlan.draw(participantId: 'P1', firstDay: DateTime(2026, 11, 9), days: 4, random: Random(1));
      expect(plan.strapDays, hasLength(2));
      expect(plan.strapDays.every((d) => d.type == StrapDayType.weekday), isTrue);
    });

    test('se guarda y se lee igual', () {
      final plan = StrapDayPlan.draw(participantId: 'P1', firstDay: firstDay, random: Random(3));
      final back = StrapDayPlan.fromMap(plan.toMap());
      expect(back.toMap(), plan.toMap());
    });
  });

  group('Cambio de día', () {
    final plan = StrapDayPlan(
      participantId: 'P1',
      firstDay: firstDay,
      days: 7,
      drawnAt: DateTime(2026, 11, 3, 12),
      strapDays: [
        StrapDay(date: DateTime(2026, 11, 5)),
        StrapDay(date: DateTime(2026, 11, 7)),
      ],
    );

    test('solo por otro del mismo tipo, a partir de mañana y libre', () {
      final options = plan.swapOptions(0, DateTime(2026, 11, 4, 9));
      // Laborables: 4 (hoy, no), 5 (el propio), 6, 9, 10.
      expect(options, [DateTime(2026, 11, 6), DateTime(2026, 11, 9), DateTime(2026, 11, 10)]);
      final weekend = plan.swapOptions(1, DateTime(2026, 11, 4, 9));
      expect(weekend, [DateTime(2026, 11, 8)]);
    });

    test('una sola vez, y guarda el día sorteado y el motivo', () {
      final now = DateTime(2026, 11, 4, 9);
      final swapped = plan.swap(0, DateTime(2026, 11, 9), reason: ' viaje de trabajo ', now: now);
      expect(swapped.strapDays[0].date, DateTime(2026, 11, 9));
      expect(swapped.strapDays[0].drawnDate, DateTime(2026, 11, 5));
      expect(swapped.strapDays[0].swapReason, 'viaje de trabajo');
      expect(swapped.swapOptions(0, now), isEmpty);
      expect(() => swapped.swap(0, DateTime(2026, 11, 10), reason: '', now: now), throwsArgumentError);
    });

    test('el día que ya ha llegado no se cambia', () {
      expect(plan.swapOptions(0, DateTime(2026, 11, 5, 7)), isEmpty);
    });
  });

  group('Recordatorios', () {
    test('la víspera, la mañana y al acostarse de cada día, solo los que no han pasado', () {
      final plan = StrapDayPlan(
        participantId: 'P1',
        firstDay: firstDay,
        days: 7,
        drawnAt: DateTime(2026, 11, 3, 12),
        strapDays: [
          StrapDay(date: DateTime(2026, 11, 5)),
          StrapDay(date: DateTime(2026, 11, 7)),
        ],
      );
      final all = StrapDayService.reminders(plan, const StrapDaysConfig(enabled: true), DateTime(2026, 11, 3, 12));
      expect(all.map((r) => r.when), [
        DateTime(2026, 11, 4, 21),
        DateTime(2026, 11, 5, 8),
        DateTime(2026, 11, 5, 23),
        DateTime(2026, 11, 6, 21),
        DateTime(2026, 11, 7, 8),
        DateTime(2026, 11, 7, 23),
      ]);
      final later = StrapDayService.reminders(plan, const StrapDaysConfig(enabled: true), DateTime(2026, 11, 5, 9));
      expect(later.map((r) => r.slot), [2, 3, 4, 5]);
    });

    test('ensureDrawn sortea una vez por participante y mantiene el sorteo', () async {
      SharedPreferences.setMockInitialValues({});
      final service = StrapDayService(scheduleReminders: false);
      const config = StrapDaysConfig(enabled: true);
      final a = await service.ensureDrawn('P1', config, now: DateTime(2026, 11, 3, 12), random: Random(1));
      final b = await service.ensureDrawn('P1', config, now: DateTime(2026, 11, 6, 12), random: Random(2));
      expect(b!.toMap(), a!.toMap());
      expect(a.firstDay, firstDay);
      final other = await service.ensureDrawn('P2', config, now: DateTime(2026, 11, 6, 12), random: Random(2));
      expect(other!.participantId, 'P2');
      expect(await service.ensureDrawn('P2', const StrapDaysConfig()), isNull);
    });
  });

  group('Grabación', () {
    late Directory dir;
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      dir = await Directory.systemTemp.createTemp('banda');
    });
    tearDown(() => dir.delete(recursive: true));

    test('escribe pulso y RR en el CSV del día y recuerda la banda', () async {
      final band = _FakeBand();
      final r = StrapRecorder(participantId: 'P 1', source: band, folder: dir, flushEvery: const Duration(hours: 1));
      await r.start(_FakeBand.device, now: DateTime(2026, 11, 5, 8));
      band.send(DateTime(2026, 11, 5, 8, 0, 1), 72, [812, 830]);
      band.send(DateTime(2026, 11, 5, 8, 0, 2), 73);
      await Future<void>.delayed(Duration.zero);
      await r.stop();
      final file = File('${dir.path}/banda_P_1_20261105.csv');
      final lines = await file.readAsLines();
      expect(lines.first, 'time_local,bpm,rr_ms');
      expect(lines, hasLength(3));
      expect(lines[1], endsWith(',72,812;830'));
      expect(lines[2], endsWith(',73,'));
      expect((await StrapRecorder.rememberedDevice())!.id, 'AA:BB');
    });

    test('si la banda se desconecta, vuelve a conectar', () async {
      final band = _FakeBand();
      final r = StrapRecorder(
        participantId: 'P1',
        source: band,
        folder: dir,
        retryEvery: const Duration(milliseconds: 10),
      );
      await r.start(_FakeBand.device);
      expect(band.connects, 1);
      band.drop();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(band.connects, 2);
      expect(r.disconnections, 1);
      await r.dispose();
    });
  });
}
