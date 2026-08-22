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

  group('Prueba de integración: Actividades REDCap -> Desplegable Formulario', () {

    testWidgets('Participante 1 debe recibir sus 10 actividades configuradas', (WidgetTester tester) async {
      expect(configP1, isNotNull);

      await tester.pumpWidget(
        MaterialApp(
          home: GenericFormScreen(
            participantId: 'TEST_001',
            assignedActivities: configP1!.assignedActivities,
          ),
        ),
      );

      // Procesar la consulta SQLite asíncrona inicial
      await tester.pump(const Duration(milliseconds: 300));

      expect(configP1!.assignedActivities.length, equals(10));
      expect(configP1!.assignedActivities.first, equals('07011'));
      expect(configP1!.assignedActivities, containsAll(['07011', '09040', '11770']));

      // Limpiar árbol de widgets
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('Participante 2 debe recibir actividades distintas a las del Participante 1', (WidgetTester tester) async {
      expect(configP1, isNotNull);
      expect(configP2, isNotNull);

      // Comprobación de filtrado entre participantes
      expect(configP1!.assignedActivities.first, equals('07011'));
      expect(configP2!.assignedActivities.first, equals('07021'));
      expect(configP2!.assignedActivities, contains('17151'));
      expect(configP1!.assignedActivities, isNot(equals(configP2!.assignedActivities)));
    });
  });
}