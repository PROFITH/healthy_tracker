// test/widget/forms_test.dart

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:healthy_tracker/core/constants/app_config.dart';
import 'package:healthy_tracker/core/database/database_helper.dart';
import 'package:healthy_tracker/features/forms/eating/eating_form_screen.dart';
import 'package:healthy_tracker/features/forms/non_wear/non_wear_form_screen.dart';
import 'package:healthy_tracker/features/forms/sleeping/phone_use.dart';
import 'package:healthy_tracker/features/forms/sleeping/sleeping_form_screen.dart';

/// JPEG mínimo con la hora de la foto en el EXIF.
Uint8List jpegTakenAt(DateTime t) {
  String two(int v) => v.toString().padLeft(2, '0');
  final text = '${t.year}:${two(t.month)}:${two(t.day)} ${two(t.hour)}:${two(t.minute)}:${two(t.second)}';
  final tiff = BytesBuilder();
  void u16(int v) => tiff.add([v & 0xFF, (v >> 8) & 0xFF]);
  void u32(int v) => tiff.add([v & 0xFF, (v >> 8) & 0xFF, (v >> 16) & 0xFF, (v >> 24) & 0xFF]);
  tiff.add('II'.codeUnits);
  u16(42);
  u32(8);
  u16(1);
  u16(0x8769);
  u16(4);
  u32(1);
  u32(26);
  u32(0);
  u16(1);
  u16(0x9003);
  u16(2);
  u32(20);
  u32(44);
  u32(0);
  tiff.add([...text.codeUnits, 0]);
  final body = [...'Exif'.codeUnits, 0, 0, ...tiff.toBytes()];
  final size = body.length + 2;
  return Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE1, size >> 8, size & 0xFF, ...body, 0xFF, 0xD9]);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    // Base de datos propia: los demás archivos de pruebas corren a la vez.
    await databaseFactory.setDatabasesPath(Directory.systemTemp.createTempSync('forms_db').path);
  });

  tearDownAll(() async {
    await DatabaseHelper.instance.close();
  });

  /// Deja correr las consultas de SQLite (reales) hasta que aparezca [finder].
  Future<void> pumpUntil(WidgetTester tester, Finder finder) async {
    for (var i = 0; i < 80 && finder.evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    }
  }

  /// Abre [form] encima de una pantalla vacía, como desde la pantalla principal.
  Future<void> open(WidgetTester tester, Widget form) async {
    await tester.binding.setSurfaceSize(const Size(800, 2400));
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => form)),
              child: const Text('abrir'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('abrir'));
    // Sin pumpAndSettle: el indicador de carga gira hasta que llegan los datos.
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  group('Me he quitado el dispositivo', () {
    const participant = 'FORM_NON_WEAR';

    setUp(() async {
      final db = await DatabaseHelper.instance.database;
      await db.delete('non_wear_logs', where: 'participant_id = ?', whereArgs: [participant]);
    });

    testWidgets('opciones a un toque con rótulos claros; guarda los valores de REDCap', (tester) async {
      await open(tester, const NonWearFormScreen(participantId: participant, availableDevices: ['Muñeca', 'Muslo']));
      expect(find.text('¿Qué te has quitado?'), findsOneWidget);
      expect(find.text('Sentado o tumbado'), findsOneWidget);
      expect(find.text('La actividad lo exigía (ducha, piscina...)'), findsOneWidget);
      // Nada viene marcado y el esfuerzo solo se pregunta si se movió.
      ChoiceChip chip(String key) => tester.widget<ChoiceChip>(find.byKey(ValueKey(key)));
      expect(chip('non_wear_activity_Sentado / Tumbado').selected, isFalse);
      expect(chip('non_wear_reason_Obligado por la actividad').selected, isFalse);
      expect(find.text('¿Cuánto esfuerzo te supuso?'), findsNothing);

      // Sin dispositivo marcado no guarda y lo dice.
      await tester.tap(find.byKey(const ValueKey('non_wear_save')));
      await tester.pump();
      expect(find.text('Marca qué dispositivo te has quitado.'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('non_wear_device_1')));
      await tester.tap(find.byKey(const ValueKey('non_wear_activity_Deporte')));
      await tester.pump();
      expect(find.text('¿Cuánto esfuerzo te supuso?'), findsOneWidget);
      expect(find.text('Toca la barra para elegir'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('non_wear_save')));
      await tester.pump();
      expect(find.text('Indica cuánto esfuerzo te supuso.'), findsOneWidget);
      await tester.tap(find.byType(Slider));
      await tester.pump();
      expect(find.text('5 · Algo intenso'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('non_wear_save')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Marca por qué te lo quitaste.'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('non_wear_reason_Molestia')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('non_wear_save')));
      await pumpUntil(tester, find.text('abrir'));

      final rows = await tester.runAsync(() async => (await DatabaseHelper.instance.database)
          .query('non_wear_logs', where: 'participant_id = ?', whereArgs: [participant]));
      expect(rows, hasLength(1));
      final row = rows!.single;
      expect(row['devices'], 'Muslo');
      expect(row['activity_type'], 'Deporte');
      expect(row['removal_reason'], 'Molestia');
      expect(row['intensity_likert'], 5); // el centro de la barra
      final end = DateTime.parse(row['end_time'] as String);
      expect(DateTime.parse(row['start_time'] as String), end.subtract(const Duration(minutes: 60)));
    });

    testWidgets('con un solo dispositivo ya viene marcado', (tester) async {
      await open(tester, const NonWearFormScreen(participantId: participant, availableDevices: ['Muñeca']));
      expect(find.text('Dispositivo'), findsOneWidget);
      expect(tester.widget<FilterChip>(find.byKey(const ValueKey('non_wear_device_0'))).selected, isTrue);
    });
  });

  group('Registro de sueño', () {
    const participant = 'FORM_SLEEP';

    setUp(() async {
      final db = await DatabaseHelper.instance.database;
      await db.delete('sleeping_logs', where: 'participant_id = ?', whereArgs: [participant]);
    });

    testWidgets('propone el último bloqueo y el primer desbloqueo y guarda esas horas', (tester) async {
      final now = DateTime(2026, 10, 21, 8, 0);
      List<PhoneEvent> use(DateTime a, DateTime b) => [PhoneEvent(a, 'unlock'), PhoneEvent(b, 'off'), PhoneEvent(b, 'lock')];
      final events = [
        ...use(DateTime(2026, 10, 20, 22, 0), DateTime(2026, 10, 20, 23, 42)),
        ...use(DateTime(2026, 10, 21, 7, 5), DateTime(2026, 10, 21, 7, 20)),
      ];
      await open(
        tester,
        SleepingFormScreen(participantId: participant, now: () => now, phoneEvents: (_, _) async => events),
      );
      await pumpUntil(tester, find.byKey(const ValueKey('sleep_source_phone')));

      expect(find.text('Me acosté  23:42'), findsOneWidget);
      expect(find.text('Me desperté  07:05'), findsOneWidget);
      expect(find.textContaining('mar 20/10) → '), findsOneWidget); // de la víspera a hoy
      expect(find.byKey(const ValueKey('sleep_phone_permission')), findsNothing);

      // Sin estrellas no guarda.
      await tester.tap(find.byKey(const ValueKey('sleep_save')));
      await tester.pump();
      expect(find.text('Toca las estrellas para decir qué tal has dormido.'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('sleep_star_4')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('sleep_save')));
      await pumpUntil(tester, find.text('abrir'));
      final rows = await tester.runAsync(() async => (await DatabaseHelper.instance.database)
          .query('sleeping_logs', where: 'participant_id = ?', whereArgs: [participant]));
      expect(rows, hasLength(1));
      expect(DateTime.parse(rows!.single['start_time'] as String), DateTime(2026, 10, 20, 23, 42));
      expect(DateTime.parse(rows.single['end_time'] as String), DateTime(2026, 10, 21, 7, 5));
      expect(rows.single['sleep_type'], 'Sueño Nocturno');
      expect(rows.single['quality_rating'], 4);
      expect(rows.single['awakenings'], -1);
    });

    testWidgets('pregunta si lleva puestos los dispositivos (sin el calzado) y confirma las horas de ejemplo',
        (tester) async {
      SharedPreferences.setMockInitialValues({
        'saved_study_config': AppStudyConfig(
          participantId: participant,
          enableNonWear: true,
          enableGenericActivity: true,
          enableEating: true,
          enableSleeping: true,
          nonWearDevices: const ['Muñeca', 'Muslo', 'Zapatillas'],
          assignedActivities: const [],
          prefilledMeals: const [],
        ).toJson(),
      });
      addTearDown(() => SharedPreferences.setMockInitialValues({}));
      final now = DateTime(2026, 10, 21, 9, 30);
      await open(
        tester,
        SleepingFormScreen(participantId: participant, now: () => now, phoneEvents: (_, _) async => null),
      );
      await pumpUntil(tester, find.byKey(const ValueKey('sleep_devices_all')));
      await tester.tap(find.byKey(const ValueKey('sleep_star_3')));
      await tester.tap(find.byKey(const ValueKey('sleep_devices_missing')));
      await tester.pump();
      expect(find.byKey(const ValueKey('sleep_missing_Zapatillas')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('sleep_missing_Muslo')));
      await tester.pump();

      // Las 23:00-07:00 no salen del móvil: pregunta antes de guardarlas.
      await tester.tap(find.byKey(const ValueKey('sleep_save')));
      await tester.pumpAndSettle();
      expect(find.text('¿Son tus horas?'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('sleep_example_ok')));
      await pumpUntil(tester, find.text('abrir'));
      final rows = await tester.runAsync(() async => (await DatabaseHelper.instance.database)
          .query('sleeping_logs', where: 'participant_id = ?', whereArgs: [participant]));
      expect(rows!.single['devices_missing'], 'Muslo');
      expect(rows.single['quality_rating'], 3);
    });

    testWidgets('sin permiso de uso pide el permiso y propone las horas estándar', (tester) async {
      final now = DateTime(2026, 10, 21, 9, 30);
      await open(
        tester,
        SleepingFormScreen(participantId: participant, now: () => now, phoneEvents: (_, _) async => null),
      );
      await pumpUntil(tester, find.byKey(const ValueKey('sleep_phone_permission')));
      // Android 13+: cómo desbloquear los «ajustes restringidos» de un APK.
      expect(find.byKey(const ValueKey('sleep_restricted_help')), findsOneWidget);
      expect(find.byKey(const ValueKey('sleep_app_details')), findsOneWidget);
      expect(find.text('Me acosté  23:00'), findsOneWidget);
      expect(find.text('Me desperté  07:00'), findsOneWidget);
    });
  });

  group('Registro de comida', () {
    const participant = 'FORM_MEAL';
    late Directory tmp;

    setUp(() async {
      tmp = Directory.systemTemp.createTempSync('meal_test');
      final db = await DatabaseHelper.instance.database;
      await db.delete('eating_logs', where: 'participant_id = ?', whereArgs: [participant]);
    });

    tearDown(() => tmp.deleteSync(recursive: true));

    testWidgets('foto de la galería, plátano en unidades, plato casero y guardado', (tester) async {
      final now = DateTime.now();
      final taken = DateTime(now.year, now.month, now.day, now.hour, now.minute).subtract(const Duration(hours: 1));
      final photo = File('${tmp.path}/plato.jpg')..writeAsBytesSync(jpegTakenAt(taken));
      final sources = <ImageSource>[];

      await open(
        tester,
        EatingFormScreen(
          participantId: participant,
          pickPhoto: (source) async {
            sources.add(source);
            return photo;
          },
        ),
      );
      await pumpUntil(tester, find.byKey(const ValueKey('food_search')));

      // La foto de la galería pone la hora de inicio.
      await tester.tap(find.byKey(const ValueKey('photo_gallery')));
      await pumpUntil(tester, find.textContaining('Foto hecha a las'));
      expect(sources, [ImageSource.gallery]);
      final clock = '${taken.hour.toString().padLeft(2, '0')}:${taken.minute.toString().padLeft(2, '0')}';
      expect(find.text('Empecé  $clock'), findsOneWidget);

      // Plátano, buscado sin tilde, en unidades medianas: sin báscula.
      await tester.enterText(find.byKey(const ValueKey('food_search')), 'platano');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('food_bedca_674')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('weighed_switch')), findsOneWidget); // gramos por defecto
      await tester.tap(find.byKey(const ValueKey('unit_unidad')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('weighed_switch')), findsNothing);
      await tester.enterText(find.byKey(const ValueKey('amount_field')), '2');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('amount_save')));
      await tester.pumpAndSettle();
      expect(find.text('2 unidades, tamaño mediano'), findsOneWidget);

      // Un plato que no está en la lista, tal cual.
      await tester.enterText(find.byKey(const ValueKey('food_search')), 'lentejas de mi madre');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('food_free_text')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('unit_plato')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('amount_save')));
      await tester.pumpAndSettle();
      expect(find.text('Lentejas de mi madre'), findsOneWidget);
      expect(find.text('1 plato, tamaño mediano'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('meal_save')));
      await pumpUntil(tester, find.text('abrir'));

      final rows = await tester.runAsync(() async => (await DatabaseHelper.instance.database)
          .query('eating_logs', where: 'participant_id = ?', whereArgs: [participant]));
      expect(rows, hasLength(1));
      final row = rows!.single;
      expect(DateTime.parse(row['start_time'] as String), taken);
      expect(row['meal_type'], EatingFormScreen.mealTypeForHour(taken.hour));
      final foods = (jsonDecode(row['foods_json'] as String) as List).cast<Map<String, dynamic>>();
      expect(foods.map((f) => f['name']), ['Plátano', 'Lentejas de mi madre']);
      expect(foods[0]['unit'], 'unidad');
      expect(foods[0]['amount'], 2);
      expect(foods[0]['size'], 'mediano');
      expect(foods[0]['is_weighed_scale'], false);
      expect(foods[1]['source'], 'texto');
      expect(foods[1]['unit'], 'plato');
    });

    testWidgets('sin foto ni alimentos pregunta y guarda la hora y el tipo', (tester) async {
      await open(tester, const EatingFormScreen(participantId: participant));
      await pumpUntil(tester, find.byKey(const ValueKey('food_search')));
      await tester.tap(find.byKey(const ValueKey('meal_save')));
      await pumpUntil(tester, find.text('¿Guardar sin foto?'));
      expect(find.text('¿Guardar sin foto?'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byKey(const ValueKey('meal_no_photo_ok')));
      await pumpUntil(tester, find.text('abrir'));
      final rows = await tester.runAsync(() async => (await DatabaseHelper.instance.database)
          .query('eating_logs', where: 'participant_id = ?', whereArgs: [participant]));
      expect(rows, hasLength(1));
      expect(rows!.single['image_path'], '');
      expect(rows.single['foods_json'], '[]');
    });
  });
}
