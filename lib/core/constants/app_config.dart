import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../features/ema/ema_config.dart';

/// Configuración del estudio cargada para un participante desde REDCap
class AppStudyConfig {
  final String participantId;
  final String? proyectoMadre;
  final String? idProyectoMadre;
  final bool enableNonWear;
  final bool enableGenericActivity;
  final bool enableEating;
  final bool enableSleeping;
  final List<String> nonWearDevices;
  final List<String> assignedActivities;
  final List<String> prefilledMeals;

  /// Avisos (EMA). Se configuran en la app (`EmaConfig.load`), no en REDCap.
  final EmaConfig ema;

  AppStudyConfig({
    required this.participantId,
    this.proyectoMadre,
    this.idProyectoMadre,
    required this.enableNonWear,
    required this.enableGenericActivity,
    required this.enableEating,
    required this.enableSleeping,
    required this.nonWearDevices,
    required this.assignedActivities,
    required this.prefilledMeals,
    this.ema = const EmaConfig.disabled(),
  });

  factory AppStudyConfig.fromRedCapJson(Map<String, dynamic> json) {
    // Convierte valores numéricos (1/0) o strings ("1"/"0") a booleano de Dart
    bool parseBool(dynamic value) {
      // Sin rellenar en REDCap: el formulario se activa (como al empezar sin
      // REDCap). Solo un «No» explícito (0) lo quita.
      if (value == null || (value is String && value.trim().isEmpty)) return true;
      if (value is bool) return value;
      if (value is num) return value == 1;
      if (value is String) return value == '1' || value.toLowerCase() == 'true';
      return false;
    }

    // 1. Dispositivos para el módulo Non-Wear
    List<String> devices = [];
    if (json['assigned_devices_json'] != null && json['assigned_devices_json'].toString().isNotEmpty) {
      devices = json['assigned_devices_json']
          .toString()
          .split('|')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
    } else {
      for (int i = 1; i <= 4; i++) {
        final key = 'device_$i';
        if (json[key] != null && json[key].toString().trim().isNotEmpty) {
          devices.add(json[key].toString().trim());
        }
      }
    }

    // 2. Actividades asignadas (activity_1 a activity_10)
    List<String> activities = [];
    for (int i = 1; i <= 10; i++) {
      final key = 'activity_$i';
      if (json[key] != null && json[key].toString().trim().isNotEmpty) {
        final rawCode = json[key].toString().trim();
        // Asegurar formato de 5 dígitos agregando ceros a la izquierda (ej. "7011" -> "07011")
        final formattedCode = rawCode.padLeft(5, '0');
        activities.add(formattedCode);
      }
    }

    // 3. Comidas preconfiguradas (meal_1 a meal_10 o prefilled_meals_json)
    List<String> meals = [];
    if (json['prefilled_meals_json'] != null && json['prefilled_meals_json'].toString().isNotEmpty) {
      try {
        final decoded = jsonDecode(json['prefilled_meals_json']);
        if (decoded is List) {
          meals = decoded.map((e) => e.toString()).toList();
        }
      } catch (_) {}
    } 
    
    // Si no venía en formato JSON agrupado, buscamos meal_1, meal_2...
    if (meals.isEmpty) {
      for (int i = 1; i <= 10; i++) {
        final key = 'meal_$i';
        if (json[key] != null && json[key].toString().trim().isNotEmpty) {
          meals.add(json[key].toString().trim());
        }
      }
    }

    return AppStudyConfig(
      participantId: json['record_id']?.toString() ?? 'DESCONOCIDO',
      proyectoMadre: json['proyecto_madre']?.toString(),
      idProyectoMadre: json['id_proyecto_madre']?.toString(),
      enableNonWear: parseBool(json['enable_non_wear']),
      enableGenericActivity: parseBool(json['enable_generic']),
      enableEating: parseBool(json['enable_eating']),
      enableSleeping: parseBool(json['enable_sleeping']),
      nonWearDevices: devices,
      assignedActivities: activities,
      prefilledMeals: meals,
    );
  }

  /// Configuración por defecto de prueba (utilizada como fallback en caso de error o sin conexión)
  factory AppStudyConfig.defaultConfig(String participantId) {
    return AppStudyConfig(
      participantId: participantId,
      proyectoMadre: 'DEFAULT',
      idProyectoMadre: 'DEF000',
      enableEating: true,
      enableSleeping: true,
      enableNonWear: true,
      enableGenericActivity: true,
      nonWearDevices: const ['Muñeca', 'Muslo', 'Brazo'],
      assignedActivities: const ['7011', '9040', '11770', '5070', '17200'],
      prefilledMeals: const [
        'Tostada integral con aceite',
        'Plato de legumbres con verduras',
        'Yogur natural con frutos secos',
      ],
    );
  }

  /// La misma configuración con otros ajustes de avisos.
  AppStudyConfig withEma(EmaConfig ema) => AppStudyConfig(
        participantId: participantId,
        proyectoMadre: proyectoMadre,
        idProyectoMadre: idProyectoMadre,
        enableNonWear: enableNonWear,
        enableGenericActivity: enableGenericActivity,
        enableEating: enableEating,
        enableSleeping: enableSleeping,
        nonWearDevices: nonWearDevices,
        assignedActivities: assignedActivities,
        prefilledMeals: prefilledMeals,
        ema: ema,
      );

  /// Dispositivos que se propone al dar de alta (protocolo RUN4HEALTH de
  /// vida libre, 12/2026: Matrix en la muñeca, SENS en el muslo y dos AX6 en
  /// los tobillos). Se cambian al dar de alta o en «Ajustes del estudio».
  static const defaultDevices = ['Muñeca', 'Muslo', 'Tobillo izquierdo', 'Tobillo derecho'];

  /// Lista de dispositivos escrita a mano: separada por comas, sin vacíos ni repetidos.
  static List<String> parseDevices(String text) {
    final out = <String>[];
    for (final d in text.split(RegExp(r'[,\n|]'))) {
      final name = d.trim();
      if (name.isNotEmpty && !out.any((o) => o.toLowerCase() == name.toLowerCase())) out.add(name);
    }
    return out;
  }

  /// La misma configuración con otros formularios activados u otros dispositivos.
  AppStudyConfig withForms({bool? eating, bool? sleeping, bool? generic, bool? nonWear, List<String>? devices}) =>
      AppStudyConfig(
        participantId: participantId,
        proyectoMadre: proyectoMadre,
        idProyectoMadre: idProyectoMadre,
        enableNonWear: nonWear ?? enableNonWear,
        enableGenericActivity: generic ?? enableGenericActivity,
        enableEating: eating ?? enableEating,
        enableSleeping: sleeping ?? enableSleeping,
        nonWearDevices: devices ?? nonWearDevices,
        assignedActivities: assignedActivities,
        prefilledMeals: prefilledMeals,
        ema: ema,
      );

  /// Guarda esta configuración en el teléfono (la que se lee al abrir la app).
  Future<void> save() async {
    await (await SharedPreferences.getInstance()).setString('saved_study_config', toJson());
  }

  // --- MÉTODOS DE SERIALIZACIÓN LOCAL ---

  Map<String, dynamic> toMap() {
    return {
      'participantId': participantId,
      'proyectoMadre': proyectoMadre,
      'idProyectoMadre': idProyectoMadre,
      'enableNonWear': enableNonWear,
      'enableGenericActivity': enableGenericActivity,
      'enableEating': enableEating,
      'enableSleeping': enableSleeping,
      'nonWearDevices': nonWearDevices,
      'assignedActivities': assignedActivities,
      'prefilledMeals': prefilledMeals,
      'ema': ema.toMap(),
    };
  }

  factory AppStudyConfig.fromMap(Map<String, dynamic> map) {
    return AppStudyConfig(
      participantId: map['participantId']?.toString() ?? '',
      proyectoMadre: map['proyectoMadre']?.toString(),
      idProyectoMadre: map['idProyectoMadre']?.toString(),
      enableNonWear: map['enableNonWear'] == true,
      enableGenericActivity: map['enableGenericActivity'] == true,
      enableEating: map['enableEating'] == true,
      enableSleeping: map['enableSleeping'] == true,
      nonWearDevices: List<String>.from(map['nonWearDevices'] ?? []),
      assignedActivities: List<String>.from(map['assignedActivities'] ?? []),
      prefilledMeals: List<String>.from(map['prefilledMeals'] ?? []),
      ema: EmaConfig.fromMap(
        map['ema'] == null ? null : Map<String, dynamic>.from(map['ema'] as Map),
      ),
    );
  }

  String toJson() => jsonEncode(toMap());
  factory AppStudyConfig.fromJson(String source) => AppStudyConfig.fromMap(jsonDecode(source));

  /// La configuración guardada en el teléfono al dar de alta al participante
  /// (null si aún no hay).
  static Future<AppStudyConfig?> loadSaved() async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString('saved_study_config');
      if (raw != null && raw.isNotEmpty) return AppStudyConfig.fromJson(raw);
    } catch (_) {}
    return null;
  }

  /// Zapatillas o calzado con sensor: se quitan y se cambian varias veces al
  /// día, así que no se apuntan en «Sin dispositivo» sino en el cierre del día.
  static bool isShoe(String device) => RegExp(r'zapat|calzado|shoe|\bpies?\b', caseSensitive: false).hasMatch(device);

  /// Dispositivos que se apuntan en «Sin dispositivo» (sin el calzado).
  List<String> get removableDevices => [for (final d in nonWearDevices) if (!isShoe(d)) d];

  /// Si lleva zapatillas con sensor.
  bool get hasShoeSensor => nonWearDevices.any(isShoe);
}
