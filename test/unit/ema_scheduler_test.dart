// test/unit/ema_scheduler_test.dart

import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:healthy_tracker/core/network/redcap_mock_service.dart';
import 'package:healthy_tracker/features/ema/ema_config.dart';
import 'package:healthy_tracker/features/ema/ema_prompt.dart';
import 'package:healthy_tracker/features/ema/ema_scheduler.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const config = EmaConfig(enabled: true);
  final firstDay = DateTime(2026, 10, 28);

  group('EmaScheduler', () {
    List<ScheduledEma> day(List<ScheduledEma> all, int index) {
      final date = DateTime(firstDay.year, firstDay.month, firstDay.day + index);
      return all.where((p) => DateTime(p.time.year, p.time.month, p.time.day) == date).toList();
    }

    test('cada día lleva sueño, comida y ejercicio a su hora y los aleatorios dentro de la franja', () {
      final prompts = EmaScheduler.generate(config: config, firstDay: firstDay, random: Random(1));
      expect(prompts, hasLength(config.days * (config.promptsPerDay + 3)));

      for (var d = 0; d < config.days; d++) {
        final today = day(prompts, d);
        String clock(ScheduledEma p) => EmaConfig.formatClock(p.time.hour * 60 + p.time.minute);
        expect(today.first.kind, EmaKind.sleep, reason: 'el primer aviso del día es el de sueño');
        expect(clock(today.first), '08:00');
        expect(clock(today.singleWhere((p) => p.kind == EmaKind.meal)), '15:00');
        expect(clock(today.singleWhere((p) => p.kind == EmaKind.exercise)), '20:00');

        final random = today.where((p) => p.kind == EmaKind.random).toList();
        expect(random, hasLength(config.promptsPerDay));
        for (final p in random) {
          expect(p.time.hour, inInclusiveRange(config.startHour, config.endHour - 1));
        }
      }
    });

    test('respeta la separación mínima entre todos los avisos', () {
      for (var seed = 0; seed < 50; seed++) {
        final prompts = EmaScheduler.generate(config: config, firstDay: firstDay, random: Random(seed));
        for (var d = 0; d < config.days; d++) {
          final today = day(prompts, d);
          for (var i = 1; i < today.length; i++) {
            expect(
              today[i].time.difference(today[i - 1].time).inMinutes,
              greaterThanOrEqualTo(config.minGapMinutes),
              reason: 'semilla $seed, día $d, avisos ${i - 1} y $i',
            );
          }
        }
      }
    });

    test('reparte los aleatorios según la duración de cada tramo', () {
      final prompts = EmaScheduler.generate(config: config, firstDay: firstDay, random: Random(2));
      final random = day(prompts, 0).where((p) => p.kind == EmaKind.random).toList();
      // 8-15 h (7 h), 15-20 h (5 h) y 20-22 h (2 h) para 6 avisos: 3, 2 y 1.
      expect(random.where((p) => p.time.hour < 15), hasLength(3));
      expect(random.where((p) => p.time.hour >= 15 && p.time.hour < 20), hasLength(2));
      expect(random.where((p) => p.time.hour >= 20), hasLength(1));
    });

    test('no programa avisos en el pasado', () {
      final now = DateTime(2026, 10, 28, 15);
      final prompts = EmaScheduler.generate(
        config: config,
        firstDay: firstDay,
        random: Random(3),
        notBefore: now,
      );

      expect(prompts.every((p) => p.time.isAfter(now)), isTrue);
      expect(prompts.length, lessThan(config.days * (config.promptsPerDay + 3)));
    });

    test('mantiene la hora local en el cambio de hora de octubre', () {
      // El 25/10/2026 termina el horario de verano en España.
      final prompts = EmaScheduler.generate(
        config: config,
        firstDay: DateTime(2026, 10, 24),
        random: Random(4),
      );
      for (final prompt in prompts) {
        expect(prompt.time.hour, inInclusiveRange(config.startHour, config.endHour - 1));
      }
      expect(prompts.where((p) => p.kind == EmaKind.sleep).every((p) => p.time.hour == 8), isTrue);
    });

    test('reduce el margen si los bloques son cortos', () {
      const dense = EmaConfig(enabled: true, promptsPerDay: 20, startHour: 9, endHour: 11, minGapMinutes: 60);
      final prompts = EmaScheduler.generate(config: dense, firstDay: firstDay, random: Random(5));
      expect(prompts.where((p) => p.kind == EmaKind.random), hasLength(dense.days * 20));
    });
  });

  group('EmaConfig', () {
    test('lee los campos de REDCap y aplica valores por defecto', () {
      final config = EmaConfig.fromRedcapJson({
        'enable_ema': '1',
        'ema_prompts_per_day': '6',
        'ema_start_hour': '9',
        'ema_end_hour': '',
      });

      expect(config.enabled, isTrue);
      expect(config.promptsPerDay, 6);
      expect(config.startHour, 9);
      expect(config.endHour, 22);
      expect(config.days, 7);
      expect(config.expiryMinutes, 30);
      expect(config.mealMinute, 15 * 60);
      expect(config.exerciseMinute, 20 * 60);
      expect(config.recallMinutes, 30);
    });

    test('lee las horas de comida y ejercicio y el periodo previo', () {
      final config = EmaConfig.fromRedcapJson({
        'enable_ema': '1',
        'ema_meal_time': '14:30',
        'ema_exercise_time': '21',
        'ema_recall_min': '60',
        'ema_fixed_expiry_min': '120',
      });
      expect(config.mealMinute, 14 * 60 + 30);
      expect(config.exerciseMinute, 21 * 60);
      expect(config.recallMinutes, 60);
      expect(config.fixedExpiryMinutes, 120);
      expect(EmaConfig.fromRedcapJson({'ema_meal_time': '25:00'}).mealMinute, 15 * 60);
    });

    test('queda desactivado si REDCap no tiene los campos', () {
      expect(EmaConfig.fromRedcapJson({}).enabled, isFalse);
    });

    test('corrige una franja imposible', () {
      final config = EmaConfig.fromRedcapJson({'enable_ema': 1, 'ema_start_hour': 20, 'ema_end_hour': 10});
      expect([config.startHour, config.endHour], [8, 22]);
    });

    test('llega desde el JSON de prueba de REDCap y sobrevive al guardado local', () async {
      final p1 = await RedCapMockService.getMockConfigForParticipant('1');
      final p2 = await RedCapMockService.getMockConfigForParticipant('2');

      expect(p1!.ema.enabled, isTrue);
      expect(p1.ema.promptsPerDay, 7);
      expect(p2!.ema.enabled, isFalse);

      final restored = EmaConfig.fromMap(p1.ema.toMap());
      expect(restored.toMap(), p1.ema.toMap());
    });
  });
}
