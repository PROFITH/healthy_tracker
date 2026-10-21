// test/unit/drive_upload_test.dart

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:healthy_tracker/core/database/database_helper.dart';
import 'package:healthy_tracker/core/export/drive_upload.dart';
import 'package:healthy_tracker/core/export/records_export.dart';
import 'package:healthy_tracker/core/network/redcap_service.dart';
import 'package:healthy_tracker/core/storage/app_files.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Dirección y clave de prueba (no son de ningún script real).
const scriptUrl = 'https://script.google.com/macros/s/AKfycb_prueba/exec';
const studyKey = '0123456789abcdef0123456789abcdef';

/// Lo que recibe el script simulado en cada POST.
typedef Received = ({Map<String, String> params, List<int> body});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final now = DateTime(2026, 10, 28, 10, 15, 3);
  final defaultMaxBytes = DriveUpload.maxBytes;
  late Directory appDir;
  late List<Received> received;
  late List<Uri> gets;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    // Base de datos propia: los demás archivos de pruebas corren a la vez.
    await databaseFactory.setDatabasesPath(Directory.systemTemp.createTempSync('drive_upload_db').path);
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    appDir = Directory.systemTemp.createTempSync('drive_upload_app');
    AppFiles.baseOverride = appDir;
    received = [];
    gets = [];
    DriveUpload.reset();
    DriveUploadSettings.instance = DriveUploadSettings();
    await DriveUploadSettings.instance.save(url: scriptUrl, key: studyKey);
    final db = await DatabaseHelper.instance.database;
    for (final table in DatabaseHelper.exportableTables) {
      await db.delete(table);
    }
  });

  tearDown(() {
    AppFiles.baseOverride = null;
    RecordsExport.saveOverride = null;
    DriveUpload.client = null;
    DriveUpload.maxBytes = defaultMaxBytes;
    DriveUpload.reset();
    DriveUploadSettings.instance = DriveUploadSettings();
  });

  tearDownAll(() async {
    await DatabaseHelper.instance.close();
  });

  /// Script de Google simulado. Como el de verdad, contesta al POST con una
  /// redirección a su respuesta, que se pide con GET. [answer] decide qué
  /// contesta; por defecto, que ha guardado el archivo.
  MockClient script({Map<String, Object> Function(Received received)? answer}) {
    Map<String, Object>? pending;
    return MockClient((request) async {
      if (request.method == 'POST') {
        final got = (params: request.url.queryParameters, body: request.bodyBytes);
        received.add(got);
        pending = answer?.call(got) ?? {'ok': true, 'code': 'guardado', 'message': got.params['name'] ?? ''};
        return http.Response('', 302, headers: {
          'location': 'https://script.googleusercontent.com/macros/echo?user_content_key=k${received.length}',
        });
      }
      gets.add(request.url);
      return http.Response(jsonEncode(pending), 200, headers: {'content-type': 'application/json; charset=utf-8'});
    });
  }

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

  Map<String, dynamic> body(Received got) => jsonDecode(utf8.decode(got.body)) as Map<String, dynamic>;

  Future<int> pending(String type) async => (await RedCapService.pendingCounts())[type]!;

  Matcher failsWith(String text) =>
      throwsA(isA<DriveUploadError>().having((e) => e.message, 'message', contains(text)));

  group('Envío a Google Drive', () {
    test('manda lo nuevo al script con la clave, lo marca y no deja el archivo en el móvil', () async {
      DriveUpload.client = script();
      await insertMeal(cachePhoto([1, 2, 3, 250, 251]).path);
      await insertSleep();
      await insertSleep(synced: 1); // ya en REDCap: no va

      final result = await DriveUpload.uploadNew('R4H_001', now: now);
      expect(result.records, 2);
      expect(result.photos, 1);
      expect(result.files, 1);

      final got = received.single;
      expect(got.params['key'], studyKey);
      expect(got.params['participant'], 'R4H_001');
      expect(got.params['name'], 'healthy_tracker_R4H_001_20261028_101503.json');
      final data = body(got);
      expect(data['format'], 'healthy_tracker_export');
      expect(data['rows'], hasLength(2));
      expect(base64.decode((data['files'] as List).single['data'] as String), [1, 2, 3, 250, 251]);
      expect(gets.single.host, 'script.googleusercontent.com');

      // Ni ⟳ ni el siguiente envío lo repiten.
      expect(await pending('sleeping') + await pending('eating'), 0);
      expect((await DriveUpload.uploadNew('R4H_001', now: now)).records, 0);
      expect(received, hasLength(1));
      expect(Directory('${appDir.path}/${RecordsExport.folder}').listSync(), isEmpty);

      final reloaded = DriveUploadSettings();
      await reloaded.load();
      expect(reloaded.url, scriptUrl);
      expect(reloaded.lastSent, now);
    });

    test('si el script no acepta la clave lo dice, y los registros siguen en el móvil', () async {
      DriveUpload.client = script(answer: (_) => {'ok': false, 'code': 'clave', 'message': 'La clave no es la de este estudio.'});
      await insertSleep();

      await expectLater(DriveUpload.uploadNew('R4H_001', now: now), failsWith('no acepta esta clave'));
      expect(DriveUpload.lastError?.message, contains('no acepta esta clave'));
      expect(await pending('sleeping'), 1);
      expect(Directory('${appDir.path}/${RecordsExport.folder}').listSync(), isEmpty);
    });

    test('sin internet no se pierde nada: sale en el siguiente envío', () async {
      DriveUpload.client = MockClient((_) async => throw const SocketException("Failed host lookup: 'script.google.com'"));
      await insertSleep();

      await expectLater(DriveUpload.uploadNew('R4H_001', now: now), failsWith('No hay conexión a internet'));
      expect(await pending('sleeping'), 1);

      DriveUpload.client = script();
      expect((await DriveUpload.uploadNew('R4H_001', now: now)).records, 1);
      expect(DriveUpload.lastError, isNull);
      expect(await pending('sleeping'), 0);
    });

    test('lo que no cabe en un archivo va en otro, en el mismo envío', () async {
      DriveUpload.client = script();
      DriveUpload.maxBytes = 10;
      await insertMeal(cachePhoto(List.filled(8, 1)).path);
      await insertMeal(cachePhoto(List.filled(8, 2)).path);

      final result = await DriveUpload.uploadNew('R4H_001', now: now);
      expect(result.files, 2);
      expect(result.records, 2);
      expect(result.photos, 2);
      expect(received.map((got) => (body(got)['rows'] as List).length), [1, 1]);
      expect(await pending('eating'), 0);
    });

    test('si falla a mitad, lo ya guardado en Drive queda marcado y lo demás sigue en el móvil', () async {
      var posts = 0;
      DriveUpload.client = script(
        answer: (got) => ++posts == 1
            ? {'ok': true, 'code': 'guardado', 'message': got.params['name']!}
            : {'ok': false, 'code': 'error', 'message': 'Exception: Servicio no disponible'},
      );
      DriveUpload.maxBytes = 10;
      await insertMeal(cachePhoto(List.filled(8, 1)).path);
      await insertMeal(cachePhoto(List.filled(8, 2)).path);

      await expectLater(
        DriveUpload.uploadNew('R4H_001', now: now),
        throwsA(isA<DriveUploadError>().having((e) => e.detail, 'detail', contains('Servicio no disponible'))),
      );
      expect(await pending('eating'), 1);
    });

    test('una foto demasiado grande para el script: su registro va, y la foto sale al exportar a un archivo', () async {
      DriveUpload.client = script();
      DriveUpload.maxBytes = 4;
      await insertMeal(cachePhoto(List.filled(8, 3)).path);

      final result = await DriveUpload.uploadNew('R4H_001', now: now);
      expect(result.records, 1);
      expect(result.photos, 0);
      expect(result.skippedFiles, 1);
      final data = body(received.single);
      expect(data['files'], isEmpty);
      expect((data['skipped_files'] as List).single['field'], 'meal_photo');

      Map<String, dynamic>? exported;
      RecordsExport.saveOverride = (file) async {
        exported = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
        return 'Download/healthy_tracker/prueba.json';
      };
      final saved = await RecordsExport.exportToDownloads('R4H_001', now: now);
      expect(saved.result.photos, 1);
      expect(base64.decode((exported!['files'] as List).single['data'] as String), List.filled(8, 3));
    });

    test('dos envíos a la vez no mandan lo mismo dos veces', () async {
      DriveUpload.client = script();
      await insertSleep();

      final both = await Future.wait([
        DriveUpload.uploadNew('R4H_001', now: now),
        DriveUpload.uploadNew('R4H_001', now: now),
      ]);
      expect(received, hasLength(1));
      expect(identical(both[0], both[1]), isTrue);
    });

    test('el envío automático espera entre intentos, no avisa si falla y no hace nada sin configurar', () async {
      DriveUpload.client = script();
      await insertSleep();
      await DriveUpload.maybeUpload('R4H_001');
      expect(received, hasLength(1));

      await insertSleep();
      await DriveUpload.maybeUpload('R4H_001'); // hace menos de 5 minutos
      expect(received, hasLength(1));
      await DriveUpload.maybeUpload('R4H_001', minInterval: Duration.zero);
      expect(received, hasLength(2));

      DriveUpload.client = MockClient((_) async => throw const SocketException('Network is unreachable'));
      await insertSleep();
      await DriveUpload.maybeUpload('R4H_001', minInterval: Duration.zero);
      expect(DriveUpload.lastError?.message, contains('No hay conexión a internet'));

      DriveUpload.client = script();
      DriveUploadSettings.instance = DriveUploadSettings();
      await DriveUpload.maybeUpload('R4H_001', minInterval: Duration.zero);
      expect(received, hasLength(2));
      expect(await pending('sleeping'), 1);
    });
  });

  group('Probar envío', () {
    test('el script contesta con el nombre de la carpeta, sin guardar nada', () async {
      DriveUpload.client = script(
        answer: (got) => got.params['test'] == '1'
            ? {'ok': true, 'code': 'prueba', 'message': 'Conexión correcta con la carpeta «RUN4HEALTH».'}
            : {'ok': false, 'code': 'nombre', 'message': '?'},
      );
      expect(await DriveUpload.check(url: scriptUrl, key: studyKey), 'Conexión correcta con la carpeta «RUN4HEALTH».');
      expect(received.single.params, {'key': studyKey, 'test': '1'});
      expect(received.single.body, isEmpty);
    });

    test('script sin acceso para «Cualquier usuario», o una dirección que no es la del script', () async {
      DriveUpload.client = MockClient((request) async {
        if (request.method == 'POST') {
          return http.Response('', 302, headers: {'location': 'https://accounts.google.com/v3/signin/identifier?continue=x'});
        }
        fail('No debe seguir a la página de inicio de sesión');
      });
      await expectLater(DriveUpload.check(url: scriptUrl, key: studyKey), failsWith('«Cualquier usuario»'));

      DriveUpload.client = MockClient((_) async => http.Response('<html><body>Página no encontrada</body></html>', 404));
      await expectLater(
        DriveUpload.check(url: 'https://script.google.com/macros/s/AKfycb_prueba/edit', key: studyKey),
        failsWith('termina en /exec'),
      );

      DriveUpload.client = script(answer: (_) => {'ok': false, 'code': 'sin_configurar', 'message': 'Falta poner FOLDER_ID y KEY'});
      await expectLater(DriveUpload.check(url: scriptUrl, key: studyKey), failsWith('FOLDER_ID y KEY'));
    });

    test('la dirección tiene que ser https', () {
      expect(DriveUploadSettings.normalizeUrl('  $scriptUrl \n'), scriptUrl);
      expect(DriveUploadSettings.normalizeUrl('http://script.google.com/macros/s/x/exec'), isNull);
      expect(DriveUploadSettings.normalizeUrl('script.google.com/macros/s/x/exec'), isNull);
    });

    test('el enlace del estudio trae la dirección y la clave', () {
      final link = DriveUploadSettings.parseLink(' $scriptUrl?key=$studyKey\n');
      expect(link?.url, scriptUrl);
      expect(link?.key, studyKey);
      expect(DriveUploadSettings.parseLink('$scriptUrl?authuser=1&key=$studyKey')?.url, '$scriptUrl?authuser=1');
      expect(DriveUploadSettings.parseLink(scriptUrl), isNull);
      expect(DriveUploadSettings.parseLink('http://script.google.com/macros/s/x/exec?key=$studyKey'), isNull);
    });
  });
}
