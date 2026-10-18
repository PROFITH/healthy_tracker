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

  Future<int> countForParticipant(String participantId) async {
    final db = await _db;
    final result = await db.rawQuery(
      'SELECT COUNT(*) AS n FROM ema_prompts WHERE participant_id = ?',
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

  /// Aviso que se puede contestar ahora mismo, si lo hay.
  Future<EmaPrompt?> openPrompt(String participantId, DateTime now) async {
    final db = await _db;
    final iso = now.toIso8601String();
    final rows = await db.query(
      'ema_prompts',
      where: "participant_id = ? AND status = 'scheduled' "
          'AND scheduled_time <= ? AND expires_time > ?',
      whereArgs: [participantId, iso, iso],
      orderBy: 'scheduled_time DESC',
      limit: 1,
    );
    return rows.isEmpty ? null : EmaPrompt.fromRow(rows.first);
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

  /// Guarda la respuesta solo si el aviso sigue abierto. Devuelve si se guardó.
  Future<bool> answer(int id, EmaActivity activity, int? borg, DateTime when) async {
    final db = await _db;
    final iso = when.toIso8601String();
    final updated = await db.update(
      'ema_prompts',
      {
        'status': EmaStatus.answered.name,
        'activity': activity.name,
        'borg': borg,
        'answered_time': iso,
      },
      where: "id = ? AND status = 'scheduled' AND scheduled_time <= ? AND expires_time > ?",
      whereArgs: [id, iso, iso],
    );
    return updated == 1;
  }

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

  /// Avisos cerrados (contestados o caducados) que faltan por enviar a REDCap.
  Future<List<EmaPrompt>> pendingSync() async {
    final db = await _db;
    final rows = await db.query(
      'ema_prompts',
      where: "is_synced = 0 AND status != 'scheduled'",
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
