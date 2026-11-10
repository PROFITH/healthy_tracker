import 'package:flutter_test/flutter_test.dart';
import 'package:healthy_tracker/features/onboarding/models/participant_config.dart';

void main() {
  test('formularios sin rellenar en onboarding_config cuentan como activados', () {
    final config = ParticipantConfig.fromRedcapJson({'record_id': 'R4H_999'});
    expect(config.enableEating, isTrue);
    expect(config.enableSleeping, isTrue);
    expect(config.enableGeneric, isTrue);
    expect(config.enableNonWear, isTrue);
  });

  test('un «No» explícito de REDCap quita el formulario', () {
    final config = ParticipantConfig.fromRedcapJson({
      'record_id': 'R4H_999',
      'enable_eating': '0',
      'enable_sleeping': '1',
      'enable_generic': '',
      'enable_non_wear': 0,
    });
    expect(config.enableEating, isFalse);
    expect(config.enableSleeping, isTrue);
    expect(config.enableGeneric, isTrue);
    expect(config.enableNonWear, isFalse);
  });
}
