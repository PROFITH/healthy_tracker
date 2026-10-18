// lib/features/ema/ema_config.dart

/// Configuración de los avisos aleatorios (EMA) leída del Día 0 de REDCap.
///
/// Todos los campos son opcionales en REDCap: si `enable_ema` no existe o
/// vale 0, los avisos quedan desactivados y la app funciona como antes.
class EmaConfig {
  final bool enabled;
  final int promptsPerDay;
  final int startHour;
  final int endHour;
  final int minGapMinutes;
  final int days;
  final int expiryMinutes;

  const EmaConfig({
    required this.enabled,
    this.promptsPerDay = 7,
    this.startHour = 8,
    this.endHour = 22,
    this.minGapMinutes = 45,
    this.days = 7,
    this.expiryMinutes = 30,
  });

  const EmaConfig.disabled() : this(enabled: false);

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
      promptsPerDay: readInt('ema_prompts_per_day', 7, min: 1, max: 20),
      startHour: startHour,
      endHour: endHour,
      minGapMinutes: readInt('ema_min_gap_min', 45, max: 240),
      days: readInt('ema_days', 7, min: 1, max: 14),
      expiryMinutes: readInt('ema_expiry_min', 30, min: 5, max: 120),
    );
  }

  Map<String, dynamic> toMap() => {
        'enabled': enabled,
        'promptsPerDay': promptsPerDay,
        'startHour': startHour,
        'endHour': endHour,
        'minGapMinutes': minGapMinutes,
        'days': days,
        'expiryMinutes': expiryMinutes,
      };

  factory EmaConfig.fromMap(Map<String, dynamic>? map) {
    if (map == null) return const EmaConfig.disabled();
    return EmaConfig(
      enabled: map['enabled'] == true,
      promptsPerDay: (map['promptsPerDay'] as num?)?.toInt() ?? 7,
      startHour: (map['startHour'] as num?)?.toInt() ?? 8,
      endHour: (map['endHour'] as num?)?.toInt() ?? 22,
      minGapMinutes: (map['minGapMinutes'] as num?)?.toInt() ?? 45,
      days: (map['days'] as num?)?.toInt() ?? 7,
      expiryMinutes: (map['expiryMinutes'] as num?)?.toInt() ?? 30,
    );
  }
}
