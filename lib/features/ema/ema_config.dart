// lib/features/ema/ema_config.dart

/// Configuración de los avisos (EMA) leída del Día 0 de REDCap.
///
/// Cada día hay tres avisos a hora fija (sueño a `startHour`, comida a
/// `mealMinute` y ejercicio a `exerciseMinute`) y `promptsPerDay` avisos al
/// azar entre `startHour` y `endHour`.
///
/// Todos los campos son opcionales en REDCap: si `enable_ema` no existe o
/// vale 0, los avisos quedan desactivados y la app funciona como antes.
class EmaConfig {
  final bool enabled;

  /// Avisos aleatorios por día (además de los tres fijos).
  final int promptsPerDay;

  /// Hora del aviso de sueño, que abre también la franja de los aleatorios.
  final int startHour;
  final int endHour;

  /// Hora del aviso de comida, en minutos desde medianoche (15:00 = 900).
  final int mealMinute;

  /// Hora del aviso de ejercicio, en minutos desde medianoche (20:00 = 1200).
  final int exerciseMinute;
  final int minGapMinutes;
  final int days;

  /// Minutos para contestar un aviso aleatorio.
  final int expiryMinutes;

  /// Minutos para contestar los avisos fijos (sueño, comida y ejercicio).
  final int fixedExpiryMinutes;

  /// Periodo previo que proponen los avisos aleatorios ("antes de este aviso").
  final int recallMinutes;

  const EmaConfig({
    required this.enabled,
    this.promptsPerDay = 6,
    this.startHour = 8,
    this.endHour = 22,
    this.mealMinute = 15 * 60,
    this.exerciseMinute = 20 * 60,
    this.minGapMinutes = 45,
    this.days = 7,
    this.expiryMinutes = 30,
    this.fixedExpiryMinutes = 180,
    this.recallMinutes = 30,
  });

  const EmaConfig.disabled() : this(enabled: false);

  /// Lee una hora "HH:MM" (o solo "HH") y la devuelve en minutos.
  static int? parseClock(Object? raw) {
    final text = raw?.toString().trim() ?? '';
    final match = RegExp(r'^(\d{1,2})(?::(\d{2}))?$').firstMatch(text);
    if (match == null) return null;
    final hour = int.parse(match.group(1)!);
    final minute = int.parse(match.group(2) ?? '0');
    if (hour > 23 || minute > 59) return null;
    return hour * 60 + minute;
  }

  static String formatClock(int minutes) =>
      '${(minutes ~/ 60).toString().padLeft(2, '0')}:${(minutes % 60).toString().padLeft(2, '0')}';

  factory EmaConfig.fromRedcapJson(Map<String, dynamic> json) {
    int readInt(String key, int fallback, {int min = 0, int max = 1 << 30}) {
      final value = int.tryParse(json[key]?.toString().trim() ?? '');
      if (value == null) return fallback;
      return value.clamp(min, max);
    }

    final enabledRaw = json['enable_ema']?.toString().trim().toLowerCase();
    final enabled = enabledRaw == '1' || enabledRaw == 'true';

    var startHour = readInt('ema_start_hour', 8, max: 23);
    var endHour = readInt('ema_end_hour', 22, min: 1, max: 24);
    if (endHour <= startHour) {
      startHour = 8;
      endHour = 22;
    }

    return EmaConfig(
      enabled: enabled,
      promptsPerDay: readInt('ema_prompts_per_day', 6, max: 20),
      startHour: startHour,
      endHour: endHour,
      mealMinute: parseClock(json['ema_meal_time']) ?? 15 * 60,
      exerciseMinute: parseClock(json['ema_exercise_time']) ?? 20 * 60,
      minGapMinutes: readInt('ema_min_gap_min', 45, max: 240),
      days: readInt('ema_days', 7, min: 1, max: 14),
      expiryMinutes: readInt('ema_expiry_min', 30, min: 5, max: 120),
      fixedExpiryMinutes: readInt('ema_fixed_expiry_min', 180, min: 15, max: 720),
      recallMinutes: readInt('ema_recall_min', 30, min: 5, max: 240),
    );
  }

  Map<String, dynamic> toMap() => {
        'enabled': enabled,
        'promptsPerDay': promptsPerDay,
        'startHour': startHour,
        'endHour': endHour,
        'mealMinute': mealMinute,
        'exerciseMinute': exerciseMinute,
        'minGapMinutes': minGapMinutes,
        'days': days,
        'expiryMinutes': expiryMinutes,
        'fixedExpiryMinutes': fixedExpiryMinutes,
        'recallMinutes': recallMinutes,
      };

  factory EmaConfig.fromMap(Map<String, dynamic>? map) {
    if (map == null) return const EmaConfig.disabled();
    int read(String key, int fallback) => (map[key] as num?)?.toInt() ?? fallback;
    return EmaConfig(
      enabled: map['enabled'] == true,
      promptsPerDay: read('promptsPerDay', 6),
      startHour: read('startHour', 8),
      endHour: read('endHour', 22),
      mealMinute: read('mealMinute', 15 * 60),
      exerciseMinute: read('exerciseMinute', 20 * 60),
      minGapMinutes: read('minGapMinutes', 45),
      days: read('days', 7),
      expiryMinutes: read('expiryMinutes', 30),
      fixedExpiryMinutes: read('fixedExpiryMinutes', 180),
      recallMinutes: read('recallMinutes', 30),
    );
  }
}
