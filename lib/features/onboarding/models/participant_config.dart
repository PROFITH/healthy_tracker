import 'dart:convert';

import '../../ema/ema_config.dart';

class ParticipantConfig {
  final String recordId;
  final String motherProject;
  final String motherProjectId;
  final bool enableEating;
  final bool enableSleeping;
  final bool enableNonWear;
  final bool enableGeneric;
  final Map<int, String> assignedActivities;
  final List<String> assignedDevices;
  final List<String> prefilledMeals;
  final EmaConfig ema;

  ParticipantConfig({
    required this.recordId,
    required this.motherProject,
    required this.motherProjectId,
    required this.enableEating,
    required this.enableSleeping,
    required this.enableNonWear,
    required this.enableGeneric,
    required this.assignedActivities,
    required this.assignedDevices,
    required this.prefilledMeals,
    this.ema = const EmaConfig.disabled(),
  });

  factory ParticipantConfig.fromRedcapJson(Map<String, dynamic> json) {
    // 1. Extraer actividades asignadas (activity_1 a activity_10)
    final Map<int, String> activities = {};
    for (int i = 1; i <= 10; i++) {
      final actVal = json['activity_$i']?.toString().trim();
      if (actVal != null && actVal.isNotEmpty) {
        activities[i] = actVal;
      }
    }

    // 2. Extraer dispositivos asignados desde device_1 ... device_4
    final List<String> devices = [];
    for (int i = 1; i <= 4; i++) {
      final dev = json['device_$i']?.toString().trim();
      if (dev != null && dev.isNotEmpty) {
        devices.add(dev);
      }
    }

    // Fallback si venía la cadena concatenada en assigned_devices_json
    if (devices.isEmpty && json['assigned_devices_json'] != null) {
      final raw = json['assigned_devices_json'].toString();
      devices.addAll(raw.split('|').map((d) => d.trim()).where((d) => d.isNotEmpty));
    }

    // 3. Extraer comidas registradas (meal_1 a meal_7)
    final List<String> meals = [];
    for (int i = 1; i <= 7; i++) {
      final meal = json['meal_$i']?.toString().trim();
      if (meal != null && meal.isNotEmpty) {
        meals.add(meal);
      }
    }

    return ParticipantConfig(
      recordId: json['record_id']?.toString() ?? '',
      motherProject: json['proyecto_madre']?.toString() ?? '',
      motherProjectId: json['id_proyecto_madre']?.toString() ?? '',
      enableEating: json['enable_eating'] == '1' || json['enable_eating'] == 1,
      enableSleeping: json['enable_sleeping'] == '1' || json['enable_sleeping'] == 1,
      enableNonWear: json['enable_non_wear'] == '1' || json['enable_non_wear'] == 1,
      enableGeneric: json['enable_generic'] == '1' || json['enable_generic'] == 1,
      assignedActivities: activities,
      assignedDevices: devices.isNotEmpty ? devices : ['Muñeca', 'Muslo'],
      prefilledMeals: meals,
      ema: EmaConfig.fromRedcapJson(json),
    );
  }

  Map<String, dynamic> toDatabaseMap() {
    return {
      'participant_id': recordId,
      'proyecto_madre': motherProject,
      'id_proyecto_madre': motherProjectId,
      'enable_eating': enableEating ? 1 : 0,
      'enable_sleeping': enableSleeping ? 1 : 0,
      'enable_non_wear': enableNonWear ? 1 : 0,
      'enable_generic': enableGeneric ? 1 : 0,
      'assigned_activities_json': jsonEncode(
        assignedActivities.map((k, v) => MapEntry(k.toString(), v)),
      ),
      'assigned_devices': assignedDevices.join('|'),
      'prefilled_meals_json': jsonEncode(prefilledMeals),
    };
  }
}