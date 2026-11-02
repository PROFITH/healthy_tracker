// lib/core/database/compendium_repository.dart

import 'package:flutter/services.dart';
import 'package:sqflite/sqflite.dart';

import 'database_helper.dart';

/// Una actividad del Compendio de Actividades Físicas (adultos, 2024).
class CompendiumActivity {
  final String code;
  final String heading;
  final String description;
  final double mets;

  const CompendiumActivity({
    required this.code,
    required this.heading,
    required this.description,
    required this.mets,
  });

  factory CompendiumActivity.fromRow(Map<String, Object?> row) => CompendiumActivity(
        code: row['code'].toString(),
        heading: row['heading'].toString(),
        description: row['description'].toString(),
        mets: (row['mets'] as num).toDouble(),
      );
}

/// Búsqueda en el compendio completo. La tabla `compendium` se rellena la
/// primera vez desde `assets/compendium/compendium_2024.csv`, y se vuelve a
/// cargar si el CSV cambia de tamaño en una versión nueva de la app.
class CompendiumRepository {
  CompendiumRepository({DatabaseHelper? helper, AssetBundle? bundle})
      : _helper = helper ?? DatabaseHelper.instance,
        _bundle = bundle ?? rootBundle;

  static const assetPath = 'assets/compendium/compendium_2024.csv';

  final DatabaseHelper _helper;
  final AssetBundle _bundle;
  static Future<void>? _loading;

  Future<Database> _ready() async {
    final db = await _helper.database;
    try {
      await (_loading ??= _load(db));
    } catch (_) {
      _loading = null; // Se reintenta en la siguiente búsqueda.
      rethrow;
    }
    return db;
  }

  Future<void> _load(Database db) async {
    final rows = parseCsv(await _bundle.loadString(assetPath));
    if (rows.length < 2) return;
    final header = rows.first;
    int col(String name) => header.indexOf(name);
    final iCode = col('code'), iHeading = col('major_heading_es'), iMet = col('met');
    final iEs = col('description_es'), iEn = col('description_en');

    final activities = [
      for (final r in rows.skip(1))
        if (r.length == header.length && double.tryParse(r[iMet]) != null)
          {
            'code': r[iCode].trim(),
            'heading': r[iHeading].trim(),
            'description': (r[iEs].trim().isNotEmpty ? r[iEs] : r[iEn]).trim(),
            'mets': double.parse(r[iMet]),
            // Se busca en español y en inglés, sin tildes ni mayúsculas.
            'search_text': normalize('${r[iCode]} ${r[iHeading]} ${r[iEs]} ${r[iEn]}'),
          },
    ];

    final current = Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM compendium')) ?? 0;
    if (current == activities.length) return;
    await db.transaction((txn) async {
      await txn.delete('compendium');
      final batch = txn.batch();
      for (final activity in activities) {
        batch.insert('compendium', activity);
      }
      await batch.commit(noResult: true);
    });
  }

  /// Actividades que contienen todas las palabras de [query] (en cualquier
  /// orden), opcionalmente dentro de un apartado.
  Future<List<CompendiumActivity>> search(String query, {String? heading, int limit = 60}) async {
    final db = await _ready();
    final words = normalize(query).split(' ').where((w) => w.isNotEmpty).toList();
    final where = <String>[
      for (final _ in words) 'search_text LIKE ?',
      if (heading != null) 'heading = ?',
    ];
    final rows = await db.query(
      'compendium',
      where: where.isEmpty ? null : where.join(' AND '),
      whereArgs: [for (final w in words) '%$w%', ?heading],
      orderBy: 'code',
      limit: limit,
    );
    return rows.map(CompendiumActivity.fromRow).toList();
  }

  Future<List<String>> headings() async {
    final db = await _ready();
    final rows = await db.rawQuery('SELECT heading FROM compendium GROUP BY heading ORDER BY MIN(code)');
    return [for (final row in rows) row['heading'].toString()];
  }

  Future<CompendiumActivity?> byCode(String code) async {
    final db = await _ready();
    final rows = await db.query('compendium', where: 'code = ?', whereArgs: [code]);
    return rows.isEmpty ? null : CompendiumActivity.fromRow(rows.first);
  }

  /// Últimas actividades que el participante eligió (avisos y ejercicio).
  Future<List<CompendiumActivity>> recent(String participantId, {int limit = 6}) async {
    final db = await _ready();
    final rows = await db.rawQuery('''
      SELECT c.* FROM compendium c JOIN (
        SELECT activity_code AS code, MAX(answered_time) AS used FROM ema_prompts
          WHERE participant_id = ? AND activity_code IS NOT NULL GROUP BY activity_code
        UNION ALL
        SELECT activity_code AS code, MAX(start_time) AS used FROM generic_activity_logs
          WHERE participant_id = ? GROUP BY activity_code
      ) u ON u.code = c.code
      GROUP BY c.code ORDER BY MAX(u.used) DESC LIMIT ?
    ''', [participantId, participantId, limit]);
    return rows.map(CompendiumActivity.fromRow).toList();
  }

  static String normalize(String text) {
    const from = 'áàäâéèëêíìïîóòöôúùüûñç';
    const to = 'aaaaeeeeiiiioooouuuunc';
    final buffer = StringBuffer();
    for (final char in text.toLowerCase().split('')) {
      final i = from.indexOf(char);
      buffer.write(i >= 0 ? to[i] : (RegExp(r'[a-z0-9.]').hasMatch(char) ? char : ' '));
    }
    return buffer.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  /// Lector de CSV con comillas (RFC 4180).
  static List<List<String>> parseCsv(String text) {
    final rows = <List<String>>[];
    var row = <String>[];
    final field = StringBuffer();
    var quoted = false;
    for (var i = 0; i < text.length; i++) {
      final c = text[i];
      if (quoted) {
        if (c == '"') {
          if (i + 1 < text.length && text[i + 1] == '"') {
            field.write('"');
            i++;
          } else {
            quoted = false;
          }
        } else {
          field.write(c);
        }
      } else if (c == '"') {
        quoted = true;
      } else if (c == ',') {
        row.add(field.toString());
        field.clear();
      } else if (c == '\n' || c == '\r') {
        if (c == '\r' && i + 1 < text.length && text[i + 1] == '\n') i++;
        row.add(field.toString());
        field.clear();
        if (row.length > 1 || row.first.isNotEmpty) rows.add(row);
        row = <String>[];
      } else {
        field.write(c);
      }
    }
    if (field.isNotEmpty || row.isNotEmpty) {
      row.add(field.toString());
      rows.add(row);
    }
    if (rows.isNotEmpty && rows.first.isNotEmpty) {
      rows.first[0] = rows.first[0].replaceFirst('﻿', '');
    }
    return rows;
  }
}
