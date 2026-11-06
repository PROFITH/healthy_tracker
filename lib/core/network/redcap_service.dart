// lib/core/network/redcap_service.dart

import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:sqflite/sqflite.dart';
import '../database/database_helper.dart';
import '../../features/ema/ema_prompt.dart';
import '../../features/ema/ema_repository.dart';
import '../../features/ema/morning_watcher.dart';
import '../../features/onboarding/models/participant_config.dart';
import 'redcap_client.dart';
import 'redcap_settings.dart';

/// Envíos a REDCap. La dirección, el token y los eventos se leen de
/// [RedcapSettings] en cada llamada; sin token no se llama a la red y los
/// registros se quedan en el móvil con `is_synced = 0`.
class RedCapService {
  /// Para las pruebas: cliente HTTP simulado (`package:http/testing.dart`).
  @visibleForTesting
  static http.Client? client;

  static RedcapSettings get _settings => RedcapSettings.instance;

  /// Por qué falló la última llamada a REDCap; null si no falló ninguna desde
  /// que empezó la sincronización o la descarga de la configuración.
  static RedcapCheckError? lastError;

  /// Campos de los registros que un proyecto con un diccionario anterior
  /// puede no tener: si REDCap los rechaza, el envío se repite sin ellos.
  @visibleForTesting
  static const optionalFields = ['sleep_devices_on', 'sleep_devices_missing'];

  static Future<http.Response> _post(Map<String, String> body, Duration timeout) async {
    final uri = Uri.parse(_settings.url);
    final httpClient = client ?? newRedcapClient();
    try {
      return _checked(await httpClient.post(uri, body: {'token': _settings.token, ...body}).timeout(timeout));
    } catch (e) {
      lastError = RedcapSettings.networkError(e, uri);
      rethrow;
    } finally {
      if (client == null) httpClient.close();
    }
  }

  static Future<http.Response> _send(http.MultipartRequest request, Duration timeout) async {
    final httpClient = client ?? newRedcapClient();
    try {
      return _checked(await http.Response.fromStream(await httpClient.send(request).timeout(timeout)));
    } catch (e) {
      lastError = RedcapSettings.networkError(e, request.url);
      rethrow;
    } finally {
      if (client == null) httpClient.close();
    }
  }

  static http.Response _checked(http.Response response) {
    if (response.statusCode != 200) lastError = RedcapSettings.httpError(response.statusCode, response.body);
    return response;
  }

  /// `redcap_event_name` de las filas que se envían (nada en un proyecto
  /// clásico).
  static Map<String, String> _eventField() =>
      _settings.recordsEvent.isEmpty ? const {} : {'redcap_event_name': _settings.recordsEvent};

  /// Marca como enviados solo los registros que iban en el envío. Uno que se
  /// guardó mientras tanto (por ejemplo, durante la subida de un vídeo)
  /// sigue con `is_synced = 0` y va en la siguiente sincronización.
  static Future<void> _markSynced(Database db, String table, List<Map<String, Object?>> logs) async {
    final ids = [for (final log in logs) log['id'] as int];
    // Por tandas: SQLite limita el número de parámetros de una consulta.
    for (var start = 0; start < ids.length; start += 500) {
      final chunk = ids.sublist(start, start + 500 > ids.length ? ids.length : start + 500);
      await db.update(
        table,
        {'is_synced': 1},
        where: 'id IN (${List.filled(chunk.length, '?').join(', ')})',
        whereArgs: chunk,
      );
    }
  }

  /// Registros que ⟳ envía: sin enviar y sin exportar a un archivo (los
  /// exportados los envía lab_protocol_timer desde el ordenador).
  static const pendingWhere = 'is_synced = 0 AND exported_at IS NULL';

  /// Registros guardados en el móvil que aún no se han enviado, con las
  /// mismas claves que [syncAllData].
  static Future<Map<String, int>> pendingCounts({EmaRepository? repository}) async {
    final db = await DatabaseHelper.instance.database;
    Future<int> count(String table) async =>
        Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM $table WHERE $pendingWhere')) ?? 0;
    return {
      'non_wear': await count('non_wear_logs'),
      'generic': await count('generic_activity_logs'),
      'sleeping': await count('sleeping_logs'),
      'eating': await count('eating_logs'),
      'ema': (await (repository ?? EmaRepository()).pendingSync()).length,
      'bed': await count('bed_calibrations'),
      'cooper': await count('cooper_tests'),
    };
  }

  /// Formatea fechas a 'YYYY-MM-DD HH:MM:SS' para validación datetime_ymd de REDCap
  static String _formatDateTimeForRedCap(String? isoString) {
    if (isoString == null || isoString.isEmpty) return '';
    try {
      final dt = DateTime.parse(isoString);
      final y = dt.year.toString().padLeft(4, '0');
      final m = dt.month.toString().padLeft(2, '0');
      final d = dt.day.toString().padLeft(2, '0');
      final h = dt.hour.toString().padLeft(2, '0');
      final min = dt.minute.toString().padLeft(2, '0');
      final s = dt.second.toString().padLeft(2, '0');
      return '$y-$m-$d $h:$min:$s';
    } catch (_) {
      return isoString.replaceAll('T', ' ').split('.').first;
    }
  }

  /// 1. ONBOARDING: Descarga la configuración inicial desde el evento del Día 0
  static Future<ParticipantConfig?> fetchParticipantConfig(String recordId) async {
    if (!_settings.hasToken) return null;
    lastError = null;
    try {
      final response = await _post({
        'content': 'record',
        'format': 'json',
        'type': 'flat',
        'records[0]': recordId,
        if (_settings.configEvent.isNotEmpty) 'events[0]': _settings.configEvent,
        'returnFormat': 'json',
      }, const Duration(seconds: 30));

      debugPrint('REDCap Onboarding Status [${response.statusCode}]');

      if (response.statusCode == 200) {
        final List<dynamic> data = jsonDecode(response.body);
        if (data.isNotEmpty) {
          final mainRecord = data.firstWhere(
            (item) =>
                item['redcap_repeat_instrument'] == null ||
                item['redcap_repeat_instrument'].toString().isEmpty,
            orElse: () => data.first,
          );

          final config = ParticipantConfig.fromRedcapJson(mainRecord);
          try {
            await DatabaseHelper.instance.saveParticipantConfig(config.toDatabaseMap());
          } catch (dbError) {
            debugPrint('Aviso en SQLite local: $dbError');
          }
          return config;
        }
      }
    } catch (e) {
      debugPrint('Excepción en fetchParticipantConfig: $e');
    }
    return null;
  }

  /// Obtiene el siguiente número de instancia disponible para el participante en el Día 8.
  /// Null si REDCap no ha contestado: entonces no se envía nada, porque
  /// empezar por la 1 sobrescribiría las instancias que ya hay.
  static Future<int?> _getNextInstanceNumber(String participantId) async {
    try {
      final response = await _post({
        'content': 'record',
        'format': 'json',
        'type': 'flat',
        'records[0]': participantId,
        if (_settings.recordsEvent.isNotEmpty) 'events[0]': _settings.recordsEvent,
        'fields[0]': 'record_id',
        'fields[1]': 'entry_type', // Clave del formulario
        'returnFormat': 'json',
      }, const Duration(seconds: 30));

      debugPrint('Consulta instancias REDCap [${response.statusCode}]: ${response.body}');

      if (response.statusCode == 200) {
        final List<dynamic> data = jsonDecode(response.body);
        int maxInstance = 0;
        int nonEmptyRowCount = 0;

        for (var item in data) {
          // 1. Detección directa por clave 'redcap_repeat_instance'
          final inst = item['redcap_repeat_instance'];
          if (inst != null && inst.toString().isNotEmpty) {
            final int? numInst = int.tryParse(inst.toString());
            if (numInst != null && numInst > maxInstance) {
              maxInstance = numInst;
            }
          }

          // 2. Conteo de filas con datos reales en el instrumento
          if (item['entry_type'] != null && item['entry_type'].toString().isNotEmpty) {
            nonEmptyRowCount++;
          }
        }

        // Si REDCap omitió la clave pero hay filas con datos, el número de instancias es al menos el conteo de filas
        if (maxInstance == 0 && nonEmptyRowCount > 0) {
          maxInstance = nonEmptyRowCount;
        }

        final next = maxInstance + 1;
        debugPrint('Próxima instancia calculada: $next (Máxima existente: $maxInstance)');
        return next;
      }
    } catch (e) {
      debugPrint('Error al consultar última instancia: $e');
    }
    return null;
  }

  /// 2. SINCRONIZACIÓN: Envía todos los registros SQLite locales pendientes al formulario 'healthy_tracker' del Día 8
  static Future<Map<String, int>> syncAllData(String participantId) async {
    // Sin token, nada sale del móvil: los registros esperan con is_synced = 0.
    if (!_settings.hasToken) {
      return {'non_wear': 0, 'generic': 0, 'sleeping': 0, 'eating': 0, 'ema': 0, 'bed': 0, 'cooper': 0};
    }

    lastError = null;
    int syncedNonWear = 0;
    int syncedGeneric = 0;
    int syncedSleeping = 0;
    int syncedEating = 0;

    // Hora real del aviso de sueño (desbloqueo) antes de enviar los avisos.
    await MorningWatcher.syncFired(EmaRepository());

    // Los avisos aleatorios van en un envío aparte: si al proyecto REDCap aún
    // le faltan sus campos, el resto de registros se sincroniza igual.
    final int syncedEma = await syncEmaPrompts(participantId);
    // La prueba de la cama, también aparte, por la misma razón.
    final int syncedBed = await syncBedCalibrations(participantId);
    // Y la prueba de Cooper.
    final int syncedCooper = await syncCooperTests(participantId);

    final db = await DatabaseHelper.instance.database;

    // Registros pendientes de sincronizar (los exportados a un archivo no)
    final nonWearLogs = await db.query('non_wear_logs', where: pendingWhere);
    final activityLogs = await db.query('generic_activity_logs', where: pendingWhere);
    final sleepingLogs = await db.query('sleeping_logs', where: pendingWhere);
    final eatingLogs = await db.query('eating_logs', where: pendingWhere);

    debugPrint('=== INICIO SINCRONIZACIÓN REDCap ===');
    debugPrint('Participante destino: $participantId');
    debugPrint('Pendientes locales -> NonWear: ${nonWearLogs.length} | Generic: ${activityLogs.length} | Sleep: ${sleepingLogs.length} | Eating: ${eatingLogs.length}');

    final totalLogs =
        nonWearLogs.length + activityLogs.length + sleepingLogs.length + eatingLogs.length;
    if (totalLogs == 0) {
      debugPrint('No hay registros locales pendientes de sincronizar.');
      return {'non_wear': 0, 'generic': 0, 'sleeping': 0, 'eating': 0, 'ema': syncedEma, 'bed': syncedBed, 'cooper': syncedCooper};
    }

    final firstInstance = await _getNextInstanceNumber(participantId);
    if (firstInstance == null) {
      return {'non_wear': 0, 'generic': 0, 'sleeping': 0, 'eating': 0, 'ema': syncedEma, 'bed': syncedBed, 'cooper': syncedCooper};
    }
    int currentInstance = firstInstance;
    final List<Map<String, dynamic>> payload = [];

    final Map<int, int> eatingIdToInstanceMap = {};
    final Map<int, int> genericIdToInstanceMap = {};

    for (var log in nonWearLogs) {
      payload.add({...logRecord('non_wear_logs', participantId, log), 'redcap_repeat_instance': currentInstance++});
    }
    for (var log in activityLogs) {
      genericIdToInstanceMap[log['id'] as int] = currentInstance;
      payload.add({
        ...logRecord('generic_activity_logs', participantId, log),
        'redcap_repeat_instance': currentInstance++,
      });
    }
    for (var log in sleepingLogs) {
      payload.add({...logRecord('sleeping_logs', participantId, log), 'redcap_repeat_instance': currentInstance++});
    }
    for (var log in eatingLogs) {
      eatingIdToInstanceMap[log['id'] as int] = currentInstance;
      payload.add({...logRecord('eating_logs', participantId, log), 'redcap_repeat_instance': currentInstance++});
    }

    if (payload.isNotEmpty) {
      try {
        debugPrint('Enviando ${payload.length} registros tabulares a REDCap...');
        Future<http.Response> post() => _post({
              'content': 'record',
              'format': 'json',
              'type': 'flat',
              'overwriteBehavior': 'normal',
              'forceAutoNumber': 'false',
              'data': jsonEncode(payload),
              'returnContent': 'count',
              'returnFormat': 'json',
            }, const Duration(seconds: 45));
        final errorBefore = lastError;
        var response = await post();
        // Un proyecto sin los campos nuevos (diccionario anterior a la v9)
        // rechazaría todo el envío: se reenvía sin ellos.
        if (response.statusCode != 200 && optionalFields.any(response.body.contains)) {
          debugPrint('REDCap no tiene ${optionalFields.join(', ')}: se envía sin ellos.');
          for (final row in payload) {
            optionalFields.forEach(row.remove);
          }
          response = await post();
          if (response.statusCode == 200) lastError = errorBefore;
        }

        debugPrint('REDCap Sync Tabular Status [${response.statusCode}]: ${response.body}');

        if (response.statusCode == 200) {
          final resData = jsonDecode(response.body);
          if (resData['count'] != null && (resData['count'] as num) > 0) {
            // 1. Confirmar Non-Wear
            if (nonWearLogs.isNotEmpty) {
              await _markSynced(db, 'non_wear_logs', nonWearLogs);
              syncedNonWear = nonWearLogs.length;
            }

            // 2. Subir vídeos y confirmar Generic Activity
            if (activityLogs.isNotEmpty) {
              for (var log in activityLogs) {
                final localId = log['id'] as int;
                final String? videoPath = log['video_path'] as String?;
                final int? targetInstance = genericIdToInstanceMap[localId];

                debugPrint('Revisando vídeo de actividad #$localId -> Ruta: "$videoPath", Instancia: $targetInstance');

                if (videoPath != null && videoPath.trim().isNotEmpty && targetInstance != null) {
                  final file = File(videoPath.trim());
                  if (await file.exists()) {
                    final uploaded = await _uploadVideoToRedCap(
                      recordId: participantId,
                      instanceNumber: targetInstance,
                      videoFile: file,
                    );
                    debugPrint('Resultado subida vídeo #$localId: $uploaded');
                  } else {
                    debugPrint('El archivo de vídeo no existe en el almacenamiento: ${file.path}');
                  }
                }
              }
              await _markSynced(db, 'generic_activity_logs', activityLogs);
              syncedGeneric = activityLogs.length;
            }

            // 3. Confirmar Sleeping
            if (sleepingLogs.isNotEmpty) {
              await _markSynced(db, 'sleeping_logs', sleepingLogs);
              syncedSleeping = sleepingLogs.length;
            }

            // 4. Subir fotos y confirmar Eating
            if (eatingLogs.isNotEmpty) {
              for (var log in eatingLogs) {
                final localId = log['id'] as int;
                final String? imgPath = log['image_path'] as String?;
                final int? targetInstance = eatingIdToInstanceMap[localId];

                if (imgPath != null && imgPath.trim().isNotEmpty && targetInstance != null) {
                  final file = File(imgPath.trim());
                  if (await file.exists()) {
                    await _uploadImageToRedCap(
                      recordId: participantId,
                      instanceNumber: targetInstance,
                      imageFile: file,
                    );
                  }
                }
              }
              await _markSynced(db, 'eating_logs', eatingLogs);
              syncedEating = eatingLogs.length;
            }
          }
        } else {
          debugPrint('Error en la respuesta de REDCap: ${response.statusCode} - ${response.body}');
        }
      } catch (e, stack) {
        debugPrint('Excepción crítica durante la sincronización: $e');
        debugPrint('Stacktrace: $stack');
      }
    }

    debugPrint('=== FIN SINCRONIZACIÓN: Total sincronizados = NonWear: $syncedNonWear, Generic: $syncedGeneric, Sleep: $syncedSleeping, Eating: $syncedEating ===');

    return {
      'non_wear': syncedNonWear,
      'generic': syncedGeneric,
      'sleeping': syncedSleeping,
      'eating': syncedEating,
      'ema': syncedEma,
      'bed': syncedBed,
      'cooper': syncedCooper,
    };
  }

  /// 3. AVISOS ALEATORIOS (EMA): envía los avisos contestados o caducados como
  /// instancias del formulario 'healthy_tracker' con entry_type = 5.
  static Future<int> syncEmaPrompts(String participantId, {EmaRepository? repository}) async {
    if (!_settings.hasToken) return 0;
    final repo = repository ?? EmaRepository();

    try {
      await repo.expireOverdue(DateTime.now());
      final prompts = await repo.pendingSync();
      if (prompts.isEmpty) return 0;

      final firstInstance = await _getNextInstanceNumber(participantId);
      if (firstInstance == null) return 0;
      int currentInstance = firstInstance;
      final payload = [
        for (final prompt in prompts)
          buildEmaRecord(participantId, prompt, currentInstance++),
      ];

      debugPrint('Enviando ${payload.length} avisos EMA a REDCap...');
      final response = await _post({
        'content': 'record',
        'format': 'json',
        'type': 'flat',
        'overwriteBehavior': 'normal',
        'forceAutoNumber': 'false',
        'data': jsonEncode(payload),
        'returnContent': 'count',
        'returnFormat': 'json',
      }, const Duration(seconds: 45));

      debugPrint('REDCap Sync EMA Status [${response.statusCode}]: ${response.body}');

      if (response.statusCode == 200) {
        final resData = jsonDecode(response.body);
        if (resData['count'] != null && (resData['count'] as num) > 0) {
          await repo.markSynced(prompts.map((p) => p.id!).toList());
          return prompts.length;
        }
      }
    } catch (e, stack) {
      debugPrint('Excepción durante la sincronización de avisos EMA: $e\n$stack');
    }
    return 0;
  }

  /// 4. PRUEBA DE LA CAMA: envía las fases pendientes como instancias del
  /// formulario 'healthy_tracker' con entry_type = 6.
  static Future<int> syncBedCalibrations(String participantId) =>
      _syncOwnRequest('bed_calibrations', participantId, 'prueba de la cama');

  /// 5. PRUEBA DE COOPER: envía las pruebas pendientes como instancias del
  /// formulario 'healthy_tracker' con entry_type = 7.
  static Future<int> syncCooperTests(String participantId) =>
      _syncOwnRequest('cooper_tests', participantId, 'prueba de Cooper');

  /// Envía los registros pendientes de [table] en un envío propio, para que
  /// un proyecto REDCap al que aún le faltan sus campos reciba igual el resto.
  static Future<int> _syncOwnRequest(String table, String participantId, String label) async {
    if (!_settings.hasToken) return 0;
    try {
      final db = await DatabaseHelper.instance.database;
      final rows = await db.query(table, where: pendingWhere, orderBy: 'start_time');
      if (rows.isEmpty) return 0;
      final firstInstance = await _getNextInstanceNumber(participantId);
      if (firstInstance == null) return 0;
      var instance = firstInstance;
      final payload = [
        for (final row in rows)
          {...logRecord(table, participantId, row), 'redcap_repeat_instance': instance++},
      ];
      final response = await _post({
        'content': 'record',
        'format': 'json',
        'type': 'flat',
        'overwriteBehavior': 'normal',
        'forceAutoNumber': 'false',
        'data': jsonEncode(payload),
        'returnContent': 'count',
        'returnFormat': 'json',
      }, const Duration(seconds: 45));
      debugPrint('REDCap Sync $label [${response.statusCode}]: ${response.body}');
      if (response.statusCode == 200) {
        final resData = jsonDecode(response.body);
        if (resData['count'] != null && (resData['count'] as num) > 0) {
          await _markSynced(db, table, rows);
          return rows.length;
        }
      }
    } catch (e, stack) {
      debugPrint('Excepción durante la sincronización de la $label: $e\n$stack');
    }
    return 0;
  }

  /// Fila de REDCap de un aviso (sueño, comida, ejercicio o aleatorio). Sin
  /// [instance], la fila va sin `redcap_repeat_instance` (un archivo
  /// exportado: la numera lab_protocol_timer al enviarla).
  static Map<String, dynamic> buildEmaRecord(String participantId, EmaPrompt prompt, [int? instance]) {
    final answered = prompt.status == EmaStatus.answered;
    final random = answered && prompt.kind == EmaKind.random;
    return {
      "record_id": participantId,
      ..._eventField(),
      "redcap_repeat_instrument": "healthy_tracker",
      "redcap_repeat_instance": ?instance,
      "entry_type": "5",
      "ema_type": prompt.kind.redcapCode,
      "ema_scheduled": _formatDateTimeForRedCap(prompt.scheduledTime.toIso8601String()),
      "ema_opened": _formatDateTimeForRedCap(prompt.openedTime?.toIso8601String()),
      "ema_answered": _formatDateTimeForRedCap(prompt.answeredTime?.toIso8601String()),
      "ema_status": answered ? "1" : "2",
      "ema_recall_start": random ? _formatDateTimeForRedCap(prompt.recallStart?.toIso8601String()) : '',
      "ema_recall_end": random ? _formatDateTimeForRedCap(prompt.recallEnd?.toIso8601String()) : '',
      "ema_act_code": random ? (prompt.activityCode ?? '') : '',
      "ema_act_description": random ? (prompt.activityDescription ?? '') : '',
      "ema_act_mets": random ? (prompt.activityMets?.toString() ?? '') : '',
      "ema_context": random ? (prompt.context?.redcapCode ?? '') : '',
      "ema_ongoing": random && prompt.ongoing != null ? (prompt.ongoing! ? "1" : "0") : '',
      "ema_exercise_done": answered && prompt.kind == EmaKind.exercise
          ? (prompt.exerciseDone == true ? "1" : "0")
          : '',
      "ema_nonwear_today": answered && prompt.kind == EmaKind.exercise && prompt.nonWearToday != null
          ? (prompt.nonWearToday! ? "1" : "0")
          : '',
      "ema_shoes": answered && prompt.kind == EmaKind.exercise ? (prompt.shoesWorn?.toString() ?? '') : '',
      "healthy_tracker_complete": "2",
    };
  }

  /// Campos que identifican cada tipo de fila (`entry_type`) del formulario
  /// healthy_tracker: dos filas con los mismos valores son el mismo registro.
  /// lab_protocol_timer los usa para no enviar dos veces lo que ya está.
  static const matchFields = {
    '1': ['non_wear_start', 'non_wear_end'],
    '2': ['act_start', 'act_end', 'act_code'],
    '3': ['sleep_onset', 'sleep_wake'],
    '4': ['meal_time', 'meal_time_end'],
    '5': ['ema_type', 'ema_scheduled'],
    '6': ['bedcal_phase', 'bedcal_start'],
    '7': ['cooper_start'],
  };

  /// Fila de REDCap (sin instancia) de un registro de [table].
  static Map<String, dynamic> logRecord(String table, String participantId, Map<String, Object?> log) {
    int likert(Object? raw) => raw is int ? raw : (int.tryParse(raw?.toString() ?? '0') ?? 0);
    final base = {
      "record_id": participantId,
      ..._eventField(),
      "redcap_repeat_instrument": "healthy_tracker",
    };
    switch (table) {
      case 'non_wear_logs':
        return {
          ...base,
          "entry_type": "1",
          "non_wear_start": _formatDateTimeForRedCap(log['start_time']?.toString()),
          "non_wear_end": _formatDateTimeForRedCap(log['end_time']?.toString()),
          "non_wear_devices": log['devices']?.toString() ?? '',
          "non_wear_act_type": _mapNonWearActivityType(log['activity_type']?.toString() ?? ''),
          "non_wear_act_notes": log['other_activity_desc']?.toString() ?? '',
          "non_wear_intensity": likert(log['intensity_likert']).toString(),
          "non_wear_reason": _mapNonWearReason(log['removal_reason']?.toString() ?? ''),
          "non_wear_notes": log['notes']?.toString() ?? '',
          "healthy_tracker_complete": "2",
        };
      case 'generic_activity_logs':
        final String fullCode = log['activity_code']?.toString() ?? '';
        return {
          ...base,
          "entry_type": "2",
          "act_assigned_slot": _mapActivitySlot(fullCode),
          "act_code": fullCode,
          "act_description": log['activity_description']?.toString() ?? '',
          "act_mets": log['mets']?.toString() ?? '',
          "act_start": _formatDateTimeForRedCap(log['start_time']?.toString()),
          "act_end": _formatDateTimeForRedCap(log['end_time']?.toString()),
          "act_rpe": likert(log['intensity_likert']).toString(),
          "act_notes": log['notes']?.toString() ?? '',
          // 1 = registro desde la pantalla principal, 2 = aviso de ejercicio de la noche
          "act_source": log['source']?.toString() == 'ema_exercise' ? "2" : "1",
          "healthy_tracker_complete": "2",
        };
      case 'sleeping_logs':
        return {
          ...base,
          "entry_type": "3",
          "sleep_type": log['sleep_type']?.toString().contains('Siesta') == true ? "2" : "1",
          "sleep_onset": _formatDateTimeForRedCap(log['start_time']?.toString()),
          "sleep_wake": _formatDateTimeForRedCap(log['end_time']?.toString()),
          "sleep_quality": (log['quality_rating'] ?? "3").toString(),
          // Desde el 06/11/2026 no se pregunta: los registros nuevos guardan -1
          // (la columna no admite vacío) y van vacíos.
          "sleep_interruptions": ((log['awakenings'] as num?) ?? -1) < 0 ? '' : log['awakenings'].toString(),
          "sleep_devices_on": log['devices_missing'] == null ? '' : (log['devices_missing'] == '' ? "1" : "0"),
          "sleep_devices_missing": log['devices_missing']?.toString() ?? '',
          "healthy_tracker_complete": "2",
        };
      case 'eating_logs':
        double totalKcal = 0.0;
        bool usedScale = true;
        try {
          final List<dynamic> foods = jsonDecode(log['foods_json']?.toString() ?? '[]');
          for (var f in foods) {
            totalKcal += (f['energy_kcal'] as num?)?.toDouble() ?? 0.0;
            if (f['is_weighed_scale'] == false) {
              usedScale = false;
            }
          }
        } catch (_) {}
        return {
          ...base,
          "entry_type": "4",
          "meal_replicated": log['replicated_meal']?.toString() ?? '',
          "meal_type": _mapMealType(
            (log['meal_type'] ?? log['replicated_meal'])?.toString() ?? '',
          ),
          "meal_time": _formatDateTimeForRedCap(log['start_time']?.toString()),
          "meal_time_end": _formatDateTimeForRedCap(log['end_time']?.toString()),
          "meal_scale_used": usedScale ? "1" : "2",
          "meal_total_kcal": totalKcal.roundToDouble().toString(),
          "meal_description": log['notes']?.toString() ?? '',
          "meal_json_data": log['foods_json']?.toString() ?? '',
          "healthy_tracker_complete": "2",
        };
      case 'bed_calibrations':
        return {
          ...base,
          "entry_type": "6",
          "bedcal_phase": log['phase']?.toString() ?? '',
          "bedcal_start": _formatDateTimeForRedCap(log['start_time']?.toString()),
          "bedcal_end": _formatDateTimeForRedCap(log['end_time']?.toString()),
          "bedcal_status": log['status']?.toString() ?? '',
          "bedcal_run": _formatDateTimeForRedCap(log['run_start']?.toString()),
          "healthy_tracker_complete": "2",
        };
      case 'cooper_tests':
        String number(Object? v) {
          if (v == null) return '';
          if (v is double && v == v.roundToDouble()) return v.round().toString();
          return v.toString();
        }
        return {
          ...base,
          "entry_type": "7",
          "cooper_start": _formatDateTimeForRedCap(log['start_time']?.toString()),
          "cooper_end": _formatDateTimeForRedCap(log['end_time']?.toString()),
          "cooper_status": log['status'] == 'done' ? '1' : '2',
          "cooper_lap_m": number(log['lap_m']),
          "cooper_laps": number(log['laps']),
          "cooper_extra_m": number(log['extra_m']),
          "cooper_distance_m": number(log['distance_m']),
          "cooper_rpe": number(log['rpe']),
          "cooper_incident": number(log['incident']),
          "cooper_notes": log['notes']?.toString() ?? '',
          "cooper_hr_device": log['hr_device']?.toString() ?? '',
          "cooper_hr_mean": number(log['hr_mean']),
          "cooper_hr_max": number(log['hr_max']),
          "cooper_hr_end": number(log['hr_end']),
          "cooper_hr_json": log['hr_json']?.toString() ?? '',
          "healthy_tracker_complete": "2",
        };
    }
    throw ArgumentError.value(table, 'table');
  }

  /// Campo de archivo de REDCap y ruta en el móvil del archivo de un
  /// registro de [table] (el vídeo de una actividad, la foto de una comida),
  /// o null si no tiene.
  static ({String field, String path})? logFile(String table, Map<String, Object?> log) {
    final (field, column) = switch (table) {
      'generic_activity_logs' => ('act_video', 'video_path'),
      'eating_logs' => ('meal_photo', 'image_path'),
      _ => (null, null),
    };
    final path = column == null ? null : log[column]?.toString().trim();
    if (field == null || path == null || path.isEmpty) return null;
    return (field: field, path: path);
  }

  /// Subida de videos a REDCap (campo act_video)
  static Future<bool> _uploadVideoToRedCap({
    required String recordId,
    required int instanceNumber,
    required File videoFile,
  }) async {
    try {
      final fileExists = await videoFile.exists();
      final fileSize = fileExists ? await videoFile.length() : 0;
      debugPrint('--> Iniciando subida de vídeo a REDCap:');
      debugPrint('    Registro: $recordId | Instancia: $instanceNumber');
      debugPrint('    Ruta local: ${videoFile.path}');
      debugPrint('    Tamaño: ${(fileSize / (1024 * 1024)).toStringAsFixed(2)} MB');

      if (!fileExists || fileSize == 0) {
        debugPrint('    [ERROR] El archivo de vídeo no existe o está vacío.');
        return false;
      }

      var request = http.MultipartRequest('POST', Uri.parse(_settings.url));
      request.fields['token'] = _settings.token;
      request.fields['content'] = 'file';
      request.fields['action'] = 'import';
      request.fields['record'] = recordId;
      if (_settings.recordsEvent.isNotEmpty) request.fields['event'] = _settings.recordsEvent;
      request.fields['field'] = 'act_video';
      request.fields['repeat_instance'] = instanceNumber.toString();

      final extension = videoFile.path.split('.').last.toLowerCase();
      final safeFilename = 'activity_${recordId}_inst$instanceNumber.$extension';

      request.files.add(
        await http.MultipartFile.fromPath(
          'file',
          videoFile.path,
          filename: safeFilename,
        ),
      );

      debugPrint('    Enviando petición MultipartRequest...');
      var response = await _send(request, const Duration(minutes: 5));

      debugPrint('    Respuesta REDCap [${response.statusCode}]: ${response.body}');

      if (response.statusCode == 200) {
        debugPrint('    [ÉXITO] Vídeo subido correctamente a la instancia $instanceNumber.');
        return true;
      } else {
        debugPrint('    [FALLO] REDCap rechazó el archivo: ${response.body}');
        return false;
      }
    } catch (e, stack) {
      debugPrint('    [EXCEPCIÓN] Error crítico al subir vídeo: $e');
      debugPrint('    Stacktrace: $stack');
      return false;
    }
  }

  static Future<bool> _uploadImageToRedCap({
    required String recordId,
    required int instanceNumber,
    required File imageFile,
  }) async {
    try {
      var request = http.MultipartRequest('POST', Uri.parse(_settings.url));
      request.fields['token'] = _settings.token;
      request.fields['content'] = 'file';
      request.fields['action'] = 'import';
      request.fields['record'] = recordId;
      if (_settings.recordsEvent.isNotEmpty) request.fields['event'] = _settings.recordsEvent;
      request.fields['field'] = 'meal_photo';
      request.fields['repeat_instance'] = instanceNumber.toString();

      request.files.add(
        await http.MultipartFile.fromPath(
          'file',
          imageFile.path,
          filename: 'meal_${recordId}_inst$instanceNumber.jpg',
        ),
      );

      debugPrint('Enviando imagen a REDCap (Instancia #$instanceNumber, archivo: ${imageFile.path})...');
      var response = await _send(request, const Duration(minutes: 5));

      debugPrint('REDCap Upload Photo (Instancia $instanceNumber) Status [${response.statusCode}]: ${response.body}');
      return response.statusCode == 200;
    } catch (e) {
      debugPrint('Excepción al subir imagen: $e');
      return false;
    }
  }

  static String _mapNonWearActivityType(String type) {
    switch (type.trim()) {
      case 'Sentado / Tumbado':
        return '1';
      case 'Caminar':
        return '2';
      case 'Correr':
        return '3';
      case 'Deporte':
        return '4';
      case 'Otros':
      default:
        return '5';
    }
  }

  static String _mapNonWearReason(String reason) {
    switch (reason.trim()) {
      case 'Obligado por la actividad':
        return '1';
      case 'Molestia':
        return '2';
      case 'Olvido al volver a colocarlo':
        return '3';
      case 'Otro motivo':
      default:
        return '4';
    }
  }

  static String _mapActivitySlot(String code) {
    final clean = code.trim();
    // Si viene directamente como un número de slot entre 1 y 10
    final intVal = int.tryParse(clean);
    if (intVal != null && intVal >= 1 && intVal <= 10) {
      return intVal.toString();
    }
    // Si es un código del compendio (ej. "05090", "12020", etc.), asignar la categoría 99 (Actividad libre / No catalogada en slot)
    return '99';
  }

  static String _mapMealType(String meal) {
    final lower = meal.toLowerCase();
    if (lower.contains('comida')) return '3';
    if (lower.contains('desayuno')) return '1';
    if (lower.contains('media')) return '2';
    if (lower.contains('almuerzo')) return '3';
    if (lower.contains('merienda')) return '4';
    if (lower.contains('cena')) return '5';
    if (lower.contains('pre-entreno')) return '6';
    if (lower.contains('intra-entreno')) return '7';
    if (lower.contains('post-entreno')) return '8';
    if (lower.contains('picoteo')) return '9';
    return '1';
  }
}