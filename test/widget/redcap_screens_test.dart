// test/widget/redcap_screens_test.dart

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:healthy_tracker/core/constants/app_config.dart';
import 'package:healthy_tracker/core/database/database_helper.dart';
import 'package:healthy_tracker/core/network/auto_sync.dart';
import 'package:healthy_tracker/core/network/redcap_service.dart';
import 'package:healthy_tracker/core/network/redcap_settings.dart';
import 'package:healthy_tracker/features/home/home_screen.dart';
import 'package:healthy_tracker/features/onboarding/onboarding_screen.dart';
import 'package:healthy_tracker/features/settings/redcap_settings_screen.dart';
import 'package:healthy_tracker/features/settings/study_settings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Token de prueba con la forma de los de REDCap (no es real).
const token = '0123456789ABCDEF0123456789ABCDEF';

/// REDCap longitudinal simulado, con tres eventos.
MockClient longitudinalProject() => MockClient((request) async {
      return switch (request.bodyFields['content']) {
        'project' => http.Response(jsonEncode({'project_title': 'RUN4HEALTH', 'is_longitudinal': 1}), 200),
        'event' => http.Response(
            jsonEncode([
              {'event_name': 'Día 0', 'unique_event_name': 'da_0__visita_inici_arm_1'},
              {'event_name': 'Día 8', 'unique_event_name': 'da_8__visita_final_arm_1'},
              {'event_name': 'Día 15', 'unique_event_name': 'da_15_seguimiento_arm_1'},
            ]),
            200,
          ),
        _ => http.Response('{"error":"?"}', 400),
      };
    });

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    // Base de datos propia: los demás archivos de pruebas corren a la vez.
    await databaseFactory.setDatabasesPath(Directory.systemTemp.createTempSync('redcap_screens_db').path);
  });

  // Aquí se prueba ⟳: que no se adelante el envío automático.
  setUp(() => AutoSync.enabled = false);

  tearDown(() {
    AutoSync.enabled = true;
    RedCapService.client = null;
    RedCapService.lastError = null;
    RedcapSettings.instance = RedcapSettings();
  });

  tearDownAll(() async {
    await DatabaseHelper.instance.close();
  });

  /// Deja correr lo asíncrono real (SQLite) hasta que aparezca [finder].
  Future<void> pumpUntil(WidgetTester tester, Finder finder) async {
    for (var i = 0; i < 80 && finder.evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    }
  }

  /// Abre [screen] encima de una pantalla vacía.
  Future<void> open(WidgetTester tester, Widget screen) async {
    await tester.binding.setSurfaceSize(const Size(800, 2400));
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen)),
              child: const Text('abrir'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
  }

  TextField tokenField(WidgetTester tester) => tester.widget<TextField>(find.byKey(const ValueKey('redcap_token')));

  group('Conexión con REDCap', () {
    testWidgets('sin token dice que todo se queda en el móvil; pegar, probar, elegir eventos y guardar', (tester) async {
      SharedPreferences.setMockInitialValues({});
      RedcapSettings.instance = RedcapSettings(fallbackToken: '');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.getData') return {'text': ' $token '};
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));

      await open(tester, RedcapSettingsScreen(client: longitudinalProject()));
      expect(find.text('Sin REDCap: todo se guarda en este móvil'), findsOneWidget);
      expect(find.byKey(const ValueKey('redcap_forget')), findsNothing);

      // «Pegar» y mostrar u ocultar mientras se escribe.
      await tester.tap(find.byKey(const ValueKey('redcap_token_paste')));
      await tester.pumpAndSettle();
      expect(tokenField(tester).controller!.text, token);
      expect(tokenField(tester).obscureText, isTrue);
      await tester.tap(find.byKey(const ValueKey('redcap_token_visibility')));
      await tester.pump();
      expect(tokenField(tester).obscureText, isFalse);

      // Sin probar, los eventos son texto con los de RUN4HEALTH.
      expect(find.byKey(const ValueKey('redcap_config_event_text')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('redcap_check')));
      await pumpUntil(tester, find.byKey(const ValueKey('redcap_check_ok')));
      expect(find.text('Proyecto: RUN4HEALTH'), findsOneWidget);
      expect(find.byKey(const ValueKey('redcap_config_event_text')), findsNothing);
      expect(find.text('Día 0 · da_0__visita_inici_arm_1'), findsOneWidget);
      expect(find.text('Día 8 · da_8__visita_final_arm_1'), findsOneWidget);

      // Otro evento para los registros, elegido de la lista del proyecto.
      await tester.tap(find.byKey(const ValueKey('redcap_records_event_1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Día 15 · da_15_seguimiento_arm_1').last);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('redcap_save')));
      await tester.pumpAndSettle();
      expect(find.text('abrir'), findsOneWidget);

      final settings = RedcapSettings.instance;
      expect(settings.token, token);
      expect(settings.url, 'https://minerva.ugr.es/api/');
      expect(settings.configEvent, 'da_0__visita_inici_arm_1');
      expect(settings.recordsEvent, 'da_15_seguimiento_arm_1');
      expect(settings.projectTitle, 'RUN4HEALTH');
      expect((await SharedPreferences.getInstance()).getString('redcap_token'), token);
    });

    testWidgets('el token guardado nunca se ve entero; «Cambiar» y «Quitar token»', (tester) async {
      SharedPreferences.setMockInitialValues({'redcap_token': token});
      final settings = RedcapSettings(fallbackToken: '');
      await settings.load();
      RedcapSettings.instance = settings;

      await open(tester, const RedcapSettingsScreen());
      expect(find.text('••••CDEF'), findsOneWidget);
      expect(find.textContaining(token), findsNothing);
      expect(find.text('Los registros se envían a REDCap'), findsOneWidget);

      // «Cambiar» abre un campo vacío: el token anterior no se rellena.
      await tester.tap(find.byKey(const ValueKey('redcap_token_change')));
      await tester.pump();
      expect(tokenField(tester).controller!.text, isEmpty);
      await tester.tap(find.byKey(const ValueKey('redcap_token_keep')));
      await tester.pump();
      expect(find.text('••••CDEF'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('redcap_forget')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('redcap_forget_confirm')));
      await tester.pumpAndSettle();
      expect(settings.hasToken, isFalse);
      expect((await SharedPreferences.getInstance()).getString('redcap_token'), '');
      expect(find.text('Sin REDCap: todo se guarda en este móvil'), findsOneWidget);
      expect(find.byKey(const ValueKey('redcap_token')), findsOneWidget);
    });

    testWidgets('token mal copiado o rechazado: lo explica y no guarda', (tester) async {
      SharedPreferences.setMockInitialValues({});
      RedcapSettings.instance = RedcapSettings(fallbackToken: '');
      final client = MockClient((_) async => http.Response('{"error":"You do not have permissions to use the API"}', 403));
      await open(tester, RedcapSettingsScreen(client: client));

      await tester.enterText(find.byKey(const ValueKey('redcap_token')), 'ABC123');
      await tester.tap(find.byKey(const ValueKey('redcap_save')));
      await tester.pump();
      expect(find.textContaining('este tiene 6'), findsOneWidget);
      expect(RedcapSettings.instance.hasToken, isFalse);

      await tester.enterText(find.byKey(const ValueKey('redcap_token')), token);
      await tester.tap(find.byKey(const ValueKey('redcap_check')));
      await pumpUntil(tester, find.byKey(const ValueKey('redcap_check_error')));
      expect(find.textContaining('ha rechazado el token'), findsOneWidget);
      // Sin prueba correcta, los eventos siguen como texto con los de RUN4HEALTH.
      final configEvent = tester.widget<TextField>(find.byKey(const ValueKey('redcap_config_event_text')));
      expect(configEvent.controller!.text, 'da_0__visita_inici_arm_1');
    });

    testWidgets('servidor que no existe desde esta red: lo dice y enseña el detalle', (tester) async {
      SharedPreferences.setMockInitialValues({});
      RedcapSettings.instance = RedcapSettings(fallbackToken: '');
      final client = MockClient((_) async => throw const SocketException(
            "Failed host lookup: 'redcap.ugr.es'",
            osError: OSError('No address associated with hostname', 7),
          ));
      await open(tester, RedcapSettingsScreen(client: client));

      // La dirección de dentro de la UGR, desde fuera de su red.
      await tester.enterText(find.byKey(const ValueKey('redcap_url')), 'redcap.ugr.es');
      await tester.enterText(find.byKey(const ValueKey('redcap_token')), token);
      await tester.tap(find.byKey(const ValueKey('redcap_check')));
      await pumpUntil(tester, find.byKey(const ValueKey('redcap_check_error')));
      expect(find.textContaining('No se encuentra el servidor redcap.ugr.es'), findsOneWidget);
      expect(find.textContaining('solo exista dentro de la red del centro'), findsOneWidget);
      expect(
        tester.widget<SelectableText>(find.byKey(const ValueKey('redcap_error_detail'))).data,
        "Detalle técnico: Failed host lookup: 'redcap.ugr.es' (No address associated with hostname, errno 7)",
      );
    });

    testWidgets('proyecto clásico: no pide eventos y los guarda vacíos', (tester) async {
      SharedPreferences.setMockInitialValues({});
      RedcapSettings.instance = RedcapSettings(fallbackToken: '');
      final client = MockClient((_) async => http.Response(jsonEncode({'project_title': 'Piloto', 'is_longitudinal': 0}), 200));
      await open(tester, RedcapSettingsScreen(client: client));

      await tester.enterText(find.byKey(const ValueKey('redcap_url')), 'redcap.otro.org');
      await tester.enterText(find.byKey(const ValueKey('redcap_token')), token);
      await tester.tap(find.byKey(const ValueKey('redcap_check')));
      await pumpUntil(tester, find.byKey(const ValueKey('redcap_check_ok')));
      expect(find.text('Este proyecto no tiene eventos: no hace falta elegirlos.'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('redcap_save')));
      await tester.pumpAndSettle();
      final settings = RedcapSettings.instance;
      expect(settings.url, 'https://redcap.otro.org/api/');
      expect(settings.configEvent, isEmpty);
      expect(settings.recordsEvent, isEmpty);
    });
  });

  group('Primer inicio', () {
    AppStudyConfig savedConfig(SharedPreferences prefs) =>
        AppStudyConfig.fromJson(prefs.getString('saved_study_config')!);

    testWidgets('sin REDCap se configura en el móvil, se guarda y abre el tutorial', (tester) async {
      SharedPreferences.setMockInitialValues({'ema_settings': jsonEncode({'enabled': false})});
      RedcapSettings.instance = RedcapSettings(fallbackToken: '');
      await tester.binding.setSurfaceSize(const Size(800, 2400));
      await tester.pumpWidget(const MaterialApp(home: OnboardingScreen()));

      // Las dos conexiones, al mismo nivel y sin conectar.
      expect(find.text('Sin conectar'), findsNWidgets(2));
      expect(find.byKey(const ValueKey('connection_redcap')), findsOneWidget);
      expect(find.byKey(const ValueKey('connection_drive')), findsOneWidget);
      expect(find.text('Sincronizar e Iniciar Estudio'), findsNothing);
      expect(tester.widget<TextField>(find.byKey(const ValueKey('onboarding_devices'))).controller!.text, 'Muñeca, Muslo, Tobillo izquierdo, Tobillo derecho');

      await tester.enterText(find.byKey(const ValueKey('onboarding_id')), 'R4H_007');
      await tester.tap(find.byKey(const ValueKey('onboarding_eating')));
      await tester.pump();
      await tester.enterText(find.byKey(const ValueKey('onboarding_devices')), 'Muñeca, Muslo, Pecho');
      await tester.tap(find.byKey(const ValueKey('onboarding_start_local')));
      await pumpUntil(tester, find.text('Cómo usar la app'));
      await tester.pumpAndSettle();

      final saved = savedConfig(await SharedPreferences.getInstance());
      expect(saved.participantId, 'R4H_007');
      expect(saved.enableEating, isFalse);
      expect(saved.enableNonWear && saved.enableGenericActivity && saved.enableSleeping, isTrue);
      expect(saved.nonWearDevices, ['Muñeca', 'Muslo', 'Pecho']);
      // Sin avisos ni comida, el tutorial empieza por «Me he quitado el dispositivo».
      expect(find.textContaining('Cuándo: cada vez que te quites'), findsOneWidget);
    });

    testWidgets('con REDCap, si no hay conexión, dice por qué', (tester) async {
      SharedPreferences.setMockInitialValues({'ema_settings': jsonEncode({'enabled': false})});
      RedcapSettings.instance = RedcapSettings(fallbackUrl: 'https://redcap.ugr.es/api/', fallbackToken: token);
      RedCapService.client = MockClient((_) async => throw const SocketException("Failed host lookup: 'redcap.ugr.es'"));
      await tester.binding.setSurfaceSize(const Size(800, 2400));
      await tester.pumpWidget(const MaterialApp(home: OnboardingScreen()));

      await tester.enterText(find.byKey(const ValueKey('onboarding_id')), 'R4H_001');
      await tester.tap(find.byKey(const ValueKey('onboarding_fetch')));
      await pumpUntil(tester, find.byKey(const ValueKey('onboarding_without_redcap')));
      expect(find.text('No se pudo conectar con REDCap.'), findsWidgets);
      expect(find.textContaining('No se encuentra el servidor redcap.ugr.es'), findsOneWidget);
      expect(find.textContaining('No se pudo encontrar el registro'), findsNothing);
    });

    testWidgets('con REDCap, si la descarga falla, deja empezar sin REDCap', (tester) async {
      SharedPreferences.setMockInitialValues({'ema_settings': jsonEncode({'enabled': false})});
      RedcapSettings.instance = RedcapSettings(fallbackToken: token);
      RedCapService.client = MockClient((_) async => http.Response('[]', 200)); // el registro no existe
      await tester.binding.setSurfaceSize(const Size(800, 2400));
      await tester.pumpWidget(const MaterialApp(home: OnboardingScreen()));

      expect(find.text('minerva.ugr.es · token ••••CDEF'), findsOneWidget);
      expect(find.text('Sin conectar'), findsOneWidget); // solo Google Drive
      expect(find.text('Iniciar estudio sin REDCap'), findsNothing);

      await tester.enterText(find.byKey(const ValueKey('onboarding_id')), '99');
      await tester.tap(find.byKey(const ValueKey('onboarding_fetch')));
      await pumpUntil(tester, find.byKey(const ValueKey('onboarding_without_redcap')));
      expect(find.textContaining('No se pudo encontrar el registro "99"'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('onboarding_without_redcap')));
      await tester.pump();
      expect(find.textContaining('Los avisos se ajustan después en'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('onboarding_start_local')));
      await pumpUntil(tester, find.text('Cómo usar la app'));
      await tester.pumpAndSettle();

      final saved = savedConfig(await SharedPreferences.getInstance());
      expect(saved.participantId, '99');
      expect(saved.nonWearDevices, ['Muñeca', 'Muslo', 'Tobillo izquierdo', 'Tobillo derecho']);
      expect(saved.enableEating && saved.enableNonWear, isTrue);
    });
  });

  group('Pantalla principal', () {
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

    testWidgets('sincronizar sin REDCap cuenta lo guardado en el móvil y lleva a la conexión', (tester) async {
      SharedPreferences.setMockInitialValues({});
      RedcapSettings.instance = RedcapSettings(fallbackToken: '');
      var calls = 0;
      RedCapService.client = MockClient((_) async {
        calls++;
        return http.Response('{}', 200);
      });
      await tester.runAsync(() async {
        final db = await DatabaseHelper.instance.database;
        for (final table in ['non_wear_logs', 'generic_activity_logs', 'sleeping_logs', 'eating_logs', 'ema_prompts']) {
          await db.delete(table);
        }
        for (final day in [20, 21]) {
          await DatabaseHelper.instance.insertSleepingLog({
            'participant_id': 'R4H_001',
            'sleep_type': 'Sueño Nocturno',
            'start_time': '2026-10-${day - 1}T23:30:00.000',
            'end_time': '2026-10-${day}T07:15:00.000',
            'quality_rating': 4,
            'awakenings': 0,
          });
        }
      });
      await tester.binding.setSurfaceSize(const Size(800, 2400));
      await tester.pumpWidget(MaterialApp(home: HomeScreen(config: config)));

      await tester.tap(find.byKey(const ValueKey('home_sync')));
      await pumpUntil(tester, find.text('Sin conexión con REDCap'));
      expect(find.textContaining('Hay 2 registros guardados en este móvil'), findsOneWidget);
      expect(find.textContaining('→ «Ajustes del estudio» → «Conexiones»'), findsOneWidget);
      expect(calls, 0);

      await tester.tap(find.byKey(const ValueKey('sync_configure')));
      await tester.pumpAndSettle();
      expect(find.byType(StudySettingsScreen), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('connection_redcap')));
      await tester.pumpAndSettle();
      expect(find.byType(RedcapSettingsScreen), findsOneWidget);
    });

    testWidgets('sincronizar sin llegar a REDCap dice por qué y que los registros siguen en el móvil', (tester) async {
      SharedPreferences.setMockInitialValues({});
      RedcapSettings.instance = RedcapSettings(fallbackUrl: 'https://redcap.ugr.es/api/', fallbackToken: token);
      RedCapService.client = MockClient((_) async => throw const SocketException("Failed host lookup: 'redcap.ugr.es'"));
      await tester.runAsync(() async {
        final db = await DatabaseHelper.instance.database;
        for (final table in ['non_wear_logs', 'generic_activity_logs', 'sleeping_logs', 'eating_logs', 'ema_prompts']) {
          await db.delete(table);
        }
        await DatabaseHelper.instance.insertSleepingLog({
          'participant_id': 'R4H_001',
          'sleep_type': 'Sueño Nocturno',
          'start_time': '2026-10-20T23:30:00.000',
          'end_time': '2026-10-21T07:15:00.000',
          'quality_rating': 4,
          'awakenings': 0,
        });
      });
      await tester.binding.setSurfaceSize(const Size(800, 2400));
      await tester.pumpWidget(MaterialApp(home: HomeScreen(config: config)));

      await tester.tap(find.byKey(const ValueKey('home_sync')));
      await pumpUntil(tester, find.byKey(const ValueKey('sync_failed')));
      expect(find.text('No se pudo enviar a REDCap'), findsOneWidget);
      expect(find.textContaining('No se encuentra el servidor redcap.ugr.es'), findsOneWidget);
      expect(find.textContaining('Queda 1 registro guardado en este móvil'), findsOneWidget);
      expect(find.textContaining('Sincronización completada'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('sync_failed_settings')));
      await tester.pumpAndSettle();
      expect(find.byType(RedcapSettingsScreen), findsOneWidget);
    });

    testWidgets('el menú tiene «Ver tutorial», el tema y «Ajustes del estudio» con las dos conexiones', (tester) async {
      SharedPreferences.setMockInitialValues({});
      RedcapSettings.instance = RedcapSettings(fallbackToken: '');
      await tester.binding.setSurfaceSize(const Size(800, 2400));
      await tester.pumpWidget(MaterialApp(home: HomeScreen(config: config)));

      await tester.tap(find.byKey(const ValueKey('home_menu')));
      await tester.pumpAndSettle();
      expect(find.text('Ver tutorial'), findsOneWidget);
      expect(find.text('Tema claro u oscuro'), findsOneWidget);
      expect(find.text('Conexión con REDCap'), findsNothing); // ya no es un punto del menú del participante
      await tester.tap(find.text('Ajustes del estudio'));
      await tester.pumpAndSettle();
      expect(find.byType(StudySettingsScreen), findsOneWidget);
      expect(find.text('R4H_001'), findsOneWidget);
      expect(find.text('REDCap'), findsOneWidget);
      expect(find.text('Google Drive'), findsOneWidget);
      expect(find.text('Sin conectar'), findsNWidgets(2));
      expect(find.textContaining('se guardan solo en este móvil'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('connection_redcap')));
      await tester.pumpAndSettle();
      expect(find.byType(RedcapSettingsScreen), findsOneWidget);
    });
  });
}
