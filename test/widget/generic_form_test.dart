// test/widget/generic_form_test.dart

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:healthy_tracker/core/constants/app_config.dart';
import 'package:healthy_tracker/core/database/database_helper.dart';
import 'package:healthy_tracker/core/network/redcap_mock_service.dart';
import 'package:healthy_tracker/features/forms/generic/generic_form_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  AppStudyConfig? configP1;
  AppStudyConfig? configP2;

  setUpAll(() async {
    // Inicializar SQLite para entorno de escritorio/test
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;

    // Cargar las configuraciones de mock UNA sola vez antes de ejecutar los tests
    configP1 = await RedCapMockService.getMockConfigForParticipant('1');
    configP2 = await RedCapMockService.getMockConfigForParticipant('2');
  });

  tearDownAll(() async {
    await DatabaseHelper.instance.close();
  });

  group('Registrar actividad', () {
    /// Deja correr las consultas de SQLite (reales) hasta que aparezca [finder].
    Future<void> pumpUntil(WidgetTester tester, Finder finder) async {
      for (var i = 0; i < 60 && finder.evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump();
      }
    }

    testWidgets('elige la actividad en el compendio completo y no pide vídeo', (WidgetTester tester) async {
      await tester.pumpWidget(const MaterialApp(home: GenericFormScreen(participantId: 'TEST_001')));
      await tester.pump();

      expect(find.textContaining('vídeo'), findsNothing);
      expect(find.text('Buscar la actividad'), findsOneWidget);
      expect(find.text('¿Cuánto esfuerzo te supuso?'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('generic_pick_activity')));
      await pumpUntil(tester, find.byKey(const ValueKey('compendium_search')));
      await tester.enterText(find.byKey(const ValueKey('compendium_search')), 'TRANQUILO sentado');
      await pumpUntil(tester, find.byKey(const ValueKey('compendium_07021')));
      await tester.tap(find.byKey(const ValueKey('compendium_07021')));
      await pumpUntil(tester, find.text('Sentado tranquilo, en general'));
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('Sentado tranquilo, en general'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  group('Mock de REDCap', () {
    test('Participante 1 conserva sus actividades asignadas en el mock', () {
      expect(configP1, isNotNull);
      expect(configP1!.assignedActivities.length, equals(10));
      expect(configP1!.assignedActivities.first, equals('07011'));
      expect(configP1!.assignedActivities, containsAll(['07011', '09040', '11770']));
    });

    test('Participante 2 debe recibir actividades distintas a las del Participante 1', () {
      expect(configP1, isNotNull);
      expect(configP2, isNotNull);
      expect(configP2!.assignedActivities.first, equals('07021'));
      expect(configP2!.assignedActivities, contains('17151'));
      expect(configP1!.assignedActivities, isNot(equals(configP2!.assignedActivities)));
    });
  });
}
