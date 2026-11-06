// lib/features/strap_days/strap_days.dart

import 'dart:convert';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

/// Días de banda: en vida libre, el participante lleva la banda de pecho
/// (Polar H10) todo el día en dos días que sortea la app, uno laborable y
/// otro de fin de semana. Puede cambiar cada día una vez por otro del mismo
/// tipo. Así la referencia de frecuencia cardiaca es una muestra al azar de
/// la semana (no la eligen las personas) y la banda no añade avisos: solo un
/// recordatorio la víspera y otro por la mañana.
///
/// Se activa en «Ajustes del estudio» → «Días de banda».
class StrapDaysConfig {
  final bool enabled;

  /// Días de vida libre en los que se sortea (los mismos que los avisos).
  final int days;

  /// Hora del recordatorio de la víspera, en minutos desde medianoche.
  final int eveningMinute;

  /// Hora del recordatorio de la mañana del día de banda.
  final int morningMinute;

  /// Hora del recordatorio de terminar la grabación al acostarse.
  final int bedtimeMinute;

  /// Cambios que puede hacer el participante en cada día sorteado.
  final int swapsPerDay;

  const StrapDaysConfig({
    this.enabled = false,
    this.days = 7,
    this.eveningMinute = 21 * 60,
    this.morningMinute = 8 * 60,
    this.bedtimeMinute = 23 * 60,
    this.swapsPerDay = 1,
  });

  StrapDaysConfig copyWith({
    bool? enabled,
    int? days,
    int? eveningMinute,
    int? morningMinute,
    int? bedtimeMinute,
    int? swapsPerDay,
  }) =>
      StrapDaysConfig(
        enabled: enabled ?? this.enabled,
        days: days ?? this.days,
        eveningMinute: eveningMinute ?? this.eveningMinute,
        morningMinute: morningMinute ?? this.morningMinute,
        bedtimeMinute: bedtimeMinute ?? this.bedtimeMinute,
        swapsPerDay: swapsPerDay ?? this.swapsPerDay,
      );

  Map<String, dynamic> toMap() => {
    'enabled': enabled,
    'days': days,
    'eveningMinute': eveningMinute,
    'morningMinute': morningMinute,
    'bedtimeMinute': bedtimeMinute,
    'swapsPerDay': swapsPerDay,
  };

  factory StrapDaysConfig.fromMap(Map<String, dynamic>? map) {
    const d = StrapDaysConfig();
    if (map == null) return d;
    int read(String key, int fallback) => (map[key] as num?)?.toInt() ?? fallback;
    return StrapDaysConfig(
      enabled: map['enabled'] as bool? ?? d.enabled,
      days: read('days', d.days),
      eveningMinute: read('eveningMinute', d.eveningMinute),
      morningMinute: read('morningMinute', d.morningMinute),
      bedtimeMinute: read('bedtimeMinute', d.bedtimeMinute),
      swapsPerDay: read('swapsPerDay', d.swapsPerDay),
    );
  }

  static const String _prefsKey = 'strap_days_settings';

  static Future<StrapDaysConfig> load() async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString(_prefsKey);
      if (raw != null) return StrapDaysConfig.fromMap(Map<String, dynamic>.from(jsonDecode(raw) as Map));
    } catch (_) {}
    return const StrapDaysConfig();
  }

  Future<void> save() async => (await SharedPreferences.getInstance()).setString(_prefsKey, jsonEncode(toMap()));
}

/// Tipo de día: el sorteo coge uno de cada.
enum StrapDayType { weekday, weekend }

StrapDayType strapDayTypeOf(DateTime day) =>
    day.weekday == DateTime.saturday || day.weekday == DateTime.sunday ? StrapDayType.weekend : StrapDayType.weekday;

DateTime _dateOnly(DateTime t) => DateTime(t.year, t.month, t.day);

/// Un día de banda: la fecha que toca ahora, la que salió en el sorteo y,
/// si se cambió, cuándo y por qué.
class StrapDay {
  final DateTime date;
  final DateTime drawnDate;
  final int swaps;
  final String? swapReason;
  final DateTime? swappedAt;

  StrapDay({required DateTime date, DateTime? drawnDate, this.swaps = 0, this.swapReason, this.swappedAt})
    : date = _dateOnly(date),
      drawnDate = _dateOnly(drawnDate ?? date);

  StrapDayType get type => strapDayTypeOf(date);
  bool get swapped => swaps > 0;

  Map<String, dynamic> toMap() => {
    'date': _iso(date),
    'drawnDate': _iso(drawnDate),
    'swaps': swaps,
    if (swapReason != null) 'swapReason': swapReason,
    if (swappedAt != null) 'swappedAt': swappedAt!.toIso8601String(),
  };

  factory StrapDay.fromMap(Map<String, dynamic> map) => StrapDay(
    date: DateTime.parse(map['date'] as String),
    drawnDate: DateTime.parse((map['drawnDate'] ?? map['date']) as String),
    swaps: (map['swaps'] as num?)?.toInt() ?? 0,
    swapReason: map['swapReason'] as String?,
    swappedAt: map['swappedAt'] == null ? null : DateTime.parse(map['swappedAt'] as String),
  );

  static String _iso(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

/// El sorteo de un participante: el primer día de vida libre, cuántos días
/// dura y los dos días de banda.
class StrapDayPlan {
  final String participantId;
  final DateTime firstDay;
  final int days;
  final DateTime drawnAt;
  final List<StrapDay> strapDays;

  StrapDayPlan({
    required this.participantId,
    required DateTime firstDay,
    required this.days,
    required this.drawnAt,
    required this.strapDays,
  }) : firstDay = _dateOnly(firstDay);

  /// Días del periodo de vida libre.
  List<DateTime> get period => [
    for (var i = 0; i < days; i++) DateTime(firstDay.year, firstDay.month, firstDay.day + i),
  ];

  /// El día de banda de [day], si lo es.
  StrapDay? strapDayOn(DateTime day) {
    final d = _dateOnly(day);
    for (final s in strapDays) {
      if (s.date == d) return s;
    }
    return null;
  }

  /// Fechas por las que se puede cambiar el día [index] en [now]: del mismo
  /// tipo, dentro del periodo, a partir de mañana y que no sean ya de banda.
  /// Vacío si ese día ya se cambió las veces permitidas o ya ha llegado.
  List<DateTime> swapOptions(int index, DateTime now, {int swapsPerDay = 1}) {
    final day = strapDays[index];
    final today = _dateOnly(now);
    if (day.swaps >= swapsPerDay || !day.date.isAfter(today)) return const [];
    final taken = {for (final s in strapDays) s.date};
    return [
      for (final d in period)
        if (d.isAfter(today) && strapDayTypeOf(d) == day.type && !taken.contains(d)) d,
    ];
  }

  /// Plan con el día [index] cambiado a [newDate].
  StrapDayPlan swap(int index, DateTime newDate, {required String reason, required DateTime now, int swapsPerDay = 1}) {
    final options = swapOptions(index, now, swapsPerDay: swapsPerDay);
    final target = _dateOnly(newDate);
    if (!options.contains(target)) {
      throw ArgumentError('No se puede cambiar el día de banda a $target.');
    }
    final old = strapDays[index];
    final updated = [...strapDays];
    updated[index] = StrapDay(
      date: target,
      drawnDate: old.drawnDate,
      swaps: old.swaps + 1,
      swapReason: reason.trim().isEmpty ? null : reason.trim(),
      swappedAt: now,
    );
    return StrapDayPlan(
      participantId: participantId,
      firstDay: firstDay,
      days: days,
      drawnAt: drawnAt,
      strapDays: updated,
    );
  }

  Map<String, dynamic> toMap() => {
    'participantId': participantId,
    'firstDay': StrapDay._iso(firstDay),
    'days': days,
    'drawnAt': drawnAt.toIso8601String(),
    'strapDays': [for (final s in strapDays) s.toMap()],
  };

  factory StrapDayPlan.fromMap(Map<String, dynamic> map) => StrapDayPlan(
    participantId: map['participantId'] as String,
    firstDay: DateTime.parse(map['firstDay'] as String),
    days: (map['days'] as num).toInt(),
    drawnAt: DateTime.parse(map['drawnAt'] as String),
    strapDays: [for (final s in map['strapDays'] as List) StrapDay.fromMap(Map<String, dynamic>.from(s as Map))],
  );

  /// Sortea los días de banda: uno laborable y otro de fin de semana dentro
  /// de los [days] días que empiezan en [firstDay]. Si el periodo no tiene
  /// días de un tipo (menos de una semana), los dos salen del otro.
  static StrapDayPlan draw({
    required String participantId,
    required DateTime firstDay,
    int days = 7,
    Random? random,
    DateTime? now,
  }) {
    final rng = random ?? Random.secure();
    final start = _dateOnly(firstDay);
    final period = [for (var i = 0; i < days; i++) DateTime(start.year, start.month, start.day + i)];
    final weekdays = period.where((d) => strapDayTypeOf(d) == StrapDayType.weekday).toList();
    final weekends = period.where((d) => strapDayTypeOf(d) == StrapDayType.weekend).toList();
    final chosen = <DateTime>[];
    if (weekdays.isNotEmpty && weekends.isNotEmpty) {
      chosen
        ..add(weekdays[rng.nextInt(weekdays.length)])
        ..add(weekends[rng.nextInt(weekends.length)]);
    } else {
      final pool = [...period]..shuffle(rng);
      chosen.addAll(pool.take(min(2, pool.length)));
    }
    chosen.sort();
    return StrapDayPlan(
      participantId: participantId,
      firstDay: start,
      days: days,
      drawnAt: now ?? DateTime.now(),
      strapDays: [for (final d in chosen) StrapDay(date: d)],
    );
  }
}

/// Nombre del día en español, para la pantalla y los avisos.
String strapDayLabel(DateTime d) {
  const names = ['lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado', 'domingo'];
  return '${names[d.weekday - 1]} ${d.day}/${d.month}';
}
