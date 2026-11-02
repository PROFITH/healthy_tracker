// lib/features/bed_calibration/bed_calibration_repository.dart

import '../../core/database/database_helper.dart';
import 'bed_calibration_config.dart';

/// Cómo terminó una fase de la prueba de la cama. [code] va a REDCap
/// (`bedcal_status`).
enum BedPhaseStatus {
  done('done'),
  skipped('skipped'),
  cancelled('cancelled');

  final String code;
  const BedPhaseStatus(this.code);
}

/// Una fase de la prueba de la cama ya terminada.
class BedPhaseRecord {
  final String participantId;

  /// Agrupa las fases de una misma prueba: la hora a la que empezó.
  final DateTime run;
  final BedPhase phase;
  final DateTime start;
  final DateTime end;
  final BedPhaseStatus status;

  const BedPhaseRecord({
    required this.participantId,
    required this.run,
    required this.phase,
    required this.start,
    required this.end,
    required this.status,
  });

  Map<String, Object?> toRow() => {
        'participant_id': participantId,
        'run_start': run.toIso8601String(),
        'phase': phase.code,
        'start_time': start.toIso8601String(),
        'end_time': end.toIso8601String(),
        'status': status.code,
        'is_synced': 0,
      };
}

/// Guarda las fases de la prueba de la cama (tabla `bed_calibrations`).
class BedCalibrationRepository {
  Future<int> insert(BedPhaseRecord record) async {
    final db = await DatabaseHelper.instance.database;
    return db.insert('bed_calibrations', record.toRow());
  }

  /// Hora en que terminó la última prueba completa (con la cama vacía y
  /// tumbado hechos), o null si no hay ninguna.
  Future<DateTime?> lastCompleted(String participantId) async {
    final db = await DatabaseHelper.instance.database;
    final rows = await db.rawQuery(
      '''
      SELECT run_start, MAX(end_time) AS ended FROM bed_calibrations
      WHERE participant_id = ? AND status = 'done'
      GROUP BY run_start
      HAVING SUM(phase = 'vacia') > 0 AND SUM(phase LIKE 'tumbado%') > 0
      ORDER BY ended DESC LIMIT 1
      ''',
      [participantId],
    );
    if (rows.isEmpty) return null;
    return DateTime.tryParse(rows.first['ended']?.toString() ?? '');
  }
}
