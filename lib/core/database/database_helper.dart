// lib/core/database/database_helper.dart

import 'dart:io';
import 'package:flutter/services.dart';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';
import 'package:flutter/foundation.dart';

class DatabaseHelper {
  static final DatabaseHelper instance = DatabaseHelper._init();
  static Database? _database;

  DatabaseHelper._init();

  // La pantalla principal pide la base de datos desde varios sitios a la vez
  // al arrancar (resumen de hoy, avisos, envío a Drive). sqflite devuelve la
  // misma conexión para la misma ruta, y _migrate tolera que otra apertura
  // añada una columna primero; no se memoriza la apertura porque en las
  // pruebas una espera iniciada en la zona de los widgets no termina nunca.
  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDB('healthy_tracker.db');
    return _database!;
  }

  Future<Database> _initDB(String filePath) async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, filePath);

    // Si la BD no existe aún en el teléfono, la copiamos desde assets (BEDCA + Compendios)
    final exists = await databaseExists(path);

    if (!exists) {
      try {
        await Directory(dirname(path)).create(recursive: true);
      } catch (_) {}

      // Copiar BD precargada desde assets
      ByteData data = await rootBundle.load(join('assets', 'database', 'healthy_tracker.db'));
      List<int> bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
      await File(path).writeAsBytes(bytes, flush: true);
    }

    final db = await openDatabase(path, version: 1);

    // Crear las tablas de la app y registros del participante en caso de que no existan
    await _createAppTables(db);

    return db;
  }

  Future<void> _createAppTables(Database db) async {
    // 1. Tabla Configuración del Participante (Onboarding REDCap)
    await db.execute('''
      CREATE TABLE IF NOT EXISTS participant_config (
        participant_id TEXT PRIMARY KEY,
        proyecto_madre TEXT,
        id_proyecto_madre TEXT,
        enable_eating INTEGER NOT NULL DEFAULT 1,
        enable_sleeping INTEGER NOT NULL DEFAULT 1,
        enable_non_wear INTEGER NOT NULL DEFAULT 1,
        enable_generic INTEGER NOT NULL DEFAULT 1,
        assigned_activities_json TEXT,
        assigned_devices TEXT,
        prefilled_meals_json TEXT
      )
    ''');

    // 2. Tabla Compendio de Actividades
    await db.execute('''
      CREATE TABLE IF NOT EXISTS activities (
        code TEXT PRIMARY KEY,
        category TEXT NOT NULL,
        description TEXT NOT NULL,
        mets REAL NOT NULL,
        form_type TEXT NOT NULL,
        compendium_type TEXT NOT NULL
      )
    ''');

    // 3. Tabla Non-Wear Logs
    await db.execute('''
      CREATE TABLE IF NOT EXISTS non_wear_logs (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        participant_id TEXT NOT NULL,
        devices TEXT NOT NULL,
        start_time TEXT NOT NULL,
        end_time TEXT NOT NULL,
        activity_category TEXT,
        activity_type TEXT NOT NULL,
        other_activity_desc TEXT,
        intensity_likert INTEGER NOT NULL DEFAULT 0,
        removal_reason TEXT NOT NULL,
        notes TEXT,
        is_synced INTEGER NOT NULL DEFAULT 0
      )
    ''');

    // 4. Tabla Generic Activity Logs
    await db.execute('''
      CREATE TABLE IF NOT EXISTS generic_activity_logs (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        participant_id TEXT NOT NULL,
        activity_code TEXT NOT NULL,
        activity_description TEXT NOT NULL,
        mets REAL NOT NULL,
        start_time TEXT NOT NULL,
        end_time TEXT NOT NULL,
        intensity_likert INTEGER NOT NULL,
        notes TEXT,
        video_path TEXT,
        is_synced INTEGER NOT NULL DEFAULT 0
      )
    ''');

    // 5. Tabla Eating Logs
    await db.execute('''
      CREATE TABLE IF NOT EXISTS eating_logs (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        participant_id TEXT NOT NULL,
        replicated_meal TEXT NOT NULL,
        start_time TEXT NOT NULL,
        end_time TEXT,
        foods_json TEXT NOT NULL,
        image_path TEXT,
        notes TEXT,
        is_synced INTEGER NOT NULL DEFAULT 0
      )
    ''');

    // 6. Tabla Sleeping Logs
    await db.execute('''
      CREATE TABLE IF NOT EXISTS sleeping_logs (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        participant_id TEXT NOT NULL,
        sleep_type TEXT NOT NULL,
        start_time TEXT NOT NULL,
        end_time TEXT NOT NULL,
        quality_rating INTEGER NOT NULL,
        awakenings INTEGER NOT NULL,
        notes TEXT,
        is_synced INTEGER NOT NULL DEFAULT 0
      )
    ''');

    // 7. Tabla de avisos aleatorios (EMA)
    await db.execute('''
      CREATE TABLE IF NOT EXISTS ema_prompts (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        participant_id TEXT NOT NULL,
        scheduled_time TEXT NOT NULL,
        expires_time TEXT NOT NULL,
        opened_time TEXT,
        answered_time TEXT,
        status TEXT NOT NULL DEFAULT 'scheduled',
        activity TEXT,
        borg INTEGER,
        is_synced INTEGER NOT NULL DEFAULT 0
      )
    ''');

    // 8. Prueba de la cama: una fila por fase (cama vacía, tumbado, pareja)
    await db.execute('''
      CREATE TABLE IF NOT EXISTS bed_calibrations (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        participant_id TEXT NOT NULL,
        run_start TEXT NOT NULL,
        phase TEXT NOT NULL,
        start_time TEXT NOT NULL,
        end_time TEXT NOT NULL,
        status TEXT NOT NULL,
        is_synced INTEGER NOT NULL DEFAULT 0
      )
    ''');

    // 9. Prueba de Cooper: una fila por prueba, con la serie de pulso
    await db.execute('''
      CREATE TABLE IF NOT EXISTS cooper_tests (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        participant_id TEXT NOT NULL,
        start_time TEXT NOT NULL,
        end_time TEXT NOT NULL,
        status TEXT NOT NULL,
        lap_m INTEGER NOT NULL,
        laps INTEGER NOT NULL,
        extra_m REAL NOT NULL,
        distance_m REAL NOT NULL,
        rpe INTEGER,
        incident INTEGER NOT NULL DEFAULT 0,
        notes TEXT,
        hr_device TEXT,
        hr_mean INTEGER,
        hr_max INTEGER,
        hr_end INTEGER,
        hr_json TEXT,
        is_synced INTEGER NOT NULL DEFAULT 0
      )
    ''');

    // 10. Compendio de Actividades Físicas completo (se carga desde assets/compendium)
    await db.execute('''
      CREATE TABLE IF NOT EXISTS compendium (
        code TEXT PRIMARY KEY,
        heading TEXT NOT NULL,
        description TEXT NOT NULL,
        mets REAL NOT NULL,
        search_text TEXT NOT NULL
      )
    ''');

    await _migrate(db);
  }

  /// Columnas añadidas después de la primera versión. SQLite no tiene
  /// "ADD COLUMN IF NOT EXISTS": se añade solo la que falta.
  Future<void> _migrate(Database db) async {
    Future<void> addColumns(String table, Map<String, String> columns) async {
      final existing = {
        for (final row in await db.rawQuery('PRAGMA table_info($table)')) row['name'].toString(),
      };
      for (final entry in columns.entries) {
        if (existing.contains(entry.key)) continue;
        try {
          await db.execute('ALTER TABLE $table ADD COLUMN ${entry.key} ${entry.value}');
        } on DatabaseException catch (e) {
          // Otra apertura de la misma base de datos la añadió primero.
          if (!e.toString().contains('duplicate column')) rethrow;
        }
      }
    }

    await addColumns('ema_prompts', {
      'kind': "TEXT NOT NULL DEFAULT 'random'",
      'recall_start': 'TEXT',
      'recall_end': 'TEXT',
      'activity_code': 'TEXT',
      'activity_description': 'TEXT',
      'activity_mets': 'REAL',
      'context': 'TEXT',
      'exercise_done': 'INTEGER',
      // Cierre del día (06/11/2026): si se quitó algún dispositivo (0/1) y
      // cuánto llevó las zapatillas con sensor (1 casi todo el día, 2 un
      // rato, 3 no).
      'nonwear_today': 'INTEGER',
      'shoes_worn': 'INTEGER',
      // Aviso aleatorio: la actividad seguía cuando contestó (el fin es la
      // hora de la respuesta).
      'ongoing': 'INTEGER',
    });
    // Aviso de sueño: dispositivos que no llevaba puestos al levantarse
    // (null: no se preguntó; vacío: los llevaba todos).
    await addColumns('sleeping_logs', {'devices_missing': 'TEXT'});
    await addColumns('eating_logs', {'meal_type': 'TEXT'});
    await addColumns('generic_activity_logs', {
      'intensity_likert': 'INTEGER DEFAULT 0',
      'video_path': 'TEXT',
      'source': "TEXT NOT NULL DEFAULT 'manual'",
    });
    // Cuándo salió el registro del móvil en un archivo (para pasarlo a REDCap
    // desde el ordenador); ⟳ ya no lo envía, para no duplicarlo.
    for (final table in exportableTables) {
      await addColumns(table, {'exported_at': 'TEXT'});
    }
  }

  /// Tablas cuyos registros van a REDCap.
  static const exportableTables = [
    'non_wear_logs',
    'generic_activity_logs',
    'sleeping_logs',
    'eating_logs',
    'ema_prompts',
    'bed_calibrations',
    'cooper_tests',
  ];

  /// Búsqueda de alimentos en BEDCA
  Future<List<Map<String, dynamic>>> searchFoods(String query) async {
    try {
      final db = await instance.database;
      final cleanQuery = query.trim();

      if (cleanQuery.isEmpty) {
        return await db.query('foods', limit: 30);
      }

      return await db.query(
        'foods',
        where: 'name LIKE ?',
        whereArgs: ['%$cleanQuery%'],
        limit: 40,
      );
    } catch (e) {
      debugPrint('Error en searchFoods: $e');
      return [];
    }
  }

  /// Todos los alimentos de BEDCA (para buscarlos en memoria sin tildes).
  Future<List<Map<String, dynamic>>> allFoods() async {
    final db = await instance.database;
    return db.query('foods', orderBy: 'name');
  }

  /// Búsqueda de actividades genéricas con filtro opcional de códigos asignados
  Future<List<Map<String, dynamic>>> searchGenericActivities(
    String query, {
    List<String>? allowedCodes,
  }) async {
    final db = await instance.database;

    List<String> conditions = [];
    List<dynamic> whereArgs = [];

    // Si se pasa una lista de códigos permitidos (desde REDCap)
    if (allowedCodes != null && allowedCodes.isNotEmpty) {
      final expandedCodes = <String>{};
      for (var code in allowedCodes) {
        final cleanCode = code.trim();
        expandedCodes.add(cleanCode);
        expandedCodes.add(cleanCode.padLeft(5, '0')); // ej. 07011
        if (cleanCode.startsWith('0')) {
          expandedCodes.add(cleanCode.substring(1)); // ej. 7011
        }
      }

      final placeholders = List.filled(expandedCodes.length, '?').join(',');
      conditions.add("code IN ($placeholders)");
      whereArgs.addAll(expandedCodes);
    }

    // Filtro opcional por texto introducido por el usuario
    if (query.trim().isNotEmpty) {
      conditions.add("(description LIKE ? OR category LIKE ? OR code LIKE ?)");
      final q = '%${query.trim()}%';
      whereArgs.addAll([q, q, q]);
    }

    final whereClause = conditions.isNotEmpty ? conditions.join(' AND ') : null;

    return await db.query(
      'activities',
      where: whereClause,
      whereArgs: whereArgs.isNotEmpty ? whereArgs : null,
    );
  }

  // Métodos de inserción
  Future<int> insertNonWearLog(Map<String, dynamic> row) async {
    final db = await instance.database;
    try {
      await db.execute("ALTER TABLE non_wear_logs ADD COLUMN activity_type TEXT DEFAULT 'Sentado / Tumbado';");
    } catch (_) {}
    try {
      await db.execute("ALTER TABLE non_wear_logs ADD COLUMN other_activity_desc TEXT;");
    } catch (_) {}
    try {
      await db.execute("ALTER TABLE non_wear_logs ADD COLUMN intensity_likert INTEGER DEFAULT 0;");
    } catch (_) {}

    return await db.insert('non_wear_logs', row);
  }

  Future<int> insertGenericActivityLog(Map<String, dynamic> row) async {
    final db = await instance.database;
    try {
      await db.execute("ALTER TABLE generic_activity_logs ADD COLUMN intensity_likert INTEGER DEFAULT 0;");
    } catch (_) {}
    try {
      // Migración defensiva si la base de datos local ya existía
      await db.execute("ALTER TABLE generic_activity_logs ADD COLUMN video_path TEXT;");
    } catch (_) {}

    return await db.insert('generic_activity_logs', row);
  }

  Future<int> insertEatingLog(Map<String, dynamic> row) async {
    final db = await instance.database;
    return await db.insert('eating_logs', row);
  }

  Future<int> insertSleepingLog(Map<String, dynamic> row) async {
    final db = await instance.database;
    return await db.insert('sleeping_logs', row);
  }

  /// Último registro de sueño del tipo [sleepType] (sus horas son las
  /// habituales del participante), o null.
  Future<Map<String, dynamic>?> lastSleepingLog(String participantId, String sleepType) async {
    final db = await instance.database;
    final rows = await db.query(
      'sleeping_logs',
      where: 'participant_id = ? AND sleep_type = ?',
      whereArgs: [participantId, sleepType],
      orderBy: 'end_time DESC',
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first;
  }

  /// Comidas más recientes del participante, de la última a la primera.
  Future<List<Map<String, dynamic>>> recentEatingLogs(String participantId, {int limit = 30}) async {
    final db = await instance.database;
    return db.query(
      'eating_logs',
      where: 'participant_id = ?',
      whereArgs: [participantId],
      orderBy: 'start_time DESC',
      limit: limit,
    );
  }

  /// Actividades del participante que caen, aunque sea en parte, en el día
  /// de [day], de la primera a la última.
  Future<List<Map<String, dynamic>>> activityLogsOn(String participantId, DateTime day) =>
      _logsOn('generic_activity_logs', participantId, day);

  /// Periodos sin dispositivo que tocan el día de [day].
  Future<List<Map<String, dynamic>>> nonWearLogsOn(String participantId, DateTime day) =>
      _logsOn('non_wear_logs', participantId, day);

  Future<List<Map<String, dynamic>>> _logsOn(String table, String participantId, DateTime day) async {
    final db = await instance.database;
    final dayStart = DateTime(day.year, day.month, day.day);
    final dayEnd = DateTime(day.year, day.month, day.day + 1);
    final rows = await db.query(
      table,
      where: 'participant_id = ?',
      whereArgs: [participantId],
      orderBy: 'start_time',
    );
    bool onDay(Map<String, dynamic> row) {
      final start = DateTime.tryParse(row['start_time']?.toString() ?? '');
      final end = DateTime.tryParse(row['end_time']?.toString() ?? '');
      return start != null && end != null && start.isBefore(dayEnd) && end.isAfter(dayStart);
    }

    return rows.where(onDay).toList();
  }

  /// Guarda o actualiza la configuración descargada desde REDCap en el onboarding
  Future<void> saveParticipantConfig(Map<String, dynamic> config) async {
    final db = await instance.database;
    try {
      // Intenta añadir la columna por si la tabla ya existía de versiones previas
      await db.execute("ALTER TABLE participant_config ADD COLUMN prefilled_meals_json TEXT;");
    } catch (_) {
      // Si la columna ya existe, SQLite ignora el error silenciosamente
    }
    await db.insert(
      'participant_config',
      config,
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Recupera la lista de dispositivos asignados para la pantalla de Non-Wear
  Future<List<String>> getAssignedDevices(String participantId) async {
    final db = await instance.database;
    final result = await db.query(
      'participant_config',
      columns: ['assigned_devices'],
      where: 'participant_id = ?',
      whereArgs: [participantId],
    );

    if (result.isNotEmpty && result.first['assigned_devices'] != null) {
      final rawDevices = result.first['assigned_devices'] as String;
      if (rawDevices.contains('|')) {
        return rawDevices
            .split('|')
            .map((d) => d.trim())
            .where((d) => d.isNotEmpty)
            .toList();
      } else if (rawDevices.isNotEmpty) {
        return [rawDevices.trim()];
      }
    }

    return ['Muñeca dominante', 'Muslo']; // Fallback por defecto
  }

  /// Cuántos registros tiene el participante el día de [day], para el resumen
  /// de la pantalla principal: comidas, actividades y retiradas que empiezan
  /// ese día, sueños que acaban ese día y avisos contestados ese día.
  Future<Map<String, int>> countsOn(String participantId, DateTime day) async {
    final db = await instance.database;
    final from = DateTime(day.year, day.month, day.day).toIso8601String();
    final to = DateTime(day.year, day.month, day.day + 1).toIso8601String();
    Future<int> count(String table, String column, [String extra = '']) async {
      final rows = await db.rawQuery(
        'SELECT COUNT(*) AS n FROM $table WHERE participant_id = ? AND $column >= ? AND $column < ?$extra',
        [participantId, from, to],
      );
      return Sqflite.firstIntValue(rows) ?? 0;
    }

    return {
      'eating': await count('eating_logs', 'start_time'),
      'sleeping': await count('sleeping_logs', 'end_time'),
      'generic': await count('generic_activity_logs', 'start_time'),
      'non_wear': await count('non_wear_logs', 'start_time'),
      'ema': await count('ema_prompts', 'answered_time', " AND status = 'answered' AND kind != 'test'"),
    };
  }

  /// Cierra la conexión a la base de datos y resetea la instancia en memoria (útil para tests)
  Future<void> close() async {
    if (_database != null) {
      await _database!.close();
      _database = null;
    }
  }
}