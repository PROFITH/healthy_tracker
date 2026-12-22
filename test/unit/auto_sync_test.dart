// test/unit/auto_sync_test.dart

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:healthy_tracker/core/constants/app_config.dart';
import 'package:healthy_tracker/core/database/database_helper.dart';
import 'package:healthy_tracker/core/export/drive_upload.dart';
import 'package:healthy_tracker/core/network/auto_sync.dart';
import 'package:healthy_tracker/core/network/redcap_service.dart';
import 'package:healthy_tracker/core/network/redcap_settings.dart';
import 'package:healthy_tracker/core/network/sync_lock.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Token de prueba con la forma de los de REDCap (no es real).
const token = '0123456789ABCDEF0123456789ABCDEF';

/// REDCap simulado que guarda las filas por instancia, como el de verdad.
class FakeRedcap {
  final rows = <int, Map<String, dynamic>>{};
  final photos = <String>[];
  int imports = 0;

  /// Guarda las filas pero la respuesta no llega al móvil.
  bool loseAnswer = false;
  bool photosFail = false;

  /// REDCap contesta al archivo, pero lo rechaza.
  int photoStatus = 200;

  /// El siguiente envío espera a que se complete.
  Completer<void>? hold;

  MockClient get client => MockClient((request) async {
        if ((request.headers['content-type'] ?? '').startsWith('multipart/')) {
          if (photosFail) throw const SocketException('sin red');
          photos.add(RegExp(r'name="repeat_instance"\s+(\d+)').firstMatch(request.body)!.group(1)!);
          return http.Response('', photoStatus);
        }
        final data = request.bodyFields['data'];
        if (data == null) {
          return http.Response.bytes(
            utf8.encode(jsonEncode([
              for (final e in rows.entries) {...e.value, 'redcap_repeat_instance': e.key},
            ])),
            200,
          );
        }
        await hold?.future;
        imports++;
        final sent = (jsonDecode(data) as List).cast<Map<String, dynamic>>();
        for (final row in sent) {
          rows[row['redcap_repeat_instance'] as int] = row;
        }
        if (loseAnswer) throw const SocketException('se cortó la conexión');
        return http.Response(jsonEncode({'count': sent.length}), 200);
      });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeRedcap redcap;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    await databaseFactory.setDatabasesPath(Directory.systemTemp.createTempSync('auto_sync_db').path);
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'saved_study_config': AppStudyConfig.defaultConfig('R4H001').toJson(),
    });
    final db = await DatabaseHelper.instance.database;
    for (final table in DatabaseHelper.exportableTables) {
      await db.delete(table);
    }
    redcap = FakeRedcap();
    RedCapService.client = redcap.client;
    RedcapSettings.instance = RedcapSettings(fallbackToken: token);
    AutoSync.reset();
  });

  tearDown(() {
    RedCapService.client = null;
    RedCapService.lastError = null;
    RedcapSettings.instance = RedcapSettings();
    DriveUploadSettings.instance = DriveUploadSettings();
  });

  tearDownAll(() async => DatabaseHelper.instance.close());

  Future<void> insertSleep({int quality = 4}) => DatabaseHelper.instance.insertSleepingLog({
        'participant_id': 'R4H001',
        'sleep_type': 'Sueño Nocturno',
        'start_time': '2026-12-20T23:30:00.000',
        'end_time': '2026-12-21T07:15:00.000',
        'quality_rating': quality,
        'awakenings': -1,
      });

  Future<void> insertMeal() async {
    final photo = File('${Directory.systemTemp.createTempSync('meal').path}/plato.jpg')..writeAsBytesSync([1, 2, 3]);
    await DatabaseHelper.instance.insertEatingLog({
      'participant_id': 'R4H001',
      'meal_type': 'Cena',
      'replicated_meal': '',
      'start_time': '2026-12-21T21:30:00.000',
      'end_time': '2026-12-21T22:00:00.000',
      'image_path': photo.path,
      'foods_json': '[{"name":"Lentejas","energy_kcal":350}]',
      'notes': 'Con ñ y "comillas"',
    });
  }

  Future<int> pending() async => (await RedCapService.pendingCounts()).values.fold<int>(0, (a, b) => a + b);

  test('envía sin pulsar ⟳, guarda la hora y no repite antes de tiempo', () async {
    await insertSleep();
    await AutoSync.maybeSend('R4H001');
    expect(redcap.rows.keys, [1]);
    expect(await pending(), 0);
    expect(RedcapSettings.instance.lastSent, isNotNull);

    await insertMeal();
    await AutoSync.maybeSend('R4H001'); // hace un momento del anterior
    expect(redcap.imports, 1);
    await AutoSync.maybeSend('R4H001', minInterval: Duration.zero);
    expect(redcap.rows.keys, [1, 2]);
    expect(redcap.photos, ['2']);
  });

  test('sin conexión configurada no llama a la red', () async {
    RedcapSettings.instance = RedcapSettings(fallbackToken: '');
    await insertSleep();
    await AutoSync.maybeSend('R4H001');
    expect(await AutoSync.runScheduled(), isTrue);
    expect(redcap.imports, 0);
    expect(await pending(), 1);
  });

  test('el envío programado usa el participante guardado y dice si hay que repetirlo', () async {
    await insertSleep();
    redcap.loseAnswer = true;
    expect(await AutoSync.runScheduled(), isFalse);
    redcap.loseAnswer = false;
    expect(await AutoSync.runScheduled(), isTrue);
    expect(redcap.rows.values.single['record_id'], 'R4H001');
  });

  test('si la respuesta se pierde, el siguiente envío no duplica', () async {
    redcap.rows[1] = {'record_id': 'R4H001', 'entry_type': '2', 'act_start': '2026-12-20 10:00:00'};
    await insertSleep();
    await insertMeal();
    redcap.loseAnswer = true;
    await RedCapService.syncAllData('R4H001');
    expect(await pending(), 2);
    expect(redcap.rows.keys, [1, 2, 3]);

    redcap.loseAnswer = false;
    await RedCapService.syncAllData('R4H001');
    expect(await pending(), 0);
    expect(redcap.rows.keys, [1, 2, 3]);
    expect(redcap.rows[1]!['entry_type'], '2');
  });

  test('un registro con las mismas horas y otro contenido no pisa al anterior', () async {
    await insertSleep();
    await RedCapService.syncAllData('R4H001');
    await insertSleep(quality: 2);
    await RedCapService.syncAllData('R4H001');
    expect(redcap.rows.values.map((r) => r['sleep_quality']), ['4', '2']);
  });

  test('una foto que no llega por la red se vuelve a enviar a su misma instancia', () async {
    await insertMeal();
    redcap.photosFail = true;
    expect((await RedCapService.syncAllData('R4H001'))['eating'], 0);
    expect(await pending(), 1);

    redcap.photosFail = false;
    expect((await RedCapService.syncAllData('R4H001'))['eating'], 1);
    expect(redcap.rows.keys, [1]);
    expect(redcap.photos, ['1']);
    expect(await pending(), 0);
  });

  test('una foto que REDCap rechaza no se repite sin fin', () async {
    redcap.photoStatus = 400;
    await insertMeal();
    await RedCapService.syncAllData('R4H001');
    expect(redcap.photos, ['1']);
    expect(await pending(), 0);
  });

  test('⟳ durante un envío automático espera al mismo, sin enviar dos veces', () async {
    await insertSleep();
    redcap.hold = Completer<void>();
    final first = RedCapService.syncAllData('R4H001');
    final second = RedCapService.syncAllData('R4H001');
    redcap.hold!.complete();
    expect(await first, await second);
    expect(redcap.imports, 1);
  });

  group('un solo envío entre isolates', () {
    test('espera a que acabe el otro', () async {
      final ready = ReceivePort();
      await Isolate.spawn(_holdLock, ready.sendPort);
      await ready.first;
      final watch = Stopwatch()..start();
      await SyncLock.run(() async {});
      expect(watch.elapsedMilliseconds, greaterThan(500));
      expect(IsolateNameServer.lookupPortByName(SyncLock.portName), isNull);
    });

    test('si el otro se paró a medias, no se queda esperando', () async {
      final dead = ReceivePort();
      IsolateNameServer.registerPortWithName(dead.sendPort, SyncLock.portName);
      dead.close();
      expect(await SyncLock.run(() async => 7), 7);
    });
  });
}

Future<void> _holdLock(SendPort ready) => SyncLock.run(() async {
      ready.send(true);
      await Future<void>.delayed(const Duration(seconds: 1));
    });
