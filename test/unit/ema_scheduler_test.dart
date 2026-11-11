// test/unit/ema_scheduler_test.dart

import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:healthy_tracker/core/constants/app_config.dart';
import 'package:healthy_tracker/features/ema/ema_config.dart';
import 'package:healthy_tracker/features/ema/ema_prompt.dart';
import 'package:healthy_tracker/features/ema/ema_scheduler.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const config = EmaConfig();
  final firstDay = DateTime(2026, 10, 28);

  String clock(ScheduledEma p) => EmaConfig.formatClock(p.time.hour * 60 + p.time.minute);

  group('EmaScheduler', () {
    List<ScheduledEma> day(List<ScheduledEma> all, int index) {
      final date = DateTime(firstDay.year, firstDay.month, firstDay.day + index);
      return all.where((p) => DateTime(p.time.year, p.time.month, p.time.day) == date).toList();
    }

    test('valores por defecto (06/11/2026): 6 avisos al día, 4 a hora fija y 2 al azar', () {
      for (var seed = 0; seed < 20; seed++) {
        final prompts = EmaScheduler.generate(config: config, firstDay: firstDay, random: Random(seed));
        expect(config.randomPerDay, 2);
        expect(prompts, hasLength(config.days * 6));

        for (var d = 0; d < config.days; d++) {
          final today = day(prompts, d);
          expect(today.first.kind, EmaKind.sleep, reason: 'el primer aviso del día es el de sueño');
          expect(clock(today.first), '08:00');
          expect([for (final p in today.where((p) => p.kind == EmaKind.meal)) clock(p)], ['15:30', '21:30']);
          // El cierre del día (ejercicio y dispositivos) es el último aviso.
          expect(today.last.kind, EmaKind.exercise);
          expect(clock(today.last), '22:30');

          final random = today.where((p) => p.kind == EmaKind.random).toList();
          expect(random, hasLength(2));
          // Uno en cada tramo largo: antes de comer y por la tarde.
          expect(random.where((p) => p.time.hour < 15 || (p.time.hour == 15 && p.time.minute < 30)), hasLength(1));
          expect(random.every((p) => p.time.isBefore(DateTime(p.time.year, p.time.month, p.time.day, 21, 30))), isTrue);
        }
      }
    });

    test('respeta la separación mínima entre todos los avisos', () {
      const more = EmaConfig(totalPerDay: 9);
      for (var seed = 0; seed < 50; seed++) {
        final prompts = EmaScheduler.generate(config: more, firstDay: firstDay, random: Random(seed));
        expect(prompts, hasLength(more.days * 9));
        for (var d = 0; d < more.days; d++) {
          final today = day(prompts, d);
          for (var i = 1; i < today.length; i++) {
            expect(
              today[i].time.difference(today[i - 1].time).inMinutes,
              greaterThanOrEqualTo(more.minGapMinutes),
              reason: 'semilla $seed, día $d, avisos ${i - 1} y $i',
            );
          }
        }
      }
    });

    test('reparte los aleatorios según la duración de cada tramo', () {
      // 8:00-15:30 (7,5 h), 15:30-21:30 (6 h) y 21:30-22:30 (1 h) para 6 avisos: 3, 3 y 0.
      const more = EmaConfig(totalPerDay: 10);
      final prompts = EmaScheduler.generate(config: more, firstDay: firstDay, random: Random(2));
      final random = day(prompts, 0).where((p) => p.kind == EmaKind.random).toList();
      int minute(ScheduledEma p) => p.time.hour * 60 + p.time.minute;
      expect(random, hasLength(6));
      expect(random.where((p) => minute(p) < 15 * 60 + 30), hasLength(3));
      expect(random.where((p) => minute(p) > 15 * 60 + 30 && minute(p) < 21 * 60 + 30), hasLength(3));
    });

    test('no programa avisos en el pasado', () {
      final now = DateTime(2026, 10, 28, 15);
      final prompts = EmaScheduler.generate(config: config, firstDay: firstDay, random: Random(3), notBefore: now);

      expect(prompts.every((p) => p.time.isAfter(now)), isTrue);
      expect(prompts.length, lessThan(config.days * 6));
    });

    test('mantiene la hora local en el cambio de hora de octubre', () {
      // El 25/10/2026 termina el horario de verano en España.
      final prompts = EmaScheduler.generate(config: config, firstDay: DateTime(2026, 10, 24), random: Random(4));
      for (final prompt in prompts) {
        expect(prompt.time.hour, inInclusiveRange(8, 23));
      }
      expect(prompts.where((p) => p.kind == EmaKind.sleep).every((p) => p.time.hour == 8), isTrue);
    });

    test('reduce el margen si los bloques son cortos', () {
      const dense = EmaConfig(
        totalPerDay: 22,
        firstMinute: 9 * 60,
        lastMinute: 11 * 60,
        mealMinutes: [],
        exerciseMinute: 10 * 60,
        minGapMinutes: 60,
      );
      final prompts = EmaScheduler.generate(config: dense, firstDay: firstDay, random: Random(5));
      expect(dense.randomPerDay, 19);
      expect(prompts, hasLength(dense.days * 22));
    });

    test('con más comidas o sin ellas cambia el número de aleatorios', () {
      expect(const EmaConfig(mealMinutes: [13 * 60]).randomPerDay, 3);
      expect(const EmaConfig(mealMinutes: [10 * 60, 13 * 60, 21 * 60]).randomPerDay, 1);
      expect(const EmaConfig(totalPerDay: 3).randomPerDay, 0);
    });
  });

  group('EmaConfig', () {
    test('valores por defecto pedidos para RUN4HEALTH', () {
      expect(config.enabled, isTrue);
      expect(config.totalPerDay, 6);
      expect(config.firstMinute, 8 * 60);
      expect(config.lastMinute, 22 * 60 + 30);
      expect(config.mealMinutes, [15 * 60 + 30, 21 * 60 + 30]);
      expect(config.exerciseMinute, 22 * 60 + 30);
      expect(config.expiryMinutes, 60);
      expect(config.recallMinutes, 15);
      expect(config.unlockDetection, isTrue);
      expect(config.validate(), isEmpty);
    });

    test('detecta configuraciones imposibles', () {
      expect(const EmaConfig(lastMinute: 7 * 60).validate(), isNotEmpty);
      expect(const EmaConfig(totalPerDay: 3).validate(), isNotEmpty);
      expect(const EmaConfig(exerciseMinute: 23 * 60 + 30).validate(), isNotEmpty);
      expect(const EmaConfig(morningWatchMinute: 9 * 60).validate(), isNotEmpty);
    });

    test('los ajustes por defecto guardados por versiones anteriores pasan a los de ahora', () async {
      expect(const EmaConfig().expiryMinutes, 60);
      expect(const EmaConfig().toMap()['version'], EmaConfig.settingsVersion);

      // Ajustes guardados por la versión 1, cuyo valor por defecto era 30.
      SharedPreferences.setMockInitialValues({'ema_settings': jsonEncode({'enabled': true, 'expiryMinutes': 30})});
      expect((await EmaConfig.load()).expiryMinutes, 60);

      // Los valores por defecto de la versión 2 pasan al calendario nuevo; lo
      // que eligió el equipo (8 avisos) se queda.
      SharedPreferences.setMockInitialValues({
        'ema_settings': jsonEncode({
          'version': 2,
          'totalPerDay': 8,
          'lastMinute': 23 * 60,
          'mealMinutes': [13 * 60, 21 * 60],
          'exerciseMinute': 20 * 60,
          'expiryMinutes': 120,
          'recallMinutes': 30,
        }),
      });
      final migrated = await EmaConfig.load();
      expect(migrated.totalPerDay, 8);
      expect(migrated.mealMinutes, [15 * 60 + 30, 21 * 60 + 30]);
      expect(migrated.exerciseMinute, 22 * 60 + 30);
      expect(migrated.lastMinute, 22 * 60 + 30);
      expect(migrated.expiryMinutes, 60);
      expect(migrated.recallMinutes, 15);

      // Con la versión actual, 30 minutos es una elección del equipo y se respeta.
      SharedPreferences.setMockInitialValues({
        'ema_settings': jsonEncode({'version': EmaConfig.settingsVersion, 'expiryMinutes': 30}),
      });
      expect((await EmaConfig.load()).expiryMinutes, 30);
    });

    test('se guarda en el teléfono y no depende de REDCap', () async {
      SharedPreferences.setMockInitialValues({});
      expect((await EmaConfig.load()).toMap(), config.toMap());

      const custom = EmaConfig(totalPerDay: 8, mealMinutes: [14 * 60], recallMinutes: 60, unlockDetection: false);
      await custom.save();
      expect((await EmaConfig.load()).toMap(), custom.toMap());

      // La configuración de REDCap ya no trae los avisos.
      final fromRedcap = AppStudyConfig.fromRedCapJson({
        'record_id': '1',
        'enable_ema': '0',
        'ema_prompts_per_day': '2',
      });
      expect(fromRedcap.ema.enabled, isFalse);
      // Formularios sin rellenar en REDCap: activados; un «No» (0) los quita.
      expect(fromRedcap.enableEating && fromRedcap.enableSleeping && fromRedcap.enableNonWear, isTrue);
      expect(AppStudyConfig.fromRedCapJson({'record_id': '1', 'enable_eating': '0'}).enableEating, isFalse);
      expect(fromRedcap.withEma(custom).ema.totalPerDay, 8);
    });
  });
}
