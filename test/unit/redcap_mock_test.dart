// test/unit/redcap_mock_test.dart

import 'package:flutter_test/flutter_test.dart';
import 'package:healthy_tracker/core/network/redcap_mock_service.dart';

void main() {
  // Necesario para inicializar los bindings de Flutter cuando se leen Assets en los tests
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Prueba de Integración Mock REDCap Asset -> AppStudyConfig', () {
    
    test('Debe cargar correctamente el archivo JSON de assets/mock/', () async {
      final configs = await RedCapMockService.loadMockConfigs();

      // Comprobamos que ha leído los 2 participantes del archivo
      expect(configs.length, equals(2));
    });

    test('Validar Participante 1 (record_id: 1)', () async {
      final config1 = await RedCapMockService.getMockConfigForParticipant('1');

      expect(config1, isNotNull);
      expect(config1!.participantId, equals('1'));
      
      // Comprobar que los 4 módulos están activos (enable = 1 en el JSON)
      expect(config1.enableNonWear, isTrue);
      expect(config1.enableGenericActivity, isTrue);
      expect(config1.enableEating, isTrue);
      expect(config1.enableSleeping, isTrue);

      // Comprobar que ha leído las 5 comidas correctamente
      expect(config1.prefilledMeals.length, equals(5));
      expect(config1.prefilledMeals, contains('Pollo al curry con arroz'));
      expect(config1.prefilledMeals, contains('Tostada de pavo con queso'));
    });

    test('Validar Participante 2 (record_id: 2)', () async {
      final config2 = await RedCapMockService.getMockConfigForParticipant('2');

      expect(config2, isNotNull);
      expect(config2!.participantId, equals('2'));
      
      // En el JSON, el participante 2 tiene enable_non_wear: 0 y enable_sleeping: 0
      expect(config2.enableNonWear, isFalse);
      expect(config2.enableGenericActivity, isTrue);
      expect(config2.enableEating, isTrue);
      expect(config2.enableSleeping, isFalse);

      // Comprobar comidas del participante 2
      expect(config2.prefilledMeals, contains('Yogur griego'));
    });
  });
}