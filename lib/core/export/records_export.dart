// lib/core/export/records_export.dart

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../../features/ema/ema_repository.dart';
import '../../features/ema/morning_watcher.dart';
import '../database/database_helper.dart';
import '../network/redcap_service.dart';
import '../storage/app_files.dart';

/// Un archivo de registros escrito por [RecordsExport.write].
class RecordsExportResult {
  /// El archivo, dentro de la carpeta de la app.
  final File file;

  /// Registros por tipo, con las claves de [RedCapService.pendingCounts].
  final Map<String, int> counts;

  /// Fotos de comidas y vídeos de actividades que van en el archivo.
  final int photos;
  final int videos;

  /// Fotos y vídeos que ya no estaban en el móvil (sus registros van igual).
  final int missingFiles;

  /// Fotos y vídeos más grandes que el límite del archivo: sus registros van,
  /// y ellos solo en un archivo sin límite (Exportar registros a un archivo).
  final int skippedFiles;

  /// Registros que no caben en este archivo por el límite de tamaño: van en
  /// el siguiente.
  final int remaining;

  /// Ids de los registros del archivo, por tabla.
  final Map<String, List<int>> ids;

  const RecordsExportResult({
    required this.file,
    required this.counts,
    required this.photos,
    required this.videos,
    required this.missingFiles,
    this.skippedFiles = 0,
    this.remaining = 0,
    required this.ids,
  });

  int get records => counts.values.fold(0, (sum, n) => sum + n);
}

/// Registros del móvil en un archivo, para enviarlos a REDCap desde el
/// ordenador con lab_protocol_timer cuando el móvil no llega a REDCap (el de
/// la UGR solo acepta conexiones desde su red o con su VPN).
///
/// El archivo (formato en `docs/export_format.md`) lleva las filas como las
/// enviaría ⟳, sin número de instancia, y las fotos y los vídeos en base64.
/// lab_protocol_timer numera las instancias al enviarlo y salta las filas que
/// REDCap ya tiene, comparando los campos de [RedCapService.matchFields].
class RecordsExport {
  static const format = 'healthy_tracker_export';
  static const version = 1;
  static const folder = 'exportaciones';

  static const _channel = MethodChannel('healthy_tracker/files');

  /// Para las pruebas: en lugar de copiar el archivo a Descargas.
  @visibleForTesting
  static Future<String> Function(File file)? saveOverride;

  /// Tabla de cada tipo de registro, con las claves de
  /// [RedCapService.pendingCounts] (los avisos van aparte).
  static const _tables = {
    'non_wear_logs': 'non_wear',
    'generic_activity_logs': 'generic',
    'sleeping_logs': 'sleeping',
    'eating_logs': 'eating',
    'bed_calibrations': 'bed',
    'cooper_tests': 'cooper',
  };

  /// `healthy_tracker_<participante>_<fecha>_<hora>.json`.
  static String fileName(String participantId, DateTime when) {
    final t = when.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    final id = participantId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    return 'healthy_tracker_${id}_${t.year}${two(t.month)}${two(t.day)}_'
        '${two(t.hour)}${two(t.minute)}${two(t.second)}.json';
  }

  /// Escribe en la carpeta de la app un archivo con los registros que no han
  /// llegado a REDCap desde el móvil: todos, o con [onlyNew] solo los que aún
  /// no han salido en otro archivo. Con [maxBytes], las fotos y los vídeos
  /// del archivo no pasan de ese tamaño y los registros que no caben quedan
  /// para el siguiente ([RecordsExportResult.remaining]). No marca nada (eso
  /// lo hace [markExported], cuando el archivo ya está a salvo).
  static Future<RecordsExportResult> write(
    String participantId, {
    bool onlyNew = false,
    int? maxBytes,
    DateTime? now,
    EmaRepository? repository,
  }) async {
    final when = now ?? DateTime.now();
    final repo = repository ?? EmaRepository();
    // Hora real del aviso de sueño (desbloqueo) y avisos ya caducados, como ⟳.
    await MorningWatcher.syncFired(repo);
    await repo.expireOverdue(when);

    final db = await DatabaseHelper.instance.database;
    // En el orden en que los envía ⟳: los avisos primero.
    final candidates = <({String table, int id, Map<String, dynamic> row, ({String field, String path})? attachment})>[
      for (final prompt in await repo.forExport(includeExported: !onlyNew))
        (table: 'ema_prompts', id: prompt.id!, row: RedCapService.buildEmaRecord(participantId, prompt), attachment: null),
    ];
    for (final table in _tables.keys) {
      final logs = await db.query(
        table,
        where: 'is_synced = 0${onlyNew ? ' AND exported_at IS NULL' : ''}',
        orderBy: 'start_time',
      );
      for (final log in logs) {
        candidates.add((
          table: table,
          id: log['id'] as int,
          row: RedCapService.logRecord(table, participantId, log),
          attachment: RedCapService.logFile(table, log),
        ));
      }
    }

    final rows = <Map<String, dynamic>>[];
    final attachments = <({int row, String field, String path})>[];
    final ids = {for (final table in DatabaseHelper.exportableTables) table: <int>[]};
    final missing = <Map<String, Object>>[];
    final skipped = <Map<String, Object>>[];
    var bytes = 0;
    var remaining = 0;
    for (final candidate in candidates) {
      final attachment = candidate.attachment;
      final source = attachment == null ? null : File(attachment.path);
      final exists = source != null && await source.exists();
      final size = exists ? await source.length() : 0;
      // Lo que no cabe espera al siguiente archivo, en orden.
      if (remaining > 0 || (maxBytes != null && rows.isNotEmpty && bytes + size > maxBytes)) {
        remaining++;
        continue;
      }
      final row = rows.length;
      rows.add(candidate.row);
      ids[candidate.table]!.add(candidate.id);
      if (attachment == null) continue;
      final described = {'row': row, 'field': attachment.field, 'path': attachment.path};
      if (!exists) {
        missing.add(described);
      } else if (maxBytes != null && size > maxBytes) {
        skipped.add({...described, 'size': size});
      } else {
        attachments.add((row: row, field: attachment.field, path: attachment.path));
        bytes += size;
      }
    }
    final counts = {
      for (final entry in _tables.entries) entry.value: ids[entry.key]!.length,
      'ema': ids['ema_prompts']!.length,
    };

    final dir = await AppFiles.dir(folder);
    final target = File(p.join(dir.path, fileName(participantId, when)));
    final partial = File('${target.path}.part');
    final sink = partial.openWrite();
    var files = 0;
    var photos = 0;
    try {
      final header = jsonEncode({
        'format': format,
        'version': version,
        'participant_id': participantId,
        'created': _localWithOffset(when),
        'instrument': 'healthy_tracker',
        'type_field': 'entry_type',
        'match_fields': RedCapService.matchFields,
        'counts': counts,
      });
      // La cabecera sin la llave final; las fotos se escriben por trozos.
      sink.write(header.substring(0, header.length - 1));
      sink.write(',"rows":${jsonEncode(rows)},"files":[');
      for (final attachment in attachments) {
        final source = File(attachment.path);
        if (files > 0) sink.write(',');
        sink.write('{"row":${attachment.row},"field":${jsonEncode(attachment.field)},'
            '"name":${jsonEncode(p.basename(source.path))},"size":${await source.length()},"data":"');
        final encoder = base64.encoder.startChunkedConversion(StringConversionSink.fromStringSink(sink));
        await for (final chunk in source.openRead()) {
          encoder.add(chunk);
        }
        encoder.close();
        sink.write('"}');
        await sink.flush();
        files++;
        if (attachment.field == 'meal_photo') photos++;
      }
      sink.write('],"missing_files":${jsonEncode(missing)},"skipped_files":${jsonEncode(skipped)}}');
      await sink.flush();
    } finally {
      await sink.close();
    }
    if (await target.exists()) await target.delete();
    final file = await partial.rename(target.path);
    return RecordsExportResult(
      file: file,
      counts: counts,
      photos: photos,
      videos: files - photos,
      missingFiles: missing.length,
      skippedFiles: skipped.length,
      remaining: remaining,
      ids: ids,
    );
  }

  /// Marca como exportados los registros de [result], para que ⟳ no los
  /// envíe también (los que ya lo estaban conservan su fecha).
  static Future<void> markExported(RecordsExportResult result, {DateTime? now}) async {
    final when = (now ?? DateTime.now()).toIso8601String();
    final db = await DatabaseHelper.instance.database;
    for (final entry in result.ids.entries) {
      final ids = entry.value;
      // Por tandas: SQLite limita el número de parámetros de una consulta.
      for (var start = 0; start < ids.length; start += 500) {
        final chunk = ids.sublist(start, start + 500 > ids.length ? ids.length : start + 500);
        await db.rawUpdate(
          'UPDATE ${entry.key} SET exported_at = ? '
          'WHERE exported_at IS NULL AND id IN (${List.filled(chunk.length, '?').join(', ')})',
          [when, ...chunk],
        );
      }
    }
  }

  /// Escribe el archivo, lo copia a Descargas/healthy_tracker (donde se ve al
  /// conectar el móvil al ordenador por cable) y marca sus registros como
  /// exportados. Devuelve el archivo escrito y dónde ha quedado; sin
  /// registros que exportar, no guarda nada y la ubicación es null.
  static Future<({RecordsExportResult result, String? location})> exportToDownloads(
    String participantId, {
    DateTime? now,
    EmaRepository? repository,
  }) async {
    final result = await write(participantId, now: now, repository: repository);
    try {
      if (result.records == 0) return (result: result, location: null);
      final location = await (saveOverride ?? _saveToDownloads)(result.file);
      await markExported(result, now: now);
      return (result: result, location: location);
    } finally {
      try {
        await result.file.delete();
      } catch (_) {}
    }
  }

  static Future<String> _saveToDownloads(File file) => saveFileToDownloads(file);

  /// Copia [file] a Descargas/healthy_tracker (Android). También la usan los
  /// archivos de la banda de pecho de los días de banda.
  static Future<String> saveFileToDownloads(File file, {String mime = 'application/json'}) async {
    if (!Platform.isAndroid) {
      throw UnsupportedError('Exportar a un archivo solo funciona en Android por ahora.');
    }
    final location = await _channel.invokeMethod<String>('saveToDownloads', {
      'path': file.path,
      'name': p.basename(file.path),
      'mime': mime,
    });
    return location ?? 'Download/healthy_tracker/${p.basename(file.path)}';
  }

  /// Hora local con su diferencia con UTC, por ejemplo
  /// 2026-10-28T10:15:03.000+01:00.
  static String _localWithOffset(DateTime when) {
    final t = when.toLocal();
    final offset = t.timeZoneOffset;
    final sign = offset.isNegative ? '-' : '+';
    final minutes = offset.inMinutes.abs();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${t.toIso8601String()}$sign${two(minutes ~/ 60)}:${two(minutes % 60)}';
  }
}
