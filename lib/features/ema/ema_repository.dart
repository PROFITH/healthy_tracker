// lib/features/ema/ema_repository.dart

import 'package:sqflite/sqflite.dart';

import '../../core/database/database_helper.dart';
import 'ema_prompt.dart';

/// Acceso a la tabla `ema_prompts`.
///
/// Las horas se guardan en hora local del teléfono (ISO-8601 sin zona), igual
/// que el resto de registros de la app.
class EmaRepository {
  EmaRepository({DatabaseHelper? helper}) : _helper = helper ?? DatabaseHelper.instance;

  final DatabaseHelper _helper;

  Future<Database> get _db => _helper.database;

  static const _openWhere =
      "status = 'scheduled' AND scheduled_time <= ? AND expires_time > ?";

  Future<int> countForParticipant(String participantId) async {
    final db = await _db;
    final result = await db.rawQuery(
      "SELECT COUNT(*) AS n FROM ema_prompts WHERE participant_id = ? AND kind != 'test'",
      [participantId],
    );
    return Sqflite.firstIntValue(result) ?? 0;
  }

  Future<List<EmaPrompt>> insertAll(List<EmaPrompt> prompts) async {
    final db = await _db;
    final inserted = <EmaPrompt>[];
    await db.transaction((txn) async {
      for (final prompt in prompts) {
        final id = await txn.insert('ema_prompts', prompt.toRow());
        inserted.add(EmaPrompt.fromRow({...prompt.toRow(), 'id': id}));
      }
    });
    return inserted;
  }

  Future<EmaPrompt?> getById(int id) async {
    final db = await _db;
    final rows = await db.query('ema_prompts', where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : EmaPrompt.fromRow(rows.first);
  }

  /// Avisos todavía pendientes cuya hora no ha llegado, en orden.
  Future<List<EmaPrompt>> upcoming(String participantId, DateTime now, {int? limit}) async {
    final db = await _db;
    final rows = await db.query(
      'ema_prompts',
      where: "participant_id = ? AND status = 'scheduled' AND scheduled_time > ?",
      whereArgs: [participantId, now.toIso8601String()],
      orderBy: 'scheduled_time',
      limit: limit,
    );
    return rows.map(EmaPrompt.fromRow).toList();
  }

  /// Avisos que se pueden contestar ahora mismo, el más reciente primero.
  Future<List<EmaPrompt>> openPrompts(String participantId, DateTime now) async {
    final db = await _db;
    final iso = now.toIso8601String();
    final rows = await db.query(
      'ema_prompts',
      where: 'participant_id = ? AND $_openWhere',
      whereArgs: [participantId, iso, iso],
      orderBy: 'scheduled_time DESC',
    );
    return rows.map(EmaPrompt.fromRow).toList();
  }

  /// Aviso abierto de un tipo, si lo hay (por ejemplo, el de sueño de hoy).
  Future<EmaPrompt?> openPromptOfKind(String participantId, EmaKind kind, DateTime now) async {
    for (final prompt in await openPrompts(participantId, now)) {
      if (prompt.kind == kind) return prompt;
    }
    return null;
  }

  Future<void> markOpened(int id, DateTime when) async {
    final db = await _db;
    await db.update(
      'ema_prompts',
      {'opened_time': when.toIso8601String()},
      where: 'id = ? AND opened_time IS NULL',
      whereArgs: [id],
    );
  }

  Future<bool> _close(int id, DateTime when, Map<String, Object?> values) async {
    final db = await _db;
    final iso = when.toIso8601String();
    final updated = await db.update(
      'ema_prompts',
      {
        ...values,
        'status': EmaStatus.answered.name,
        'answered_time': iso,
      },
      where: 'id = ? AND $_openWhere',
      whereArgs: [id, iso, iso],
    );
    if (updated == 1) {
      // Si se contestó sin abrir el aviso (desde el formulario), cuenta como abierto ahora.
      await markOpened(id, when);
    }
    return updated == 1;
  }

  /// Aviso de sueño o de comida completado al guardar su formulario.
  Future<bool> complete(int id, DateTime when) => _close(id, when, {});

  /// Al guardar un formulario de sueño o comida: cierra el aviso con el que
  /// se abrió ([promptId]) o, si se rellenó desde la pantalla principal, el
  /// aviso de ese tipo que siga abierto.
  Future<bool> completeForForm(String participantId, EmaKind kind, DateTime when, {int? promptId}) async =>
      await closeForForm(participantId, kind, when, promptId: promptId) != null;

  /// Como [completeForForm], pero devuelve el id del aviso cerrado (para
  /// quitar su notificación), o null si no había ninguno abierto.
  Future<int?> closeForForm(String participantId, EmaKind kind, DateTime when, {int? promptId}) async {
    if (promptId != null && await complete(promptId, when)) return promptId;
    final open = await openPromptOfKind(participantId, kind, when);
    if (open != null && await complete(open.id!, when)) return open.id;
    return null;
  }

  /// Guarda la respuesta de un aviso aleatorio si sigue abierto.
  Future<bool> answerRandom(int id, EmaRandomAnswer answer, DateTime when) => _close(id, when, {
        'recall_start': answer.start.toIso8601String(),
        'recall_end': answer.end.toIso8601String(),
        'activity_code': answer.activityCode,
        'activity_description': answer.activityDescription,
        'activity_mets': answer.activityMets,
        'context': answer.context.name,
        'ongoing': answer.ongoing ? 1 : 0,
      });

  /// Guarda si el participante hizo ejercicio hoy. Las sesiones de ejercicio
  /// van a `generic_activity_logs`.
  Future<bool> answerExercise(int id, bool done, DateTime when, {bool? nonWearToday, int? shoesWorn}) =>
      _close(id, when, {
        'exercise_done': done ? 1 : 0,
        'nonwear_today': nonWearToday == null ? null : (nonWearToday ? 1 : 0),
        'shoes_worn': shoesWorn,
      });

  /// Marca como caducados los avisos sin respuesta cuyo plazo ya pasó.
  Future<int> expireOverdue(DateTime now) async {
    final db = await _db;
    return db.update(
      'ema_prompts',
      {'status': EmaStatus.expired.name},
      where: "status = 'scheduled' AND expires_time <= ?",
      whereArgs: [now.toIso8601String()],
    );
  }

  /// Avisos de hoy que ya han llegado y cuántos de ellos están contestados
  /// (sin contar las pruebas), para el progreso de la pantalla principal.
  Future<({int fired, int answered})> todayProgress(String participantId, DateTime now) async {
    final db = await _db;
    final dayStart = DateTime(now.year, now.month, now.day);
    final rows = await db.rawQuery(
      "SELECT COUNT(*) AS fired, SUM(CASE WHEN status = 'answered' THEN 1 ELSE 0 END) AS answered "
      "FROM ema_prompts WHERE participant_id = ? AND kind != 'test' AND scheduled_time >= ? AND scheduled_time <= ?",
      [participantId, dayStart.toIso8601String(), now.toIso8601String()],
    );
    final row = rows.first;
    return (fired: (row['fired'] as num?)?.toInt() ?? 0, answered: (row['answered'] as num?)?.toInt() ?? 0);
  }

  /// Día del primer aviso del participante (sin contar las pruebas), o null.
  Future<DateTime?> firstScheduledDay(String participantId) async {
    final db = await _db;
    final rows = await db.query(
      'ema_prompts',
      columns: ['MIN(scheduled_time) AS first'],
      where: "participant_id = ? AND kind != 'test'",
      whereArgs: [participantId],
    );
    final first = rows.isEmpty ? null : rows.first['first'] as String?;
    if (first == null) return null;
    final t = DateTime.parse(first);
    return DateTime(t.year, t.month, t.day);
  }

  /// El aviso [id] saltó en [fired] (antes de su hora, al desbloquear el
  /// móvil): mueve su hora y su caducidad, que conserva la misma duración.
  /// También si ya caducó o se contestó, para que REDCap reciba la hora real.
  Future<void> moveFired(int id, DateTime fired) async {
    final prompt = await getById(id);
    if (prompt == null) return;
    final window = prompt.expiresTime.difference(prompt.scheduledTime);
    final db = await _db;
    await db.update(
      'ema_prompts',
      {
        'scheduled_time': fired.toIso8601String(),
        'expires_time': fired.add(window).toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// Borra los avisos que aún no han saltado (para rehacer el calendario).
  /// Devuelve sus ids, para cancelar sus notificaciones.
  Future<List<int>> deleteUpcoming(String participantId, DateTime now) async {
    final upcomingPrompts = await upcoming(participantId, now);
    final ids = [for (final p in upcomingPrompts) p.id!];
    if (ids.isEmpty) return ids;
    final db = await _db;
    final placeholders = List.filled(ids.length, '?').join(',');
    await db.rawDelete('DELETE FROM ema_prompts WHERE id IN ($placeholders)', ids);
    return ids;
  }

  /// Avisos cerrados (contestados o caducados) que faltan por enviar a REDCap.
  /// Los de prueba no se envían, y los exportados a un archivo los envía
  /// lab_protocol_timer.
  Future<List<EmaPrompt>> pendingSync() => forExport();

  /// Avisos cerrados que no han llegado a REDCap desde el móvil: los que aún
  /// no han salido en un archivo o, con [includeExported], también esos.
  Future<List<EmaPrompt>> forExport({bool includeExported = false}) async {
    final db = await _db;
    final rows = await db.query(
      'ema_prompts',
      where: "is_synced = 0 AND status != 'scheduled' AND kind != 'test'"
          "${includeExported ? '' : ' AND exported_at IS NULL'}",
      orderBy: 'scheduled_time',
    );
    return rows.map(EmaPrompt.fromRow).toList();
  }

  Future<void> markSynced(List<int> ids) async {
    if (ids.isEmpty) return;
    final db = await _db;
    final placeholders = List.filled(ids.length, '?').join(',');
    await db.rawUpdate(
      'UPDATE ema_prompts SET is_synced = 1 WHERE id IN ($placeholders)',
      ids,
    );
  }
}
