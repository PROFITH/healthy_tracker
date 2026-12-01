// test/widget/home_screen_test.dart

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:healthy_tracker/core/constants/app_config.dart';
import 'package:healthy_tracker/core/database/database_helper.dart';
import 'package:healthy_tracker/core/export/drive_upload.dart';
import 'package:healthy_tracker/core/network/redcap_settings.dart';
import 'package:healthy_tracker/core/theme/app_theme.dart';
import 'package:healthy_tracker/features/ema/ema_config.dart';
import 'package:healthy_tracker/features/forms/eating/eating_form_screen.dart';
import 'package:healthy_tracker/features/forms/non_wear/non_wear_form_screen.dart';
import 'package:healthy_tracker/features/home/home_screen.dart';
import 'package:healthy_tracker/features/settings/study_settings_screen.dart';
import 'package:healthy_tracker/main.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const participant = 'HOME_001';
  final config = AppStudyConfig(
    participantId: participant,
    enableNonWear: true,
    enableGenericActivity: true,
    enableEating: true,
    enableSleeping: true,
    nonWearDevices: const ['Muñeca', 'Muslo'],
    assignedActivities: const [],
    prefilledMeals: const [],
    ema: const EmaConfig.disabled(),
  );

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    // Base de datos propia: los demás archivos de pruebas corren a la vez.
    await databaseFactory.setDatabasesPath(Directory.systemTemp.createTempSync('home_screen_db').path);
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    RedcapSettings.instance = RedcapSettings(fallbackToken: '');
    DriveUploadSettings.instance = DriveUploadSettings();
    AppTheme.mode.value = ThemeMode.system;
    final db = await DatabaseHelper.instance.database;
    for (final table in DatabaseHelper.exportableTables) {
      await db.delete(table, where: 'participant_id = ?', whereArgs: [participant]);
    }
  });

  tearDownAll(() async {
    AppTheme.mode.value = ThemeMode.system;
    await DatabaseHelper.instance.close();
  });

  /// Deja correr lo asíncrono real (SQLite) hasta que aparezca [finder].
  Future<void> pumpUntil(WidgetTester tester, Finder finder) async {
    for (var i = 0; i < 80 && finder.evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    }
  }

  Future<void> openHome(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 2400));
    await tester.pumpWidget(MaterialApp(theme: AppTheme.light(), home: HomeScreen(config: config)));
    await tester.pump();
  }

  testWidgets('la pantalla principal resume lo registrado hoy y abre cada formulario con un toque', (tester) async {
    final now = DateTime.now();
    DateTime at(int hour, int minute) => DateTime(now.year, now.month, now.day, hour, minute);
    await tester.runAsync(() async {
      final helper = DatabaseHelper.instance;
      await helper.insertEatingLog({
        'participant_id': participant,
        'replicated_meal': 'No',
        'image_path': '',
        'start_time': at(9, 0).toIso8601String(),
        'end_time': at(9, 20).toIso8601String(),
        'foods_json': '[]',
      });
      await helper.insertEatingLog({
        'participant_id': participant,
        'replicated_meal': 'No',
        'image_path': '',
        'start_time': at(14, 5).toIso8601String(),
        'end_time': at(14, 35).toIso8601String(),
        'foods_json': '[]',
      });
      await helper.insertSleepingLog({
        'participant_id': participant,
        'sleep_type': 'Sueño Nocturno',
        'start_time': at(23, 30).subtract(const Duration(days: 1)).toIso8601String(),
        'end_time': at(7, 15).toIso8601String(),
        'quality_rating': 4,
        'awakenings': 0,
      });
      await helper.insertNonWearLog({
        'participant_id': participant,
        'devices': 'Muñeca',
        'start_time': at(18, 0).toIso8601String(),
        'end_time': at(18, 30).toIso8601String(),
        'activity_category': 'Deporte',
        'activity_type': 'Deporte',
        'removal_reason': 'Molestia',
      });
      // Ayer no cuenta.
      await helper.insertSleepingLog({
        'participant_id': participant,
        'sleep_type': 'Siesta',
        'start_time': at(15, 0).subtract(const Duration(days: 1)).toIso8601String(),
        'end_time': at(15, 30).subtract(const Duration(days: 1)).toIso8601String(),
        'quality_rating': 3,
        'awakenings': 0,
      });
    });

    await openHome(tester);
    await pumpUntil(tester, find.text('2 comidas'));
    expect(find.byKey(const ValueKey('home_today')), findsOneWidget);
    expect(find.textContaining('Hoy, '), findsOneWidget);
    expect(find.text('2 comidas'), findsOneWidget);
    expect(find.text('1 registro de sueño'), findsOneWidget);
    expect(find.text('1 rato sin dispositivo'), findsOneWidget);
    expect(find.text('Todavía no has registrado nada hoy.'), findsNothing);
    expect(find.text('¿Qué quieres registrar?'), findsOneWidget);
    for (final key in ['home_meal', 'home_sleep', 'home_activity', 'home_non_wear']) {
      expect(find.byKey(ValueKey(key)), findsOneWidget, reason: key);
    }
    expect(find.textContaining('No hace falta esperar a los avisos'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('home_meal')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(EatingFormScreen), findsOneWidget);
    expect(find.text('Registrar comida'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(EatingFormScreen), findsNothing);

    await tester.tap(find.byKey(const ValueKey('home_non_wear')));
    await tester.pumpAndSettle();
    expect(find.byType(NonWearFormScreen), findsOneWidget);
    expect(find.text('Me he quitado el dispositivo'), findsOneWidget);
    expect(find.text('¿Qué te has quitado?'), findsOneWidget);

    // Deja que termine la consulta del resumen que lanzó la vuelta del formulario
    // (sqflite deja un temporizador de 10 s mientras espera) y cierra todo.
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 11));
  });

  testWidgets('sin nada registrado lo dice, y el menú lleva al tema y a los ajustes del estudio', (tester) async {
    await openHome(tester);
    await pumpUntil(tester, find.text('Todavía no has registrado nada hoy.'));
    expect(find.text('Todavía no has registrado nada hoy.'), findsOneWidget);

    // Tema claro u oscuro: se guarda en el teléfono.
    await tester.tap(find.byKey(const ValueKey('home_menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tema claro u oscuro'));
    await tester.pumpAndSettle();
    expect(find.text('Tema de la app'), findsOneWidget);
    expect(find.text('Como el teléfono'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('theme_dark')));
    await tester.pumpAndSettle();
    expect(AppTheme.mode.value, ThemeMode.dark);
    expect((await SharedPreferences.getInstance()).getString(AppTheme.prefsKey), 'dark');
    await tester.tap(find.text('Listo'));
    await tester.pumpAndSettle();
    expect(find.text('Tema de la app'), findsNothing);

    // Ajustes del estudio: participante, conexiones, avisos y exportación.
    await tester.tap(find.byKey(const ValueKey('home_menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ajustes del estudio'));
    await tester.pumpAndSettle();
    expect(find.byType(StudySettingsScreen), findsOneWidget);
    expect(find.byKey(const ValueKey('study_participant')), findsOneWidget);
    expect(find.text(participant), findsOneWidget);
    expect(find.byKey(const ValueKey('connection_redcap_card')), findsOneWidget);
    expect(find.byKey(const ValueKey('connection_drive_card')), findsOneWidget);
    expect(find.text('Desactivados'), findsOneWidget);
    expect(find.byKey(const ValueKey('study_check')), findsOneWidget);
    expect(find.byKey(const ValueKey('study_export')), findsOneWidget);
  });

  testWidgets('la app arranca con el tema guardado y cambia al momento', (tester) async {
    SharedPreferences.setMockInitialValues({AppTheme.prefsKey: 'dark'});
    await AppTheme.load();
    expect(AppTheme.mode.value, ThemeMode.dark);

    await tester.binding.setSurfaceSize(const Size(800, 2400));
    await tester.pumpWidget(HealthyTrackerApp(initialConfig: config, showTutorial: false));
    await tester.pumpAndSettle();
    MaterialApp app() => tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app().themeMode, ThemeMode.dark);
    expect(Theme.of(tester.element(find.byKey(const ValueKey('home_today')))).brightness, Brightness.dark);

    await AppTheme.set(ThemeMode.light);
    await tester.pumpAndSettle();
    expect(app().themeMode, ThemeMode.light);
    expect(Theme.of(tester.element(find.byKey(const ValueKey('home_today')))).brightness, Brightness.light);
  });

  testWidgets('sin formularios activados avisa y se activan en Ajustes del estudio', (tester) async {
    final none = config.withForms(eating: false, sleeping: false, generic: false, nonWear: false);
    await tester.binding.setSurfaceSize(const Size(800, 2400));
    await tester.pumpWidget(MaterialApp(theme: AppTheme.light(), home: HomeScreen(config: none)));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('home_meal')), findsNothing);
    expect(find.byKey(const ValueKey('home_no_forms')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('home_no_forms')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('study_form_eating')));
    await tester.pumpAndSettle();
    final saved = await AppStudyConfig.loadSaved();
    expect(saved?.enableEating, isTrue);
    expect(saved?.enableSleeping, isFalse);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('home_meal')), findsOneWidget);
    expect(find.byKey(const ValueKey('home_no_forms')), findsNothing);
  });

  testWidgets('los dispositivos se cambian en Ajustes del estudio y llegan a «Sin dispositivo»', (tester) async {
    await openHome(tester);
    await tester.tap(find.byKey(const ValueKey('home_menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ajustes del estudio'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('study_devices_edit')));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byKey(const ValueKey('study_devices_field'))).controller!.text, 'Muñeca, Muslo');
    await tester.tap(find.byKey(const ValueKey('study_devices_default')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('study_devices_save')));
    await tester.pumpAndSettle();

    final saved = await AppStudyConfig.loadSaved();
    expect(saved?.nonWearDevices, ['Muñeca', 'Muslo', 'Tobillo izquierdo', 'Tobillo derecho']);
    expect(saved?.removableDevices, hasLength(4)); // Los tobillos no son calzado.
    expect(find.text('Muñeca, Muslo, Tobillo izquierdo, Tobillo derecho'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('home_non_wear')));
    await tester.pumpAndSettle();
    final form = tester.widget<NonWearFormScreen>(find.byType(NonWearFormScreen));
    expect(form.availableDevices, contains('Tobillo derecho'));
  });

  test('la lista escrita a mano se limpia: comas, vacíos y repetidos', () {
    expect(AppStudyConfig.parseDevices(' Muñeca, ,muslo , Muslo, Tobillo izquierdo\nTobillo derecho'),
        ['Muñeca', 'muslo', 'Tobillo izquierdo', 'Tobillo derecho']);
    expect(AppStudyConfig.parseDevices('  '), isEmpty);
  });
}
