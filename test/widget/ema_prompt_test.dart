// test/widget/ema_prompt_test.dart

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:healthy_tracker/core/database/database_helper.dart';
import 'package:healthy_tracker/core/network/redcap_service.dart';
import 'package:healthy_tracker/features/ema/ema_prompt.dart';
import 'package:healthy_tracker/features/ema/ema_prompt_screen.dart';
import 'package:healthy_tracker/features/ema/ema_repository.dart';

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
  });

  tearDownAll(() async {
    await DatabaseHelper.instance.close();
  });

  Future<EmaPrompt> insertPrompt(DateTime scheduled, {int expiryMinutes = 30}) async {
    final inserted = await repository.insertAll([
      EmaPrompt(
        participantId: participant,
        scheduledTime: scheduled,
        expiresTime: scheduled.add(Duration(minutes: expiryMinutes)),
      ),
    ]);
    return inserted.single;
  }

  group('EmaRepository', () {
    test('solo acepta respuestas dentro del plazo y caduca las demás', () async {
      final now = DateTime.now();
      final open = await insertPrompt(now.subtract(const Duration(minutes: 5)));
      final late = await insertPrompt(now.subtract(const Duration(hours: 2)));
      final future = await insertPrompt(now.add(const Duration(hours: 1)));

      expect((await repository.openPrompt(participant, now))?.id, open.id);
      expect(await repository.answer(late.id!, EmaActivity.walking, 4, now), isFalse);
      expect(await repository.answer(future.id!, EmaActivity.walking, 4, now), isFalse);
      expect(await repository.answer(open.id!, EmaActivity.walking, 4, now), isTrue);

      expect(await repository.expireOverdue(now), 1);
      expect((await repository.upcoming(participant, now)).map((p) => p.id), [future.id]);

      final pending = await repository.pendingSync();
      expect(pending.map((p) => p.status), [EmaStatus.expired, EmaStatus.answered]);

      await repository.markSynced(pending.map((p) => p.id!).toList());
      expect(await repository.pendingSync(), isEmpty);
    });

    test('el registro de REDCap lleva entry_type 5 y los códigos de respuesta', () async {
      final now = DateTime.now();
      final prompt = await insertPrompt(now.subtract(const Duration(minutes: 1)));
      await repository.answer(prompt.id!, EmaActivity.running, 7, now);
      final answered = (await repository.getById(prompt.id!))!;

      final record = RedCapService.buildEmaRecord(participant, answered, 12);
      expect(record['entry_type'], '5');
      expect(record['redcap_repeat_instance'], 12);
      expect(record['ema_status'], '1');
      expect(record['ema_activity'], EmaActivity.running.redcapCode);
      expect(record['ema_borg'], '7');
      expect(record['ema_scheduled'], matches(RegExp(r'^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}$')));
    });
  });

  /// Deja correr las consultas de SQLite (reales) hasta que aparezca [finder].
  Future<void> pumpUntil(WidgetTester tester, Finder finder) async {
    for (var i = 0; i < 40 && finder.evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    }
  }

  testWidgets('EmaPromptScreen guarda la respuesta con un toque y Borg opcional', (tester) async {
    late EmaPrompt prompt;
    await tester.runAsync(() async {
      prompt = await insertPrompt(DateTime.now().subtract(const Duration(minutes: 2)));
    });

    await tester.pumpWidget(MaterialApp(home: EmaPromptScreen(promptId: prompt.id!)));
    await pumpUntil(tester, find.text('¿Qué estás haciendo ahora mismo?'));

    expect(find.text('¿Qué estás haciendo ahora mismo?'), findsOneWidget);
    expect(find.byKey(const ValueKey('ema_save')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('ema_sitting')));
    await tester.pump();
    await tester.scrollUntilVisible(find.byKey(const ValueKey('ema_save')), 200);
    await tester.tap(find.byKey(const ValueKey('ema_save')));
    await pumpUntil(tester, find.text('¡Gracias! Respuesta guardada.'));

    late EmaPrompt saved;
    await tester.runAsync(() async {
      saved = (await repository.getById(prompt.id!))!;
    });
    expect(saved.status, EmaStatus.answered);
    expect(saved.activity, EmaActivity.sitting);
    expect(saved.borg, isNull);
    expect(saved.openedTime, isNotNull);
  });
}
