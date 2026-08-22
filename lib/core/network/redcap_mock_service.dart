// lib/core/network/redcap_mock_service.dart

import 'dart:convert';
import 'package:flutter/services.dart' show rootBundle;
import '../constants/app_config.dart';

class RedCapMockService {
  static const String _mockAssetPath = 'assets/mock/redcap_onboarding_export.json';

  /// Lee el archivo JSON desde los assets locales y devuelve la lista de configuraciones
  static Future<List<AppStudyConfig>> loadMockConfigs() async {
    // 1. Cargar el contenido del archivo como una cadena String
    final String jsonString = await rootBundle.loadString(_mockAssetPath);

    // 2. Decodificar la cadena JSON a una Lista dinámica de Dart
    final List<dynamic> jsonList = jsonDecode(jsonString);

    // 3. Mapear cada elemento del JSON a nuestra clase AppStudyConfig
    return jsonList
        .map((jsonItem) => AppStudyConfig.fromRedCapJson(jsonItem as Map<String, dynamic>))
        .toList();
  }

  /// Obtiene la configuración de un participante específico por su record_id
  static Future<AppStudyConfig?> getMockConfigForParticipant(String recordId) async {
    final configs = await loadMockConfigs();
    try {
      return configs.firstWhere((config) => config.participantId == recordId);
    } catch (_) {
      return null; // Si no encuentra el ID
    }
  }
}