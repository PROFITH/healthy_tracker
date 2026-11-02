// lib/features/cooper/cooper_repository.dart

import 'dart:convert';

import '../../core/database/database_helper.dart';
import 'heart_rate_monitor.dart';

/// Resultado de una prueba de Cooper (tabla `cooper_tests`).
class CooperResult {
  final String participantId;

  /// Hora del «ya» y del final (a los 12 min o cuando se detuvo).
  final DateTime start;
  final DateTime end;

  /// true si llegó a los 12 min.
  final bool completed;
  final int lapMeters;
  final int laps;
  final double extraMeters;
  final int? rpe;

  /// Código de `cooper_incident`: 0 sin incidencias, 1 fatiga, 2 dolor o
  /// molestia, 3 no completado.
  final int incident;
  final String notes;

  /// Pulsómetro usado (vacío sin pulsómetro) y medidas recibidas, desde la
  /// cuenta atrás hasta el final de la recuperación.
  final String hrDevice;
  final List<HeartRateSample> hr;

  const CooperResult({
    required this.participantId,
    required this.start,
    required this.end,
    required this.completed,
    required this.lapMeters,
    required this.laps,
    required this.extraMeters,
    this.rpe,
    this.incident = 0,
    this.notes = '',
    this.hrDevice = '',
    this.hr = const [],
  });

  double get distanceMeters => laps * lapMeters + extraMeters;

  /// VO2máx estimado con la fórmula de Cooper (1968), en ml/kg/min.
  double get vo2max => (distanceMeters - 504.9) / 44.73;

  Iterable<HeartRateSample> get _during => hr.where((s) => !s.time.isBefore(start) && !s.time.isAfter(end));

  int? get hrMean {
    final values = _during.map((s) => s.bpm).toList();
    if (values.isEmpty) return null;
    return (values.reduce((a, b) => a + b) / values.length).round();
  }

  int? get hrMax {
    final values = _during.map((s) => s.bpm);
    if (values.isEmpty) return null;
    return values.reduce((a, b) => a > b ? a : b);
  }

  /// Media de los últimos 10 s de la prueba.
  int? get hrEnd {
    final from = end.subtract(const Duration(seconds: 10));
    final values = _during.where((s) => !s.time.isBefore(from)).map((s) => s.bpm).toList();
    if (values.isEmpty) return null;
    return (values.reduce((a, b) => a + b) / values.length).round();
  }

  /// Serie para `cooper_hr_json`: [segundos desde el «ya» (con décimas),
  /// lpm, RR en ms]. Las medidas de la cuenta atrás tienen segundos
  /// negativos.
  String get hrJson => jsonEncode([
        for (final s in hr)
          [
            (s.time.difference(start).inMilliseconds / 100).round() / 10,
            s.bpm,
            s.rrMs,
          ],
      ]);

  Map<String, Object?> toRow() => {
        'participant_id': participantId,
        'start_time': start.toIso8601String(),
        'end_time': end.toIso8601String(),
        'status': completed ? 'done' : 'stopped',
        'lap_m': lapMeters,
        'laps': laps,
        'extra_m': extraMeters,
        'distance_m': distanceMeters,
        'rpe': rpe,
        'incident': incident,
        'notes': notes,
        'hr_device': hrDevice,
        'hr_mean': hrMean,
        'hr_max': hrMax,
        'hr_end': hrEnd,
        'hr_json': hrJson,
        'is_synced': 0,
      };
}

/// Guarda las pruebas de Cooper (tabla `cooper_tests`).
class CooperRepository {
  Future<int> insert(CooperResult result) async {
    final db = await DatabaseHelper.instance.database;
    return db.insert('cooper_tests', result.toRow());
  }

  /// Pruebas guardadas del participante, la más reciente primero.
  Future<List<Map<String, Object?>>> all(String participantId) async {
    final db = await DatabaseHelper.instance.database;
    return db.query('cooper_tests', where: 'participant_id = ?', whereArgs: [participantId], orderBy: 'start_time DESC');
  }
}
