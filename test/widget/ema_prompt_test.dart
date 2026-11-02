// test/widget/ema_prompt_test.dart

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:healthy_tracker/core/database/database_helper.dart';
import 'package:healthy_tracker/core/network/redcap_service.dart';
import 'package:healthy_tracker/core/constants/app_config.dart';
import 'package:healthy_tracker/features/ema/ema_config.dart';
import 'package:healthy_tracker/features/ema/ema_prompt.dart';
import 'package:healthy_tracker/features/ema/ema_prompt_screen.dart';
import 'package:healthy_tracker/features/ema/ema_repository.dart';
import 'package:healthy_tracker/features/ema/ema_settings_screen.dart';
import 'package:healthy_tracker/features/ema/exercise_prompt_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final repository = EmaRepository();
  const participant = 'EMA_TEST';

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    final db = await DatabaseHelper.instance.database;
    await db.delete('ema_prompts');
    await db.delete('generic_activity_logs', where: 'participant_id = ?', whereArgs: [participant]);
  });

  tearDownAll(() async {
    await DatabaseHelper.instance.close();
  });

  Future<EmaPrompt> insertPrompt(DateTime scheduled, {int expiryMinutes = 30, EmaKind kind = EmaKind.random}) async {
    final inserted = await repository.insertAll([
      EmaPrompt(
        participantId: participant,
        kind: kind,
        scheduledTime: scheduled,
        expiresTime: scheduled.add(Duration(minutes: expiryMinutes)),
      ),
    ]);
    return inserted.single;
  }

  /// Una actividad registrada desde «Registrar Actividad».
  Future<void> logActivity(String description, DateTime start, DateTime end) =>
      DatabaseHelper.instance.insertGenericActivityLog({
        'participant_id': participant,
        'activity_code': '12020',
        'activity_description': description,
        'mets': 7.5,
        'start_time': start.toIso8601String(),
        'end_time': end.toIso8601String(),
        'intensity_likert': 5,
        'borg_rpe': 5,
        'notes': '',
        'is_synced': 0,
      });

  Future<List<Map<String, dynamic>>> activityLogs() async => (await DatabaseHelper.instance.database)
      .query('generic_activity_logs', where: 'participant_id = ?', whereArgs: [participant]);

  EmaRandomAnswer answerAt(DateTime end) => EmaRandomAnswer(
    start: end.subtract(const Duration(minutes: 30)),
    end: end,
    activityCode: '12150',
    activityDescription: 'Correr',
    activityMets: 8.0,
    context: EmaContext.exercise,
  );

  group('EmaRepository', () {
    test('el aviso de sueño que saltó al desbloquear conserva su plazo desde la hora real', () async {
      final day = DateTime.now().add(const Duration(days: 1));
      final at8 = DateTime(day.year, day.month, day.day, 8);
      final sleep = await insertPrompt(at8, expiryMinutes: 180, kind: EmaKind.sleep);
      expect(await repository.firstScheduledDay(participant), DateTime(day.year, day.month, day.day));

      final unlocked = at8.subtract(const Duration(minutes: 95));
      await repository.moveFired(sleep.id!, unlocked);
      final moved = (await repository.getById(sleep.id!))!;
      expect(moved.scheduledTime, unlocked);
      expect(moved.expiresTime, unlocked.add(const Duration(minutes: 180)));
    });

    test('solo acepta respuestas dentro del plazo y caduca las demás', () async {
      final now = DateTime.now();
      final open = await insertPrompt(now.subtract(const Duration(minutes: 5)));
      final late = await insertPrompt(now.subtract(const Duration(hours: 2)));
      final future = await insertPrompt(now.add(const Duration(hours: 1)));

      expect((await repository.openPrompts(participant, now)).map((p) => p.id), [open.id]);
      expect(await repository.answerRandom(late.id!, answerAt(now), now), isFalse);
      expect(await repository.answerRandom(future.id!, answerAt(now), now), isFalse);
      expect(await repository.answerRandom(open.id!, answerAt(now), now), isTrue);

      expect(await repository.expireOverdue(now), 1);
      expect((await repository.upcoming(participant, now)).map((p) => p.id), [future.id]);

      final pending = await repository.pendingSync();
      expect(pending.map((p) => p.status), [EmaStatus.expired, EmaStatus.answered]);

      await repository.markSynced(pending.map((p) => p.id!).toList());
      expect(await repository.pendingSync(), isEmpty);
    });

    test('guardar el registro de sueño cierra el aviso de sueño abierto', () async {
      final now = DateTime.now();
      final sleep = await insertPrompt(
        now.subtract(const Duration(minutes: 10)),
        kind: EmaKind.sleep,
        expiryMinutes: 180,
      );
      await insertPrompt(now.subtract(const Duration(minutes: 5)));

      expect(await repository.completeForForm(participant, EmaKind.meal, now), isFalse);
      expect(await repository.completeForForm(participant, EmaKind.sleep, now), isTrue);
      final closed = (await repository.getById(sleep.id!))!;
      expect(closed.status, EmaStatus.answered);
      expect(closed.openedTime, isNotNull);
      expect((await repository.openPrompts(participant, now)).single.kind, EmaKind.random);
    });

    test('las actividades de un día incluyen las que cruzan la medianoche', () async {
      await logActivity('Ayer', DateTime(2026, 10, 21, 18), DateTime(2026, 10, 21, 19));
      await logActivity('Cruza la medianoche', DateTime(2026, 10, 21, 23, 30), DateTime(2026, 10, 22, 0, 30));
      await logActivity('Por la tarde', DateTime(2026, 10, 22, 18), DateTime(2026, 10, 22, 19));
      await logActivity('Por la mañana', DateTime(2026, 10, 22, 7, 30), DateTime(2026, 10, 22, 8, 15));
      await logActivity('Mañana', DateTime(2026, 10, 23, 7), DateTime(2026, 10, 23, 8));

      final rows = await DatabaseHelper.instance.activityLogsOn(participant, DateTime(2026, 10, 22, 20));
      expect(rows.map((r) => r['activity_description']), ['Cruza la medianoche', 'Por la mañana', 'Por la tarde']);
    });

    test('los avisos de prueba no se envían a REDCap', () async {
      final now = DateTime.now();
      final test = await insertPrompt(now.subtract(const Duration(minutes: 1)), kind: EmaKind.test);
      await repository.answerRandom(test.id!, answerAt(now), now);
      expect(await repository.pendingSync(), isEmpty);
      expect(await repository.countForParticipant(participant), 0);
    });

    test('el registro de REDCap lleva el tipo de aviso y la respuesta', () async {
      final now = DateTime.now();
      final prompt = await insertPrompt(now.subtract(const Duration(minutes: 1)));
      await repository.answerRandom(prompt.id!, answerAt(now), now);
      final answered = (await repository.getById(prompt.id!))!;

      final record = RedCapService.buildEmaRecord(participant, answered, 12);
      expect(record['entry_type'], '5');
      expect(record['ema_type'], EmaKind.random.redcapCode);
      expect(record['redcap_repeat_instance'], 12);
      expect(record['ema_status'], '1');
      expect(record['ema_act_code'], '12150');
      expect(record['ema_context'], EmaContext.exercise.redcapCode);
      expect(record['ema_recall_start'], matches(RegExp(r'^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}$')));
      expect(record['ema_exercise_done'], '');

      final exercise = await insertPrompt(now.subtract(const Duration(minutes: 1)), kind: EmaKind.exercise);
      await repository.answerExercise(exercise.id!, false, now);
      final exerciseRecord = RedCapService.buildEmaRecord(participant, (await repository.getById(exercise.id!))!, 13);
      expect(exerciseRecord['ema_type'], EmaKind.exercise.redcapCode);
      expect(exerciseRecord['ema_exercise_done'], '0');
      expect(exerciseRecord['ema_act_code'], '');
    });
  });

  /// Deja correr las consultas de SQLite (reales) hasta que aparezca [finder].
  Future<void> pumpUntil(WidgetTester tester, Finder finder) async {
    for (var i = 0; i < 60 && finder.evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    }
  }

  testWidgets('El aviso aleatorio pide actividad del compendio, periodo y contexto', (tester) async {
    late EmaPrompt prompt;
    await tester.runAsync(() async {
      prompt = await insertPrompt(DateTime.now().subtract(const Duration(minutes: 2)));
    });

    await tester.pumpWidget(MaterialApp(home: EmaPromptScreen(promptId: prompt.id!, recallMinutes: 20)));
    await pumpUntil(tester, find.text('¿Qué estabas haciendo justo antes de este aviso?'));
    expect(find.text('¿Qué estabas haciendo justo antes de este aviso?'), findsOneWidget);

    FilledButton save() => tester.widget<FilledButton>(find.byKey(const ValueKey('ema_save')));
    expect(save().onPressed, isNull);

    // Elegir la actividad en el buscador del compendio.
    await tester.tap(find.byKey(const ValueKey('ema_pick_activity')));
    await pumpUntil(tester, find.byKey(const ValueKey('compendium_search')));
    await tester.enterText(find.byKey(const ValueKey('compendium_search')), 'tranquilo SENTADO');
    await pumpUntil(tester, find.byKey(const ValueKey('compendium_07021')));
    await tester.tap(find.byKey(const ValueKey('compendium_07021')));
    await pumpUntil(tester, find.text('Sentado tranquilo, en general'));
    await tester.pump(const Duration(seconds: 1)); // Fin de la animación del buscador.

    await tester.scrollUntilVisible(find.byKey(const ValueKey('ema_context_leisure')), 200);
    await tester.tap(find.byKey(const ValueKey('ema_context_leisure')));
    await tester.pump();
    await tester.scrollUntilVisible(find.byKey(const ValueKey('ema_save')), 200);
    expect(save().onPressed, isNotNull);
    await tester.tap(find.byKey(const ValueKey('ema_save')));
    await pumpUntil(tester, find.text('¡Gracias! Respuesta guardada.'));

    late EmaPrompt saved;
    await tester.runAsync(() async {
      saved = (await repository.getById(prompt.id!))!;
    });
    expect(saved.status, EmaStatus.answered);
    expect(saved.activityCode, '07021');
    expect(saved.context, EmaContext.leisure);
    expect(saved.recallEnd!.difference(saved.recallStart!).inMinutes, 20);
    expect(saved.openedTime, isNotNull);
  });

  testWidgets('El aviso de ejercicio enseña lo ya registrado y deja guardar sin repetirlo', (tester) async {
    final now = DateTime.now();
    late EmaPrompt prompt;
    await tester.runAsync(() async {
      await logActivity(
        'Trotar, en general, ritmo propio',
        DateTime(now.year, now.month, now.day, 7, 30),
        DateTime(now.year, now.month, now.day, 8, 15),
      );
      prompt = await insertPrompt(now.subtract(const Duration(minutes: 1)), kind: EmaKind.exercise, expiryMinutes: 180);
    });

    // Alto suficiente para que el botón «Guardar» esté siempre construido.
    await tester.binding.setSurfaceSize(const Size(800, 2000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home: ExercisePromptScreen(promptId: prompt.id!)));
    await pumpUntil(tester, find.byKey(const ValueKey('exercise_logged')));
    expect(find.text('Ya has registrado hoy'), findsOneWidget);
    expect(find.text('Trotar, en general, ritmo propio'), findsOneWidget);
    expect(find.text('07:30-08:15'), findsOneWidget);

    FilledButton save() => tester.widget<FilledButton>(find.byKey(const ValueKey('exercise_save')));
    expect(save().onPressed, isNull);

    // «Sí» no abre una sesión vacía: la carrera ya está registrada.
    await tester.tap(find.byKey(const ValueKey('exercise_yes')));
    await tester.pump();
    expect(find.text('Sesión 1'), findsNothing);
    expect(find.text('Añadir una sesión'), findsOneWidget);
    expect(save().onPressed, isNotNull);

    // Una sesión añadida hay que completarla o quitarla.
    await tester.tap(find.byKey(const ValueKey('exercise_add')));
    await tester.pump();
    expect(find.text('Sesión 1'), findsOneWidget);
    expect(save().onPressed, isNull);
    await tester.tap(find.byTooltip('Quitar sesión'));
    await tester.pump();
    expect(find.text('Sesión 1'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('exercise_save')));
    await pumpUntil(tester, find.text('¡Gracias! Respuesta guardada.'));

    late EmaPrompt saved;
    late List<Map<String, dynamic>> logs;
    await tester.runAsync(() async {
      saved = (await repository.getById(prompt.id!))!;
      logs = await activityLogs();
    });
    expect(saved.status, EmaStatus.answered);
    expect(saved.exerciseDone, isTrue);
    expect(logs, hasLength(1));
  });

  testWidgets('Sin nada registrado, «Sí» en el aviso de ejercicio abre la primera sesión', (tester) async {
    late EmaPrompt prompt;
    await tester.runAsync(() async {
      prompt = await insertPrompt(
        DateTime.now().subtract(const Duration(minutes: 1)),
        kind: EmaKind.exercise,
        expiryMinutes: 180,
      );
    });

    await tester.binding.setSurfaceSize(const Size(800, 2000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home: ExercisePromptScreen(promptId: prompt.id!)));
    await pumpUntil(tester, find.byKey(const ValueKey('exercise_yes')));
    expect(find.byKey(const ValueKey('exercise_logged')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('exercise_yes')));
    await tester.pump();
    expect(find.text('Sesión 1'), findsOneWidget);
    expect(find.byTooltip('Quitar sesión'), findsNothing);
    expect(find.text('Añadir otra sesión'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.byKey(const ValueKey('exercise_save'))).onPressed, isNull);
  });

  testWidgets('Ajustes de avisos: cambia el total y las comidas y guarda en el teléfono', (tester) async {
    SharedPreferences.setMockInitialValues({});
    AppStudyConfig? saved;
    final config = AppStudyConfig(
      participantId: participant,
      enableNonWear: true,
      enableGenericActivity: true,
      enableEating: true,
      enableSleeping: true,
      nonWearDevices: const ['Muñeca'],
      assignedActivities: const [],
      prefilledMeals: const [],
      ema: const EmaConfig(),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: EmaSettingsScreen(config: config, onSaved: (c) async => saved = c),
      ),
    );

    String summary() => tester.widget<Text>(find.byKey(const ValueKey('ema_settings_summary'))).data!;
    expect(
      summary(),
      contains('08:00 sueño · 13:00 comida · 20:00 ejercicio · 21:00 comida · 23:00 último y 1 al azar'),
    );

    await tester.tap(find.byKey(const ValueKey('ema_settings_total_plus')));
    await tester.pump();
    expect(summary(), contains('y 2 al azar'));

    // Quitar la comida de las 21:00 también quita un aviso del total.
    await tester.scrollUntilVisible(find.byKey(const ValueKey('ema_settings_meal_1')), 200);
    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('ema_settings_meal_1')),
        matching: find.byIcon(Icons.delete_outline),
      ),
    );
    await tester.pump();
    await tester.scrollUntilVisible(find.byKey(const ValueKey('ema_settings_summary')), -200);
    expect(summary(), contains('y 2 al azar'));
    expect(summary(), isNot(contains('21:00')));

    await tester.scrollUntilVisible(find.byKey(const ValueKey('ema_settings_save')), 200);
    await tester.tap(find.byKey(const ValueKey('ema_settings_save')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump();

    expect(saved!.ema.totalPerDay, 6);
    expect(saved!.ema.mealMinutes, [13 * 60]);
    await tester.runAsync(() async {
      expect((await EmaConfig.load()).toMap(), saved!.ema.toMap());
    });
  });
}
