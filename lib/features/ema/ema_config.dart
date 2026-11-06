// lib/features/ema/ema_config.dart

import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Configuración de los avisos (EMA). Se ajusta en la propia app («Ajustes
/// de avisos» en el menú de la pantalla principal) y se guarda en el
/// teléfono; ya no se lee de REDCap.
///
/// Cada día hay `totalPerDay` avisos:
/// - el primero, de sueño, al primer desbloqueo del móvil entre
///   `morningWatchMinute` y `firstMinute` (Android); si el participante no
///   lo mira antes, salta a `firstMinute`. En iOS salta siempre a
///   `firstMinute`;
/// - uno de comida a cada hora de `mealMinutes`;
/// - uno de ejercicio a `exerciseMinute`;
/// - el último, del tipo «¿qué estabas haciendo?», a `lastMinute`;
/// - el resto, del mismo tipo, al azar entre el primero y el último.
class EmaConfig {
  final bool enabled;

  /// Avisos por día, contando los fijos (sueño, comidas, ejercicio y último).
  final int totalPerDay;

  /// Hora del aviso de sueño si el participante no ha mirado antes el móvil,
  /// en minutos desde medianoche (08:00 = 480).
  final int firstMinute;

  /// Hora del último aviso del día (23:00 = 1380).
  final int lastMinute;

  /// Horas de los avisos de comida (13:00 y 21:00).
  final List<int> mealMinutes;

  /// Hora del aviso de ejercicio (20:00 = 1200).
  final int exerciseMinute;

  /// Lanzar el aviso de sueño al primer desbloqueo de la mañana (Android).
  final bool unlockDetection;

  /// Desde qué hora cuenta un desbloqueo como «primero de la mañana».
  final int morningWatchMinute;

  final int minGapMinutes;
  final int days;

  /// Minutos para contestar un aviso aleatorio (y el último del día). La
  /// notificación sigue en la barra hasta que pasan.
  final int expiryMinutes;

  /// Minutos para contestar los avisos de sueño, comida y ejercicio.
  final int fixedExpiryMinutes;

  /// Periodo previo que proponen los avisos aleatorios ("antes de este aviso").
  final int recallMinutes;

  const EmaConfig({
    this.enabled = true,
    this.totalPerDay = 6,
    this.firstMinute = 8 * 60,
    this.lastMinute = 22 * 60 + 30,
    this.mealMinutes = const [15 * 60 + 30, 21 * 60 + 30],
    this.exerciseMinute = 22 * 60 + 30,
    this.unlockDetection = true,
    this.morningWatchMinute = 5 * 60,
    this.minGapMinutes = 45,
    this.days = 7,
    this.expiryMinutes = 60,
    this.fixedExpiryMinutes = 180,
    this.recallMinutes = 15,
  });

  const EmaConfig.disabled() : this(enabled: false);

  /// Avisos fijos de cada día, en minutos desde medianoche. Si dos coinciden
  /// a la misma hora, se queda el primero de la lista (sueño, comida,
  /// ejercicio, último).
  Map<int, FixedPromptKind> get fixedPrompts {
    final fixed = <int, FixedPromptKind>{firstMinute: FixedPromptKind.sleep};
    for (final minute in mealMinutes) {
      if (minute > firstMinute) fixed.putIfAbsent(minute, () => FixedPromptKind.meal);
    }
    if (exerciseMinute > firstMinute) fixed.putIfAbsent(exerciseMinute, () => FixedPromptKind.exercise);
    if (lastMinute > firstMinute) fixed.putIfAbsent(lastMinute, () => FixedPromptKind.last);
    return fixed;
  }

  /// Avisos aleatorios por día: el total menos los fijos.
  int get randomPerDay => (totalPerDay - fixedPrompts.length).clamp(0, 30);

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

  EmaConfig copyWith({
    bool? enabled,
    int? totalPerDay,
    int? firstMinute,
    int? lastMinute,
    List<int>? mealMinutes,
    int? exerciseMinute,
    bool? unlockDetection,
    int? morningWatchMinute,
    int? minGapMinutes,
    int? days,
    int? expiryMinutes,
    int? fixedExpiryMinutes,
    int? recallMinutes,
  }) => EmaConfig(
    enabled: enabled ?? this.enabled,
    totalPerDay: totalPerDay ?? this.totalPerDay,
    firstMinute: firstMinute ?? this.firstMinute,
    lastMinute: lastMinute ?? this.lastMinute,
    mealMinutes: mealMinutes ?? this.mealMinutes,
    exerciseMinute: exerciseMinute ?? this.exerciseMinute,
    unlockDetection: unlockDetection ?? this.unlockDetection,
    morningWatchMinute: morningWatchMinute ?? this.morningWatchMinute,
    minGapMinutes: minGapMinutes ?? this.minGapMinutes,
    days: days ?? this.days,
    expiryMinutes: expiryMinutes ?? this.expiryMinutes,
    fixedExpiryMinutes: fixedExpiryMinutes ?? this.fixedExpiryMinutes,
    recallMinutes: recallMinutes ?? this.recallMinutes,
  );

  /// Problemas que impiden guardar la configuración (vacío si es válida).
  List<String> validate() => [
    if (lastMinute <= firstMinute) 'El último aviso debe ser posterior al primero.',
    if (morningWatchMinute >= firstMinute) 'La vigilancia del desbloqueo debe empezar antes del primer aviso.',
    if (totalPerDay < fixedPrompts.length)
      'Hay ${fixedPrompts.length} avisos a hora fija: el total por día no puede ser menor.',
    for (final m in [...mealMinutes, exerciseMinute])
      if (m <= firstMinute || m > lastMinute)
        'El aviso de las ${formatClock(m)} queda fuera de la franja ${formatClock(firstMinute)}-${formatClock(lastMinute)}.',
  ];

  /// Versión de lo guardado: la 1 no la escribía y tenía 30 minutos para
  /// contestar por defecto; la 2 tenía el calendario anterior a la revisión
  /// del 06/11/2026 (comidas 13:00 y 21:00, ejercicio 20:00, último aviso
  /// 23:00, 120 min para contestar y 30 de recuerdo).
  static const int settingsVersion = 3;

  /// Valores por defecto de la versión 2: un teléfono que los tenga guardados
  /// sin cambiar pasa a los de ahora; lo que eligió el equipo se respeta.
  static const _v2Defaults = (
    lastMinute: 23 * 60,
    mealMinutes: [13 * 60, 21 * 60],
    exerciseMinute: 20 * 60,
    expiryMinutes: 120,
    recallMinutes: 30,
  );

  Map<String, dynamic> toMap() => {
    'version': settingsVersion,
    'enabled': enabled,
    'totalPerDay': totalPerDay,
    'firstMinute': firstMinute,
    'lastMinute': lastMinute,
    'mealMinutes': mealMinutes,
    'exerciseMinute': exerciseMinute,
    'unlockDetection': unlockDetection,
    'morningWatchMinute': morningWatchMinute,
    'minGapMinutes': minGapMinutes,
    'days': days,
    'expiryMinutes': expiryMinutes,
    'fixedExpiryMinutes': fixedExpiryMinutes,
    'recallMinutes': recallMinutes,
  };

  factory EmaConfig.fromMap(Map<String, dynamic>? map) {
    const d = EmaConfig();
    if (map == null) return d;
    int read(String key, int fallback) => (map[key] as num?)?.toInt() ?? fallback;
    // Guardado por una versión con 30 minutos por defecto: pasa a los de ahora.
    final version = read('version', 1);
    var expiry = read('expiryMinutes', d.expiryMinutes);
    if (version < 2 && expiry == 30) expiry = d.expiryMinutes;
    var last = read('lastMinute', d.lastMinute);
    var exercise = read('exerciseMinute', d.exerciseMinute);
    var recall = read('recallMinutes', d.recallMinutes);
    var meals = map['mealMinutes'] is List
        ? [for (final m in map['mealMinutes'] as List) (m as num).toInt()]
        : d.mealMinutes;
    if (version < 3) {
      const old = _v2Defaults;
      if (last == old.lastMinute) last = d.lastMinute;
      if (exercise == old.exerciseMinute) exercise = d.exerciseMinute;
      if (expiry == old.expiryMinutes) expiry = d.expiryMinutes;
      if (recall == old.recallMinutes) recall = d.recallMinutes;
      if (meals.length == 2 && meals[0] == old.mealMinutes[0] && meals[1] == old.mealMinutes[1]) {
        meals = d.mealMinutes;
      }
    }
    return EmaConfig(
      enabled: map['enabled'] as bool? ?? d.enabled,
      totalPerDay: read('totalPerDay', d.totalPerDay),
      firstMinute: read('firstMinute', d.firstMinute),
      lastMinute: last,
      mealMinutes: meals,
      exerciseMinute: exercise,
      unlockDetection: map['unlockDetection'] as bool? ?? d.unlockDetection,
      morningWatchMinute: read('morningWatchMinute', d.morningWatchMinute),
      minGapMinutes: read('minGapMinutes', d.minGapMinutes),
      days: read('days', d.days),
      expiryMinutes: expiry,
      fixedExpiryMinutes: read('fixedExpiryMinutes', d.fixedExpiryMinutes),
      recallMinutes: recall,
    );
  }

  /// Configuración guardada en el teléfono, o la de por defecto.
  static Future<EmaConfig> load() async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString(_prefsKey);
      if (raw != null) return EmaConfig.fromMap(Map<String, dynamic>.from(jsonDecode(raw) as Map));
    } catch (_) {}
    return const EmaConfig();
  }

  Future<void> save() async => (await SharedPreferences.getInstance()).setString(_prefsKey, jsonEncode(toMap()));

  static const String _prefsKey = 'ema_settings';
}

/// Tipo de cada aviso a hora fija.
enum FixedPromptKind { sleep, meal, exercise, last }
