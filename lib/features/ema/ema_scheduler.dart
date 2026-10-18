// lib/features/ema/ema_scheduler.dart

import 'dart:math';

import 'ema_config.dart';

/// Genera el calendario de avisos aleatorios.
///
/// Cada día, la franja [startHour, endHour) se divide en `promptsPerDay`
/// bloques iguales y se elige un instante al azar dentro de cada bloque
/// (muestreo estratificado). Se deja un margen de `minGapMinutes / 2` en los
/// bordes de cada bloque, de modo que dos avisos seguidos nunca quedan a menos
/// de `minGapMinutes`. Si los bloques son demasiado cortos para ese margen, el
/// margen se reduce para que siga habiendo un aviso por bloque.
class EmaScheduler {
  static List<DateTime> generate({
    required EmaConfig config,
    required DateTime firstDay,
    Random? random,
    DateTime? notBefore,
  }) {
    final rng = random ?? Random();
    final windowMinutes = (config.endHour - config.startHour) * 60;
    final blockMinutes = windowMinutes / config.promptsPerDay;
    // Margen a cada lado; como máximo un 40 % del bloque.
    final margin = min(config.minGapMinutes / 2, blockMinutes * 0.4);

    final prompts = <DateTime>[];
    for (var day = 0; day < config.days; day++) {
      final windowStart = DateTime(
        firstDay.year,
        firstDay.month,
        firstDay.day + day,
        config.startHour,
      );

      for (var block = 0; block < config.promptsPerDay; block++) {
        final from = block * blockMinutes + margin;
        final to = (block + 1) * blockMinutes - margin;
        final offsetSeconds = ((from + rng.nextDouble() * (to - from)) * 60).round();
        final prompt = windowStart.add(Duration(seconds: offsetSeconds));

        if (notBefore == null || prompt.isAfter(notBefore)) {
          prompts.add(prompt);
        }
      }
    }
    return prompts;
  }
}
