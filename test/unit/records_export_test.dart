// test/unit/records_export_test.dart

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:healthy_tracker/core/database/database_helper.dart';
import 'package:healthy_tracker/core/export/records_export.dart';
import 'package:healthy_tracker/core/network/redcap_service.dart';
import 'package:healthy_tracker/core/network/redcap_settings.dart';
import 'package:healthy_tracker/core/storage/app_files.dart';
import 'package:healthy_tracker/features/bed_calibration/bed_calibration_config.dart';
import 'package:healthy_tracker/features/bed_calibration/bed_calibration_repository.dart';
import 'package:healthy_tracker/features/ema/ema_prompt.dart';
import 'package:healthy_tracker/features/ema/ema_repository.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Token de prueba con la forma de los de REDCap (no es real).
const token = '0123456789ABCDEF0123456789ABCDEF';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final now = DateTime(2026, 10, 28, 10, 15, 3);
  late Directory appDir;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    // Base de datos propia: los demás archivos de pruebas corren a la vez.
    await databaseFactory.setDatabasesPath(Directory.systemTemp.createTempSync('records_export_db').path);
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    appDir = Directory.systemTemp.createTempSync('records_export_app');
    AppFiles.baseOverride = appDir;
    final db = await DatabaseHelper.instance.database;
    for (final table in DatabaseHelper.exportableTables) {
      await db.delete(table);
    }
  });

  tearDown(() {
    AppFiles.baseOverride = null;
    RecordsExport.saveOverride = null;
    RedCapService.client = null;
    RedCapService.lastError = null;
    RedcapSettings.instance = RedcapSettings();
  });

  tearDownAll(() async {
    await DatabaseHelper.instance.close();
  });

  /// Una foto en la «caché», fuera de la carpeta de la app.
  File cachePhoto(List<int> bytes) =>
      File('${Directory.systemTemp.createTempSync('image_picker_cache').path}/scaled_1234.jpg')..writeAsBytesSync(bytes);

  Future<int> insertMeal(String photoPath) => DatabaseHelper.instance.insertEatingLog({
        'participant_id': 'R4H_001',
        'replicated_meal': '',
        'meal_type': 'Comida',
        'start_time': '2026-10-27T14:05:00.000',
        'end_time': '2026-10-27T14:30:00.000',
        'foods_json': jsonEncode([
          {'name': 'Plátano', 'grams': 120, 'energy_kcal': 107.0, 'is_weighed_scale': false},
        ]),
        'image_path': photoPath,
        'notes': '',
        'is_synced': 0,
      });

  Future<int> insertSleep({int synced = 0}) => DatabaseHelper.instance.insertSleepingLog({
        'participant_id': 'R4H_001',
        'sleep_type': 'Sueño Nocturno',
        'start_time': '2026-10-26T23:30:00.000',
        'end_time': '2026-10-27T07:15:00.000',
        'quality_rating': 4,
        'awakenings': 1,
        'is_synced': synced,
      });

  Future<void> insertAnsweredPrompt() async {
    final repository = EmaRepository();
    final scheduled = DateTime(2026, 10, 27, 20);
    final prompt = (await repository.insertAll([
      EmaPrompt(
        participantId: 'R4H_001',
        kind: EmaKind.exercise,
        scheduledTime: scheduled,
        expiresTime: scheduled.add(const Duration(hours: 2)),
      ),
    ]))
        .single;
    await repository.answerExercise(prompt.id!, false, scheduled.add(const Duration(minutes: 5)));
  }

  Map<String, dynamic> read(File file) => jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;

  group('El archivo', () {
    test('lleva la prueba de la cama como entry_type 6, con la fase y sus horas', () async {
      final repository = BedCalibrationRepository();
      final run = DateTime(2026, 11, 3, 22, 30);
      await repository.insert(BedPhaseRecord(
        participantId: 'R4H_001',
        run: run,
        phase: BedPhase.empty,
        start: run,
        end: run.add(const Duration(minutes: 10)),
        status: BedPhaseStatus.done,
      ));
      await repository.insert(BedPhaseRecord(
        participantId: 'R4H_001',
        run: run,
        phase: BedPhase.lying,
        start: DateTime(2026, 11, 3, 22, 41),
        end: DateTime(2026, 11, 3, 22, 51),
        status: BedPhaseStatus.done,
      ));
      expect(await repository.lastCompleted('R4H_001'), DateTime(2026, 11, 3, 22, 51));

      final result = await RecordsExport.write('R4H_001', now: now);
      expect(result.counts['bed'], 2);
      final data = read(result.file);
      expect((data['match_fields'] as Map)['6'], ['bedcal_phase', 'bedcal_start']);
      final rows = [for (final r in data['rows'] as List) Map<String, dynamic>.from(r as Map)];
      expect(rows.map((r) => r['entry_type']), ['6', '6']);
      expect(rows.first['bedcal_phase'], 'vacia');
      expect(rows.first['bedcal_start'], '2026-11-03 22:30:00');
      expect(rows.first['bedcal_end'], '2026-11-03 22:40:00');
      expect(rows.last['bedcal_phase'], 'tumbado');
      expect(rows.last['bedcal_status'], 'done');
      expect(rows.last['bedcal_run'], '2026-11-03 22:30:00');
    });

    test('lleva las filas de REDCap sin instancia, las fotos y los campos que identifican cada fila', () async {
      final photo = cachePhoto([1, 2, 3, 250, 251, 252, 7]);
      await insertMeal(photo.path);
      await insertSleep();
      await insertSleep(synced: 1); // ya en REDCap: no va
      await insertAnsweredPrompt();

      final result = await RecordsExport.write('R4H_001', now: now);
      expect(result.file.path, endsWith('${Platform.pathSeparator}healthy_tracker_R4H_001_20261028_101503.json'));
      expect(result.counts, {'non_wear': 0, 'generic': 0, 'sleeping': 1, 'eating': 1, 'ema': 1, 'bed': 0, 'cooper': 0});
      expect(result.records, 3);
      expect(result.photos, 1);
      expect(result.missingFiles, 0);

      final data = read(result.file);
      expect(data['format'], 'healthy_tracker_export');
      expect(data['version'], 1);
      expect(data['participant_id'], 'R4H_001');
      expect(data['created'], startsWith('2026-10-28T10:15:03.000'));
      expect(data['instrument'], 'healthy_tracker');
      expect(data['type_field'], 'entry_type');
      expect((data['match_fields'] as Map)['4'], ['meal_time', 'meal_time_end']);

      final rows = [for (final r in data['rows'] as List) Map<String, dynamic>.from(r as Map)];
      expect(rows, hasLength(3));
      expect(rows.every((r) => !r.containsKey('redcap_repeat_instance')), isTrue);
      expect(rows.every((r) => r['record_id'] == 'R4H_001' && r['redcap_repeat_instrument'] == 'healthy_tracker'),
          isTrue);
      // Los avisos primero, como los envía ⟳.
      expect([for (final r in rows) r['entry_type']], ['5', '3', '4']);
      expect(rows[0]['ema_exercise_done'], '0');
      expect(rows[1]['sleep_onset'], '2026-10-26 23:30:00');
      expect(rows[2]['meal_time'], '2026-10-27 14:05:00');
      // La misma fila que enviaría ⟳.
      expect(rows[2]['meal_total_kcal'], '107.0');

      final files = data['files'] as List;
      expect(files, hasLength(1));
      final file = files.single as Map;
      expect(file['row'], 2);
      expect(file['field'], 'meal_photo');
      expect(file['name'], 'scaled_1234.jpg');
      expect(file['size'], 7);
      expect(base64Decode(file['data'] as String), [1, 2, 3, 250, 251, 252, 7]);
      expect(data['missing_files'], isEmpty);
    });

    test('dice qué fotos ya no estaban, y sus registros van igual', () async {
      await insertMeal('/data/user/0/es.ugr/cache/borrada.jpg');
      final result = await RecordsExport.write('R4H_001', now: now);
      expect(result.records, 1);
      expect(result.photos, 0);
      expect(result.missingFiles, 1);
      final data = read(result.file);
      expect(data['files'], isEmpty);
      expect((data['missing_files'] as List).single, {
        'row': 0,
        'field': 'meal_photo',
        'path': '/data/user/0/es.ugr/cache/borrada.jpg',
      });
    });

    test('con límite de tamaño, lo que no cabe va en el siguiente archivo', () async {
      for (var i = 0; i < 3; i++) {
        await insertMeal(cachePhoto(List.filled(400, i)).path);
      }
      final first = await RecordsExport.write('R4H_001', now: now, onlyNew: true, maxBytes: 1000);
      expect(first.records, 2);
      expect(first.photos, 2);
      expect(first.remaining, 1);
      await RecordsExport.markExported(first, now: now);

      final second = await RecordsExport.write('R4H_001', now: now, onlyNew: true, maxBytes: 1000);
      expect(second.records, 1);
      expect(second.remaining, 0);
      expect(base64Decode(((read(second.file)['files'] as List).single as Map)['data'] as String), List.filled(400, 2));
    });

    test('una foto más grande que el límite no va, pero su registro sí', () async {
      await insertMeal(cachePhoto(List.filled(400, 1)).path);
      final result = await RecordsExport.write('R4H_001', now: now, onlyNew: true, maxBytes: 100);
      expect(result.records, 1);
      expect(result.photos, 0);
      expect(result.skippedFiles, 1);
      expect(((read(result.file)['skipped_files'] as List).single as Map)['size'], 400);
    });

    test('una foto grande se escribe entera, por trozos', () async {
      final bytes = List<int>.generate(300000, (i) => (i * 31) % 256);
      await insertMeal(cachePhoto(bytes).path);
      final result = await RecordsExport.write('R4H_001', now: now);
      final file = (read(result.file)['files'] as List).single as Map;
      expect(base64Decode(file['data'] as String), bytes);
    });
  });

  group('Exportado', () {
    test('⟳ ya no envía lo exportado; un archivo nuevo lo vuelve a llevar, salvo con onlyNew', () async {
      await insertSleep();
      await insertAnsweredPrompt();
      final first = await RecordsExport.write('R4H_001', now: now);
      await RecordsExport.markExported(first, now: now);

      expect(await RedCapService.pendingCounts(), {'non_wear': 0, 'generic': 0, 'sleeping': 0, 'eating': 0, 'ema': 0, 'bed': 0, 'cooper': 0});

      final settings = RedcapSettings(fallbackToken: '');
      await settings.save(url: 'https://redcap.ejemplo.es/api/', token: token, configEvent: '', recordsEvent: '');
      RedcapSettings.instance = settings;
      final sent = <String>[];
      RedCapService.client = MockClient((request) async {
        final data = request.bodyFields['data'];
        if (data != null) sent.add(data);
        return http.Response(data == null ? '[]' : jsonEncode({'count': (jsonDecode(data) as List).length}), 200);
      });
      final synced = await RedCapService.syncAllData('R4H_001');
      expect(synced.values.fold(0, (a, b) => a + b), 0);
      expect(sent, isEmpty);

      expect((await RecordsExport.write('R4H_001', now: now)).records, 2);
      expect((await RecordsExport.write('R4H_001', now: now, onlyNew: true)).records, 0);
    });

    test('exportToDownloads copia el archivo, marca los registros y no deja copia en la app', () async {
      await insertMeal(cachePhoto([9, 9, 9]).path);
      File? saved;
      RecordsExport.saveOverride = (file) async {
        saved = File('${Directory.systemTemp.createTempSync('descargas').path}/copia.json');
        await file.copy(saved!.path);
        return 'Download/healthy_tracker/${file.uri.pathSegments.last}';
      };

      final export = await RecordsExport.exportToDownloads('R4H_001', now: now);
      expect(export.location, 'Download/healthy_tracker/healthy_tracker_R4H_001_20261028_101503.json');
      expect(export.result.records, 1);
      expect(read(saved!)['rows'], hasLength(1));
      expect(export.result.file.existsSync(), isFalse);

      final db = await DatabaseHelper.instance.database;
      final row = (await db.query('eating_logs')).single;
      expect(row['exported_at'], now.toIso8601String());
      expect(row['is_synced'], 0);
    });

    test('sin nada que exportar no guarda ningún archivo', () async {
      await insertSleep(synced: 1);
      var calls = 0;
      RecordsExport.saveOverride = (file) async {
        calls++;
        return 'x';
      };
      final export = await RecordsExport.exportToDownloads('R4H_001', now: now);
      expect(export.location, isNull);
      expect(calls, 0);
    });

    test('si no se puede guardar, los registros siguen sin marcar', () async {
      await insertSleep();
      RecordsExport.saveOverride = (file) async => throw const FileSystemException('Sin espacio');
      await expectLater(RecordsExport.exportToDownloads('R4H_001', now: now), throwsA(isA<FileSystemException>()));
      expect((await RedCapService.pendingCounts())['sleeping'], 1);
      expect(Directory('${appDir.path}/${RecordsExport.folder}').listSync(), isEmpty);
    });
  });

  group('Fotos de las comidas', () {
    test('al guardar la comida, la foto se copia a la carpeta de la app', () async {
      final photo = cachePhoto([4, 5, 6]);
      final kept = await AppFiles.keepMealPhoto(photo, now: DateTime(2026, 10, 27, 14, 6, 1));
      expect(kept.path, '${appDir.path}/${AppFiles.mealPhotosFolder}/comida_20261027_140601.jpg');
      expect(kept.readAsBytesSync(), [4, 5, 6]);
      // Una foto que ya está en la carpeta se queda como está.
      expect((await AppFiles.keepMealPhoto(kept)).path, kept.path);
      // Dos fotos en el mismo segundo no se pisan.
      final second = await AppFiles.keepMealPhoto(cachePhoto([7]), now: DateTime(2026, 10, 27, 14, 6, 1));
      expect(second.path, endsWith('comida_20261027_140601_2.jpg'));
    });

    test('las comidas sin enviar con la foto en la caché pasan a la carpeta de la app', () async {
      final photo = cachePhoto([1, 1, 2]);
      await insertMeal(photo.path);
      await insertMeal('/no/existe.jpg');

      final db = await DatabaseHelper.instance.database;
      expect(await AppFiles.rescueMealPhotos(db), 1);
      final paths = [for (final row in await db.query('eating_logs', orderBy: 'id')) row['image_path']];
      expect(paths[0], '${appDir.path}/${AppFiles.mealPhotosFolder}/comida_20261027_140500.jpg');
      expect(File(paths[0] as String).readAsBytesSync(), [1, 1, 2]);
      expect(paths[1], '/no/existe.jpg');
      // Ya están: la segunda vez no copia nada.
      expect(await AppFiles.rescueMealPhotos(db), 0);
    });
  });
}
