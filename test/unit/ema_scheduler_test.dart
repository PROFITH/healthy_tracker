// test/unit/ema_scheduler_test.dart

import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:healthy_tracker/core/network/redcap_mock_service.dart';
import 'package:healthy_tracker/features/ema/ema_config.dart';
import 'package:healthy_tracker/features/ema/ema_scheduler.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const config = EmaConfig(enabled: true);
  final firstDay = DateTime(2026, 10, 28);

  group('EmaScheduler', () {
    test('genera los avisos de cada día dentro de la franja', () {
      final prompts = EmaScheduler.generate(config: config, firstDay: firstDay, random: Random(1));

      expect(prompts, hasLength(config.days * config.promptsPerDay));
      for (final prompt in prompts) {
        expect(prompt.hour, greaterThanOrEqualTo(config.startHour));
        expect(prompt.hour, lessThan(config.endHour));
      }

      final days = prompts.map((p) => DateTime(p.year, p.month, p.day)).toSet();
      expect(days, hasLength(config.days));
    });

    test('pone un aviso por bloque y respeta la separación mínima', () {
      for (var seed = 0; seed < 50; seed++) {
        final prompts = EmaScheduler.generate(config: config, firstDay: firstDay, random: Random(seed));
        final blockMinutes = (config.endHour - config.startHour) * 60 / config.promptsPerDay;

        for (var i = 0; i < prompts.length; i++) {
          final dayStart = DateTime(prompts[i].year, prompts[i].month, prompts[i].day, config.startHour);
          final block = prompts[i].difference(dayStart).inSeconds ~/ (blockMinutes * 60);
          expect(block, i % config.promptsPerDay);

          if (i > 0 && i % config.promptsPerDay != 0) {
            expect(
              prompts[i].difference(prompts[i - 1]).inMinutes,
              greaterThanOrEqualTo(config.minGapMinutes),
            );
          }
        }
      }
    });

    test('no programa avisos en el pasado', () {
      final now = DateTime(2026, 10, 28, 15);
      final prompts = EmaScheduler.generate(
        config: config,
        firstDay: firstDay,
        random: Random(3),
        notBefore: now,
      );

      expect(prompts.every((p) => p.isAfter(now)), isTrue);
      expect(prompts.length, lessThan(config.days * config.promptsPerDay));
    });

    test('mantiene la hora local en el cambio de hora de octubre', () {
      // El 25/10/2026 termina el horario de verano en España.
      final prompts = EmaScheduler.generate(
        config: config,
        firstDay: DateTime(2026, 10, 24),
        random: Random(4),
      );
      for (final prompt in prompts) {
        expect(prompt.hour, inInclusiveRange(config.startHour, config.endHour - 1));
      }
    });

    test('reduce el margen si los bloques son cortos', () {
      const dense = EmaConfig(enabled: true, promptsPerDay: 20, startHour: 9, endHour: 11, minGapMinutes: 60);
      final prompts = EmaScheduler.generate(config: dense, firstDay: firstDay, random: Random(5));
      expect(prompts, hasLength(dense.days * 20));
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
