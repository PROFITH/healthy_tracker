// lib/features/ema/ema_scheduler.dart

import 'dart:math';

import 'ema_config.dart';
import 'ema_prompt.dart';

/// Un aviso del calendario: cuándo salta y de qué tipo es.
class ScheduledEma {
  final DateTime time;
  final EmaKind kind;
  const ScheduledEma(this.time, this.kind);
}

/// Genera el calendario de avisos.
///
/// Cada día lleva los avisos fijos de [EmaConfig.fixedPrompts]: sueño a
/// `firstMinute`, comidas, ejercicio y el último a `lastMinute` (este, del
/// tipo aleatorio). Los avisos fijos parten la franja [firstMinute,
/// lastMinute] en tramos; los `randomPerDay` avisos aleatorios se reparten
/// entre los tramos según su duración, y dentro de cada tramo se dividen en
/// bloques iguales con un aviso al azar por bloque (muestreo estratificado).
/// Los aleatorios quedan al menos `minGapMinutes` después y antes de un aviso
/// fijo, y a `minGapMinutes / 2` del borde de su bloque, así que dos avisos
/// seguidos nunca quedan a menos de `minGapMinutes`. Si los bloques son
/// demasiado cortos, el margen se reduce para que siga habiendo un aviso por
/// bloque.
///
/// La hora del aviso de sueño es la de reserva: en Android salta antes si el
/// participante desbloquea el móvil (ver `MorningWatcher`).
class EmaScheduler {
  static List<ScheduledEma> generate({
    required EmaConfig config,
    required DateTime firstDay,
    Random? random,
    DateTime? notBefore,
  }) {
    final rng = random ?? Random();
    final fixed = {
      for (final entry in config.fixedPrompts.entries)
        if (entry.key < 24 * 60)
          entry.key: switch (entry.value) {
            FixedPromptKind.sleep => EmaKind.sleep,
            FixedPromptKind.meal => EmaKind.meal,
            FixedPromptKind.exercise => EmaKind.exercise,
            FixedPromptKind.last => EmaKind.random,
          },
    };

    final randomMinutes = _randomMinutes(
      config,
      fixed.keys.toList()..sort(),
      config.firstMinute,
      min(config.lastMinute, 24 * 60),
      rng,
    );

    final prompts = <ScheduledEma>[];
    for (var day = 0; day < config.days; day++) {
      final midnight = DateTime(firstDay.year, firstDay.month, firstDay.day + day);
      DateTime at(double minutes) => DateTime(
            midnight.year,
            midnight.month,
            midnight.day,
            0,
            0,
            (minutes * 60).round(),
          );

      final today = <ScheduledEma>[
        for (final entry in fixed.entries) ScheduledEma(at(entry.key.toDouble()), entry.value),
        for (final minutes in randomMinutes()) ScheduledEma(at(minutes), EmaKind.random),
      ]..sort((a, b) => a.time.compareTo(b.time));

      prompts.addAll(today.where((p) => notBefore == null || p.time.isAfter(notBefore)));
    }
    return prompts;
  }

  /// Devuelve una función que sortea los minutos de los aleatorios de un día.
  static List<double> Function() _randomMinutes(
    EmaConfig config,
    List<int> fixedSorted,
    int windowStart,
    int windowEnd,
    Random rng,
  ) {
    // Tramos entre avisos fijos dentro de la franja de los aleatorios.
    final cuts = {...fixedSorted.where((m) => m >= windowStart && m < windowEnd), windowStart, windowEnd}.toList()
      ..sort();
    final fixedSet = fixedSorted.toSet();
    final segments = <({int from, int to, bool fixedEnd})>[];
    for (var i = 0; i < cuts.length - 1; i++) {
      if (cuts[i + 1] > cuts[i]) {
        segments.add((from: cuts[i], to: cuts[i + 1], fixedEnd: fixedSet.contains(cuts[i + 1])));
      }
    }

    // Reparto proporcional a la duración (método del mayor resto).
    final total = segments.fold<int>(0, (sum, s) => sum + (s.to - s.from));
    final counts = List<int>.filled(segments.length, 0);
    if (total > 0 && config.randomPerDay > 0) {
      final exact = [for (final s in segments) config.randomPerDay * (s.to - s.from) / total];
      for (var i = 0; i < segments.length; i++) {
        counts[i] = exact[i].floor();
      }
      final order = List<int>.generate(segments.length, (i) => i)
        ..sort((a, b) => (exact[b] - counts[b]).compareTo(exact[a] - counts[a]));
      var left = config.randomPerDay - counts.fold<int>(0, (a, b) => a + b);
      for (final i in order) {
        if (left == 0) break;
        counts[i]++;
        left--;
      }
    }

    return () {
      final minutes = <double>[];
      for (var s = 0; s < segments.length; s++) {
        final segment = segments[s];
        final n = counts[s];
        if (n == 0) continue;
        final block = (segment.to - segment.from) / n;
        final half = min(config.minGapMinutes / 2, block * 0.4);
        // Junto a un aviso fijo se deja la separación completa.
        final full = min(config.minGapMinutes.toDouble(), block * 0.4);
        for (var b = 0; b < n; b++) {
          final from = segment.from + b * block + (b == 0 ? full : half);
          final to = segment.from + (b + 1) * block - (b == n - 1 && segment.fixedEnd ? full : half);
          minutes.add(from + rng.nextDouble() * max(to - from, 0));
        }
      }
      return minutes;
    };
  }
}
