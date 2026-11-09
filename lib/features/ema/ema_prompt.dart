// lib/features/ema/ema_prompt.dart

/// Tipos de aviso. `redcapCode` es el valor del campo `ema_type` en REDCap.
enum EmaKind {
  /// Primer aviso del día: abre el registro de sueño.
  sleep('1', 'Registro de sueño'),

  /// Aviso de la tarde: abre el registro de comida.
  meal('2', 'Registro de comida'),

  /// Aviso de la noche, el cierre del día: ¿has hecho ejercicio hoy? ¿te has
  /// quitado algún dispositivo?
  exercise('3', 'Cierre del día'),

  /// Aviso al azar: qué estabas haciendo justo antes.
  random('4', 'Aviso rápido'),

  /// Aviso de prueba lanzado desde «Comprobar avisos». No se envía a REDCap.
  test('9', 'Aviso de prueba');

  final String redcapCode;
  final String label;
  const EmaKind(this.redcapCode, this.label);

  static EmaKind fromName(String? name) {
    for (final kind in values) {
      if (kind.name == name) return kind;
    }
    // Avisos creados por versiones anteriores de la app.
    return EmaKind.random;
  }

  /// Los avisos aleatorios y los de prueba se contestan con la misma pantalla.
  bool get isRandomLike => this == EmaKind.random || this == EmaKind.test;
}

/// Contexto de la actividad en los avisos aleatorios. `redcapCode` es el valor
/// del campo `ema_context`.
enum EmaContext {
  work('1', 'Trabajar'),
  study('2', 'Estudiar'),
  leisure('3', 'Ocio'),
  commute('4', 'Desplazarme'),
  eating('5', 'Comer'),
  hygiene('6', 'Higiene o cuidado personal'),
  housework('7', 'Tareas de casa'),
  exercise('8', 'Ejercicio o deporte'),
  rest('9', 'Descansar'),
  other('10', 'Otro');

  final String redcapCode;
  final String label;
  const EmaContext(this.redcapCode, this.label);

  static EmaContext? fromName(String? name) {
    for (final context in values) {
      if (context.name == name) return context;
    }
    return null;
  }
}

enum EmaStatus { scheduled, answered, expired }

/// Respuesta a un aviso aleatorio: qué hacía el participante, entre qué horas
/// y en qué contexto.
class EmaRandomAnswer {
  final DateTime start;
  final DateTime end;
  final String activityCode;
  final String activityDescription;
  final double? activityMets;
  final EmaContext context;

  /// «Todavía la sigo haciendo»: el fin es cuando contestó.
  final bool ongoing;

  const EmaRandomAnswer({
    required this.start,
    required this.end,
    required this.activityCode,
    required this.activityDescription,
    required this.activityMets,
    required this.context,
    this.ongoing = false,
  });
}

class EmaPrompt {
  final int? id;
  final String participantId;
  final EmaKind kind;
  final DateTime scheduledTime;
  final DateTime expiresTime;
  final DateTime? openedTime;
  final DateTime? answeredTime;
  final EmaStatus status;
  final DateTime? recallStart;
  final DateTime? recallEnd;
  final String? activityCode;
  final String? activityDescription;
  final double? activityMets;
  final EmaContext? context;

  /// Solo en los avisos de ejercicio: si contestó que hizo ejercicio.
  final bool? exerciseDone;

  /// Solo en el cierre del día: si se quitó algún dispositivo ese día.
  final bool? nonWearToday;

  /// Solo en el cierre del día, si tiene zapatillas con sensor: 1 casi todo
  /// el día, 2 solo un rato, 3 no las llevó.
  final int? shoesWorn;

  /// Solo en los aleatorios: la actividad seguía cuando contestó.
  final bool? ongoing;
  final bool isSynced;

  const EmaPrompt({
    this.id,
    required this.participantId,
    this.kind = EmaKind.random,
    required this.scheduledTime,
    required this.expiresTime,
    this.openedTime,
    this.answeredTime,
    this.status = EmaStatus.scheduled,
    this.recallStart,
    this.recallEnd,
    this.activityCode,
    this.activityDescription,
    this.activityMets,
    this.context,
    this.exerciseDone,
    this.nonWearToday,
    this.shoesWorn,
    this.ongoing,
    this.isSynced = false,
  });

  /// El aviso se puede contestar entre la hora programada y su caducidad.
  bool isOpenAt(DateTime now) =>
      status == EmaStatus.scheduled &&
      !now.isBefore(scheduledTime) &&
      now.isBefore(expiresTime);

  Map<String, dynamic> toRow() => {
        if (id != null) 'id': id,
        'participant_id': participantId,
        'kind': kind.name,
        'scheduled_time': scheduledTime.toIso8601String(),
        'expires_time': expiresTime.toIso8601String(),
        'opened_time': openedTime?.toIso8601String(),
        'answered_time': answeredTime?.toIso8601String(),
        'status': status.name,
        'recall_start': recallStart?.toIso8601String(),
        'recall_end': recallEnd?.toIso8601String(),
        'activity_code': activityCode,
        'activity_description': activityDescription,
        'activity_mets': activityMets,
        'context': context?.name,
        'exercise_done': exerciseDone == null ? null : (exerciseDone! ? 1 : 0),
        'nonwear_today': nonWearToday == null ? null : (nonWearToday! ? 1 : 0),
        'shoes_worn': shoesWorn,
        'ongoing': ongoing == null ? null : (ongoing! ? 1 : 0),
        'is_synced': isSynced ? 1 : 0,
      };

  factory EmaPrompt.fromRow(Map<String, dynamic> row) {
    DateTime? parse(Object? value) =>
        value == null ? null : DateTime.tryParse(value.toString());

    final exercise = row['exercise_done'];
    return EmaPrompt(
      id: row['id'] as int?,
      participantId: row['participant_id'].toString(),
      kind: EmaKind.fromName(row['kind']?.toString()),
      scheduledTime: DateTime.parse(row['scheduled_time'].toString()),
      expiresTime: DateTime.parse(row['expires_time'].toString()),
      openedTime: parse(row['opened_time']),
      answeredTime: parse(row['answered_time']),
      status: EmaStatus.values.firstWhere(
        (s) => s.name == row['status'],
        orElse: () => EmaStatus.scheduled,
      ),
      recallStart: parse(row['recall_start']),
      recallEnd: parse(row['recall_end']),
      activityCode: row['activity_code']?.toString(),
      activityDescription: row['activity_description']?.toString(),
      activityMets: (row['activity_mets'] as num?)?.toDouble(),
      context: EmaContext.fromName(row['context']?.toString()),
      exerciseDone: exercise == null ? null : exercise == 1,
      nonWearToday: row['nonwear_today'] == null ? null : row['nonwear_today'] == 1,
      shoesWorn: (row['shoes_worn'] as num?)?.toInt(),
      ongoing: row['ongoing'] == null ? null : row['ongoing'] == 1,
      isSynced: row['is_synced'] == 1,
    );
  }
}
