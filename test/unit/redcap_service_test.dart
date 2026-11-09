// test/unit/redcap_service_test.dart

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:healthy_tracker/core/database/database_helper.dart';
import 'package:healthy_tracker/core/network/redcap_service.dart';
import 'package:healthy_tracker/core/network/redcap_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Token de prueba con la forma de los de REDCap (no es real).
const token = '0123456789ABCDEF0123456789ABCDEF';

bool _isMultipart(http.Request request) => (request.headers['content-type'] ?? '').startsWith('multipart/');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    // Base de datos propia: los demás archivos de pruebas corren a la vez.
    await databaseFactory.setDatabasesPath(Directory.systemTemp.createTempSync('redcap_service_db').path);
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final db = await DatabaseHelper.instance.database;
    for (final table in ['non_wear_logs', 'generic_activity_logs', 'sleeping_logs', 'eating_logs', 'ema_prompts']) {
      await db.delete(table);
    }
  });

  tearDown(() {
    RedCapService.client = null;
    RedCapService.lastError = null;
    RedcapSettings.instance = RedcapSettings();
  });

  tearDownAll(() async {
    await DatabaseHelper.instance.close();
  });

  Future<void> insertSleep() => DatabaseHelper.instance.insertSleepingLog({
        'participant_id': 'P1',
        'sleep_type': 'Sueño Nocturno',
        'start_time': '2026-10-20T23:30:00.000',
        'end_time': '2026-10-21T07:15:00.000',
        'quality_rating': 4,
        'awakenings': 1,
      });

  Future<void> insertActivityWithVideo() async {
    final video = File('${Directory.systemTemp.createTempSync('redcap_video').path}/sesion.mp4')
      ..writeAsBytesSync([0, 1, 2, 3]);
    await DatabaseHelper.instance.insertGenericActivityLog({
      'participant_id': 'P1',
      'activity_code': '12020',
      'activity_description': 'Trotar, en general, ritmo propio',
      'mets': 7.5,
      'start_time': '2026-10-21T07:30:00.000',
      'end_time': '2026-10-21T08:15:00.000',
      'intensity_likert': 5,
      'borg_rpe': 5,
      'video_path': video.path,
    });
  }

  /// Respuesta de REDCap simulado: sin instancias previas y acepta todo lo
  /// que se envía.
  http.Response accept(http.Request request) {
    if (_isMultipart(request)) return http.Response('', 200);
    final data = request.bodyFields['data'];
    if (data != null) return http.Response(jsonEncode({'count': (jsonDecode(data) as List).length}), 200);
    return http.Response('[]', 200);
  }

  MockClient fakeRedcap(List<http.Request> requests) => MockClient((request) async {
        requests.add(request);
        return accept(request);
      });

  test('sin token no llama a la red y los registros se quedan en el móvil', () async {
    RedcapSettings.instance = RedcapSettings(fallbackToken: '');
    var calls = 0;
    RedCapService.client = MockClient((_) async {
      calls++;
      return http.Response('{"count": 1}', 200);
    });
    await insertSleep();

    final results = await RedCapService.syncAllData('P1');
    expect(results, {'non_wear': 0, 'generic': 0, 'sleeping': 0, 'eating': 0, 'ema': 0, 'bed': 0, 'cooper': 0});
    expect(await RedCapService.syncEmaPrompts('P1'), 0);
    expect(await RedCapService.fetchParticipantConfig('P1'), isNull);
    expect(calls, 0);
    expect(await RedCapService.pendingCounts(), {'non_wear': 0, 'generic': 0, 'sleeping': 1, 'eating': 0, 'ema': 0, 'bed': 0, 'cooper': 0});
  });

  test('proyecto clásico: sin events[0], sin redcap_event_name y sin event al subir archivos', () async {
    final settings = RedcapSettings(fallbackToken: '');
    await settings.save(url: 'https://redcap.ejemplo.es/api/', token: token, configEvent: '', recordsEvent: '');
    RedcapSettings.instance = settings;
    final requests = <http.Request>[];
    RedCapService.client = fakeRedcap(requests);
    await insertSleep();
    await insertActivityWithVideo();

    final results = await RedCapService.syncAllData('P1');
    expect(results['sleeping'], 1);
    expect(results['generic'], 1);

    expect(requests.every((r) => r.url.toString() == 'https://redcap.ejemplo.es/api/'), isTrue);
    final forms = [for (final r in requests) if (!_isMultipart(r)) r.bodyFields];
    expect(forms.every((f) => f['token'] == token && !f.containsKey('events[0]')), isTrue);
    final rows = [
      for (final f in forms)
        if (f['data'] != null) ...(jsonDecode(f['data']!) as List).cast<Map<String, dynamic>>(),
    ];
    expect(rows.map((r) => r['entry_type']), unorderedEquals(['2', '3']));
    expect(rows.any((r) => r.containsKey('redcap_event_name')), isFalse);

    final upload = requests.singleWhere(_isMultipart);
    expect(upload.body, contains('act_video'));
    expect(upload.body, isNot(contains('name="event"')));
    expect(await RedCapService.pendingCounts(), {'non_wear': 0, 'generic': 0, 'sleeping': 0, 'eating': 0, 'ema': 0, 'bed': 0, 'cooper': 0});

    // La configuración del participante se pide también sin evento.
    requests.clear();
    expect(await RedCapService.fetchParticipantConfig('P1'), isNull); // REDCap simulado: registro vacío
    expect(requests.single.bodyFields.containsKey('events[0]'), isFalse);
  });

  test('un registro guardado mientras se envía espera a la siguiente sincronización', () async {
    final settings = RedcapSettings(fallbackToken: '');
    await settings.save(url: 'https://redcap.ejemplo.es/api/', token: token, configEvent: '', recordsEvent: '');
    RedcapSettings.instance = settings;
    await insertSleep();
    RedCapService.client = MockClient((request) async {
      // El participante guarda otro sueño mientras REDCap contesta.
      if (request.bodyFields['data'] != null) await insertSleep();
      return accept(request);
    });

    expect((await RedCapService.syncAllData('P1'))['sleeping'], 1);
    expect((await RedCapService.pendingCounts())['sleeping'], 1, reason: 'el segundo no se envió');

    RedCapService.client = fakeRedcap([]);
    expect((await RedCapService.syncAllData('P1'))['sleeping'], 1);
    expect((await RedCapService.pendingCounts())['sleeping'], 0);
  });

  test('un proyecto sin los campos nuevos del sueño recibe el resto: se reenvía sin ellos', () async {
    final settings = RedcapSettings(fallbackToken: '');
    await settings.save(url: 'https://redcap.ejemplo.es/api/', token: token, configEvent: '', recordsEvent: '');
    RedcapSettings.instance = settings;
    await DatabaseHelper.instance.insertSleepingLog({
      'participant_id': 'P1',
      'sleep_type': 'Sueño Nocturno',
      'start_time': '2026-11-05T23:30:00.000',
      'end_time': '2026-11-06T07:15:00.000',
      'quality_rating': 4,
      'awakenings': -1,
      'devices_missing': 'Muslo',
    });
    final sent = <List<Map<String, dynamic>>>[];
    RedCapService.client = MockClient((request) async {
      final data = request.bodyFields['data'];
      if (data != null) {
        final rows = (jsonDecode(data) as List).cast<Map<String, dynamic>>();
        sent.add(rows);
        if (rows.any((r) => r.containsKey('sleep_devices_on'))) {
          return http.Response(
              '{"error":"The following fields were not found in the project as real data fields: sleep_devices_on, sleep_devices_missing"}',
              400);
        }
      }
      return accept(request);
    });

    expect((await RedCapService.syncAllData('P1'))['sleeping'], 1);
    expect(sent, hasLength(2));
    expect(sent.first.single['sleep_devices_on'], '0');
    expect(sent.first.single['sleep_devices_missing'], 'Muslo');
    expect(sent.first.single['sleep_interruptions'], '');
    expect(sent.last.single.containsKey('sleep_devices_on'), isFalse);
    expect(RedCapService.lastError, isNull);
    expect((await RedCapService.pendingCounts())['sleeping'], 0);
  });

  test('proyecto longitudinal: cada fila y cada archivo llevan su evento', () async {
    final settings = RedcapSettings(fallbackToken: '');
    await settings.save(
      url: 'https://redcap.ugr.es/api/',
      token: token,
      configEvent: RedcapSettings.defaultConfigEvent,
      recordsEvent: RedcapSettings.defaultRecordsEvent,
    );
    RedcapSettings.instance = settings;
    final requests = <http.Request>[];
    RedCapService.client = fakeRedcap(requests);
    await insertActivityWithVideo();

    expect((await RedCapService.syncAllData('P1'))['generic'], 1);
    final forms = [for (final r in requests) if (!_isMultipart(r)) r.bodyFields];
    expect(forms.first['events[0]'], 'da_8__visita_final_arm_1');
    final rows = (jsonDecode(forms.last['data']!) as List).cast<Map<String, dynamic>>();
    expect(rows.single['redcap_event_name'], 'da_8__visita_final_arm_1');
    expect(requests.singleWhere(_isMultipart).body, contains('da_8__visita_final_arm_1'));
  });

  test('sin conexión no envía nada, guarda el motivo y los registros se quedan en el móvil', () async {
    // La dirección de dentro de la UGR, desde fuera de su red.
    RedcapSettings.instance = RedcapSettings(fallbackUrl: 'https://redcap.ugr.es/api/', fallbackToken: token);
    RedCapService.client = MockClient((_) async => throw const SocketException("Failed host lookup: 'redcap.ugr.es'"));
    await insertSleep();

    expect(await RedCapService.syncAllData('P1'), {'non_wear': 0, 'generic': 0, 'sleeping': 0, 'eating': 0, 'ema': 0, 'bed': 0, 'cooper': 0});
    expect(RedCapService.lastError?.message, contains('No se encuentra el servidor redcap.ugr.es'));
    expect(RedCapService.lastError?.detail, contains('Failed host lookup'));
    expect((await RedCapService.pendingCounts())['sleeping'], 1);

    // Con conexión se envía y el motivo anterior desaparece.
    RedCapService.client = fakeRedcap([]);
    expect((await RedCapService.syncAllData('P1'))['sleeping'], 1);
    expect(RedCapService.lastError, isNull);
  });

  test('si REDCap no dice cuál es la última instancia, no envía nada para no sobrescribir las que hay', () async {
    RedcapSettings.instance = RedcapSettings(fallbackToken: token);
    final imports = <String>[];
    RedCapService.client = MockClient((request) async {
      final data = request.bodyFields['data'];
      if (data != null) {
        imports.add(data);
        return http.Response(jsonEncode({'count': (jsonDecode(data) as List).length}), 200);
      }
      return http.Response('Service Unavailable', 503); // la consulta de instancias
    });
    await insertSleep();

    expect((await RedCapService.syncAllData('P1'))['sleeping'], 0);
    expect(imports, isEmpty);
    expect(RedCapService.lastError?.message, contains('503'));
    expect((await RedCapService.pendingCounts())['sleeping'], 1);
  });

  test('si falla la descarga de la configuración, dice por qué', () async {
    RedcapSettings.instance = RedcapSettings(fallbackToken: token);
    RedCapService.client = MockClient((_) async => http.Response('<html><h1>Forbidden</h1></html>', 403));
    expect(await RedCapService.fetchParticipantConfig('P1'), isNull);
    expect(RedCapService.lastError?.message, contains('antes de llegar a REDCap'));

    // Un registro que no existe no es un fallo de conexión.
    RedCapService.client = MockClient((_) async => http.Response('[]', 200));
    expect(await RedCapService.fetchParticipantConfig('P1'), isNull);
    expect(RedCapService.lastError, isNull);
  });
}
