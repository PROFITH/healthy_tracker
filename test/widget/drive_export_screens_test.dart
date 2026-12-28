// test/widget/drive_export_screens_test.dart

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:healthy_tracker/core/constants/app_config.dart';
import 'package:healthy_tracker/core/database/database_helper.dart';
import 'package:healthy_tracker/core/export/drive_upload.dart';
import 'package:healthy_tracker/core/export/records_export.dart';
import 'package:healthy_tracker/core/network/redcap_service.dart';
import 'package:healthy_tracker/core/network/redcap_settings.dart';
import 'package:healthy_tracker/core/storage/app_files.dart';
import 'package:healthy_tracker/features/home/home_screen.dart';
import 'package:healthy_tracker/features/settings/drive_upload_screen.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Dirección, clave y token de prueba (no son reales).
const scriptUrl = 'https://script.google.com/macros/s/AKfycb_prueba/exec';
const studyKey = '0123456789abcdef0123456789abcdef';
const token = '0123456789ABCDEF0123456789ABCDEF';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final config = AppStudyConfig(
    participantId: 'R4H_001',
    enableNonWear: true,
    enableGenericActivity: true,
    enableEating: true,
    enableSleeping: true,
    nonWearDevices: const ['Muñeca', 'Muslo'],
    assignedActivities: const [],
    prefilledMeals: const [],
  );
  late List<Map<String, String>> posts;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    // Base de datos propia: los demás archivos de pruebas corren a la vez.
    await databaseFactory.setDatabasesPath(Directory.systemTemp.createTempSync('drive_export_db').path);
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppFiles.baseOverride = Directory.systemTemp.createTempSync('drive_export_app');
    posts = [];
    DriveUpload.reset();
    DriveUploadSettings.instance = DriveUploadSettings();
    RedcapSettings.instance = RedcapSettings(fallbackToken: '');
  });

  tearDown(() {
    AppFiles.baseOverride = null;
    RecordsExport.saveOverride = null;
    DriveUpload.client = null;
    DriveUpload.reset();
    DriveUploadSettings.instance = DriveUploadSettings();
    RedCapService.client = null;
    RedCapService.lastError = null;
    RedcapSettings.instance = RedcapSettings();
  });

  tearDownAll(() async {
    await DatabaseHelper.instance.close();
  });

  /// Script de Google simulado: redirección al POST y respuesta con GET.
  MockClient script({Map<String, Object> Function(Map<String, String> params)? answer}) {
    Map<String, Object>? pending;
    return MockClient((request) async {
      if (request.method == 'POST') {
        posts.add(request.url.queryParameters);
        pending = answer?.call(request.url.queryParameters) ??
            {'ok': true, 'code': 'guardado', 'message': request.url.queryParameters['name'] ?? ''};
        return http.Response('', 302, headers: {'location': 'https://script.googleusercontent.com/macros/echo?k=1'});
      }
      return http.Response(jsonEncode(pending), 200, headers: {'content-type': 'application/json; charset=utf-8'});
    });
  }

  /// Deja correr lo asíncrono real (SQLite) mientras se cumpla [waiting].
  Future<void> pumpWhile(WidgetTester tester, bool Function() waiting) async {
    for (var i = 0; i < 80 && waiting(); i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    }
  }

  Future<void> pumpUntil(WidgetTester tester, Finder finder) => pumpWhile(tester, () => finder.evaluate().isEmpty);

  Future<void> resetRecords(WidgetTester tester, {int sleeps = 1}) => tester.runAsync(() async {
        final db = await DatabaseHelper.instance.database;
        for (final table in DatabaseHelper.exportableTables) {
          await db.delete(table);
        }
        for (var day = 1; day <= sleeps; day++) {
          await insertSleep(day);
        }
      });

  Future<void> openHome(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 2400));
    await tester.pumpWidget(MaterialApp(home: HomeScreen(config: config)));
  }

  /// Menú → «Ajustes del estudio» → «Conectar» en la tarjeta de Google Drive.
  Future<void> openDrive(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('home_menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ajustes del estudio'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('connection_drive_card')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('connection_drive')));
    await tester.pumpAndSettle();
  }

  group('Conexión con Google Drive', () {
    testWidgets('pegar la dirección y la clave, probar y guardar', (tester) async {
      DriveUpload.client = script(
        answer: (params) => params['key'] == studyKey
            ? {'ok': true, 'code': 'prueba', 'message': 'Conexión correcta con la carpeta «RUN4HEALTH».'}
            : {'ok': false, 'code': 'clave', 'message': 'La clave no es la de este estudio.'},
      );
      await openHome(tester);
      await openDrive(tester);
      expect(find.byType(DriveUploadScreen), findsOneWidget);
      expect(find.text('Conexión con Google Drive'), findsOneWidget);

      await tester.enterText(find.byKey(const ValueKey('drive_url')), scriptUrl);
      await tester.enterText(find.byKey(const ValueKey('drive_key')), 'abcdefabcdefabcdefabcdef');
      await tester.tap(find.byKey(const ValueKey('drive_check')));
      await pumpUntil(tester, find.byKey(const ValueKey('drive_check_error')));
      expect(find.text('El script no acepta esta clave: comprueba que es la del estudio.'), findsOneWidget);

      await tester.enterText(find.byKey(const ValueKey('drive_key')), studyKey);
      await tester.pump();
      expect(find.byKey(const ValueKey('drive_check_error')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('drive_check')));
      await pumpUntil(tester, find.byKey(const ValueKey('drive_check_ok')));
      expect(find.text('Conexión correcta con la carpeta «RUN4HEALTH».'), findsOneWidget);
      expect(posts.map((params) => params['test']), ['1', '1']);

      await tester.tap(find.byKey(const ValueKey('drive_save')));
      await tester.pumpAndSettle();
      expect(find.byType(DriveUploadScreen), findsNothing);
      expect(find.text('Conectado · aún no se ha enviado nada'), findsOneWidget);
      expect(find.text('Cambiar'), findsOneWidget);
      expect(find.textContaining('salen solos a Google Drive'), findsOneWidget);
      expect(DriveUploadSettings.instance.url, scriptUrl);
      expect(DriveUploadSettings.instance.key, studyKey);
      expect((await SharedPreferences.getInstance()).getString('drive_upload_url'), scriptUrl);
    });

    testWidgets('pegar el enlace del estudio rellena la dirección y la clave', (tester) async {
      await openHome(tester);
      await openDrive(tester);
      expect(find.byKey(const ValueKey('drive_scan')), findsOneWidget);

      await tester.enterText(find.byKey(const ValueKey('drive_url')), '$scriptUrl?key=$studyKey');
      await tester.pump();
      expect(tester.widget<TextField>(find.byKey(const ValueKey('drive_url'))).controller!.text, scriptUrl);
      expect(tester.widget<TextField>(find.byKey(const ValueKey('drive_key'))).controller!.text, studyKey);
    });

    testWidgets('sin la dirección o la clave completas no deja probar ni guardar', (tester) async {
      DriveUpload.client = script();
      await openHome(tester);
      await openDrive(tester);

      await tester.enterText(find.byKey(const ValueKey('drive_url')), 'script.google.com/macros/s/x/exec');
      await tester.enterText(find.byKey(const ValueKey('drive_key')), studyKey);
      await tester.tap(find.byKey(const ValueKey('drive_check')));
      await tester.pump();
      expect(find.textContaining('empieza por https://'), findsOneWidget);

      await tester.enterText(find.byKey(const ValueKey('drive_url')), scriptUrl);
      await tester.enterText(find.byKey(const ValueKey('drive_key')), 'corta');
      await tester.tap(find.byKey(const ValueKey('drive_save')));
      await tester.pump();
      expect(find.text('Pega la clave del estudio (la del script).'), findsOneWidget);
      expect(DriveUploadSettings.instance.isConfigured, isFalse);
      expect(posts, isEmpty);
    });
  });

  group('Pantalla principal', () {
    testWidgets('con el envío a Google Drive, lo nuevo sale al abrir la app y con ⟳, y nada va a REDCap', (tester) async {
      RedcapSettings.instance = RedcapSettings(fallbackUrl: 'https://minerva.ugr.es/api/', fallbackToken: token);
      var redcapCalls = 0;
      RedCapService.client = MockClient((_) async {
        redcapCalls++;
        return http.Response('{}', 200);
      });
      DriveUpload.client = script();
      await tester.runAsync(() => DriveUploadSettings.instance.save(url: scriptUrl, key: studyKey));
      await resetRecords(tester);

      await openHome(tester);
      await pumpWhile(tester, () => DriveUploadSettings.instance.lastSent == null);
      expect(posts, hasLength(1));
      expect(posts.single['participant'], 'R4H_001');

      await resetRecords(tester, sleeps: 2);
      await tester.tap(find.byKey(const ValueKey('home_sync')));
      await pumpUntil(tester, find.text('Enviados a Google Drive: 2 registros.'));
      expect(find.text('Enviados a Google Drive: 2 registros.'), findsOneWidget);
      expect(posts, hasLength(2));
      expect(redcapCalls, 0);
    });

    testWidgets('si no llega a Google Drive, ⟳ dice por qué y que los registros siguen en el móvil', (tester) async {
      DriveUpload.client = MockClient((_) async => throw const SocketException("Failed host lookup: 'script.google.com'"));
      await tester.runAsync(() => DriveUploadSettings.instance.save(url: scriptUrl, key: studyKey));
      await resetRecords(tester);

      await openHome(tester);
      await pumpWhile(tester, () => DriveUpload.lastError == null);
      await tester.tap(find.byKey(const ValueKey('home_sync')));
      await pumpUntil(tester, find.byKey(const ValueKey('drive_failed')));
      expect(find.textContaining('No hay conexión a internet'), findsOneWidget);
      expect(find.textContaining('Queda 1 registro guardado en este móvil'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('drive_failed_settings')));
      await tester.pumpAndSettle();
      expect(find.byType(DriveUploadScreen), findsOneWidget);
    });

    testWidgets('«Exportar registros a un archivo» guarda lo pendiente en Descargas y dice dónde', (tester) async {
      String? savedAs;
      RecordsExport.saveOverride = (file) async {
        savedAs = file.uri.pathSegments.last;
        return 'Download/healthy_tracker/$savedAs';
      };
      await resetRecords(tester, sleeps: 2);

      await openHome(tester);
      await tester.tap(find.byKey(const ValueKey('home_menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ajustes del estudio'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('study_export')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('export_confirm')));
      await pumpUntil(tester, find.byKey(const ValueKey('export_result')));
      expect(find.text('Archivo guardado'), findsOneWidget);
      expect(savedAs, startsWith('healthy_tracker_R4H_001_'));
      expect(find.textContaining('2 registros, en:\n\nDownload/healthy_tracker/$savedAs'), findsOneWidget);

      // Ya no cuentan como pendientes para ⟳.
      final left = await tester.runAsync(RedCapService.pendingCounts);
      expect(left!['sleeping'], 0);
    });
  });
}

Future<int> insertSleep(int day) => DatabaseHelper.instance.insertSleepingLog({
      'participant_id': 'R4H_001',
      'sleep_type': 'Sueño Nocturno',
      'start_time': '2026-10-${(19 + day).toString().padLeft(2, '0')}T23:30:00.000',
      'end_time': '2026-10-${(20 + day).toString().padLeft(2, '0')}T07:15:00.000',
      'quality_rating': 4,
      'awakenings': 0,
    });
