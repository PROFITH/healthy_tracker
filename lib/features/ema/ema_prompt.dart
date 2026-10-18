// lib/features/ema/ema_prompt.dart

/// Respuestas posibles a "¿Qué estás haciendo ahora mismo?".
/// `redcapCode` es el valor del campo `ema_activity` en REDCap.
enum EmaActivity {
  lying('Tumbado', '1'),
  sitting('Sentado', '2'),
  standing('De pie', '3'),
  walking('Caminando', '4'),
  running('Corriendo', '5'),
  cycling('En bicicleta', '6'),
  stairs('Subiendo o bajando escaleras', '7'),
  other('Otra cosa', '8');

  final String label;
  final String redcapCode;
  const EmaActivity(this.label, this.redcapCode);

  static EmaActivity? fromName(String? name) {
    for (final activity in values) {
      if (activity.name == name) return activity;
    }
    return null;
  }
}

enum EmaStatus { scheduled, answered, expired }

class EmaPrompt {
  final int? id;
  final String participantId;
  final DateTime scheduledTime;
  final DateTime expiresTime;
  final DateTime? openedTime;
  final DateTime? answeredTime;
  final EmaStatus status;
  final EmaActivity? activity;
  final int? borg;
  final bool isSynced;

  const EmaPrompt({
    this.id,
    required this.participantId,
    required this.scheduledTime,
    required this.expiresTime,
    this.openedTime,
    this.answeredTime,
    this.status = EmaStatus.scheduled,
    this.activity,
    this.borg,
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
        'scheduled_time': scheduledTime.toIso8601String(),
        'expires_time': expiresTime.toIso8601String(),
        'opened_time': openedTime?.toIso8601String(),
        'answered_time': answeredTime?.toIso8601String(),
        'status': status.name,
        'activity': activity?.name,
        'borg': borg,
        'is_synced': isSynced ? 1 : 0,
      };

  factory EmaPrompt.fromRow(Map<String, dynamic> row) {
    DateTime? parse(Object? value) =>
        value == null ? null : DateTime.tryParse(value.toString());

    return EmaPrompt(
      id: row['id'] as int?,
      participantId: row['participant_id'].toString(),
      scheduledTime: DateTime.parse(row['scheduled_time'].toString()),
      expiresTime: DateTime.parse(row['expires_time'].toString()),
      openedTime: parse(row['opened_time']),
      answeredTime: parse(row['answered_time']),
      status: EmaStatus.values.firstWhere(
        (s) => s.name == row['status'],
        orElse: () => EmaStatus.scheduled,
      ),
      activity: EmaActivity.fromName(row['activity']?.toString()),
      borg: row['borg'] as int?,
      isSynced: row['is_synced'] == 1,
    );
  }
}
