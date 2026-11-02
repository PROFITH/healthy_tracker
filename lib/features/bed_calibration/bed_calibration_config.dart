// lib/features/bed_calibration/bed_calibration_config.dart

import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Fase de la prueba de la cama. [code] es lo que se guarda y llega a REDCap
/// (`bedcal_phase`).
enum BedPhase {
  empty('vacia'),
  lying('tumbado'),
  lyingLeft('tumbado_izq'),
  lyingRight('tumbado_der'),
  partner('pareja');

  final String code;
  const BedPhase(this.code);

  static BedPhase? fromCode(String? code) {
    for (final phase in values) {
      if (phase.code == code) return phase;
    }
    return null;
  }
}

/// Un paso de la prueba: la fase y cuánto dura.
class BedStep {
  final BedPhase phase;
  final Duration duration;

  const BedStep(this.phase, this.duration);
}

/// Ajustes de la «Prueba de la cama»: calibración de un acelerómetro puesto
/// bajo el colchón. El participante la hace la primera noche en casa, con el
/// sensor ya colocado: unos minutos con la cama vacía y otros tumbado en su
/// postura habitual. Las horas de cada fase fijan, en el análisis, cómo es la
/// señal con la cama vacía y con la persona encima.
///
/// Se configura en la app («Ajustes del estudio»), no en REDCap.
class BedCalibrationConfig {
  /// Si está activada, la pantalla principal la ofrece hasta que se haga.
  final bool enabled;

  /// Minutos con la cama vacía.
  final int emptyMinutes;

  /// Minutos tumbado en total (repartidos entre los dos lados con [twoSides]).
  final int lyingMinutes;

  /// Tumbado primero sobre el lado izquierdo y después sobre el derecho, para
  /// quien duerme de lado.
  final bool twoSides;

  /// Fase opcional en la que la pareja se tumba sola en su lado de la cama,
  /// para ver cuánto llega al sensor. El participante puede saltarla.
  final bool partner;

  /// Minutos de la fase de la pareja.
  final int partnerMinutes;

  const BedCalibrationConfig({
    this.enabled = false,
    this.emptyMinutes = 10,
    this.lyingMinutes = 10,
    this.twoSides = false,
    this.partner = true,
    this.partnerMinutes = 5,
  });

  /// Pasos de la prueba, en orden.
  List<BedStep> get steps => [
        BedStep(BedPhase.empty, Duration(minutes: emptyMinutes)),
        if (twoSides) ...[
          BedStep(BedPhase.lyingLeft, Duration(seconds: lyingMinutes * 30)),
          BedStep(BedPhase.lyingRight, Duration(seconds: lyingMinutes * 30)),
        ] else
          BedStep(BedPhase.lying, Duration(minutes: lyingMinutes)),
        if (partner) BedStep(BedPhase.partner, Duration(minutes: partnerMinutes)),
      ];

  /// Duración total si se hacen todos los pasos.
  Duration get total => steps.fold(Duration.zero, (sum, step) => sum + step.duration);

  /// Resumen para «Ajustes del estudio».
  String get summary {
    if (!enabled) return 'Desactivada';
    final lying = twoSides ? '$lyingMinutes tumbado (mitad de cada lado)' : '$lyingMinutes tumbado';
    return '$emptyMinutes min con la cama vacía y $lying'
        '${partner ? ', y $partnerMinutes de la pareja si duerme acompañado' : ''}';
  }

  BedCalibrationConfig copyWith({
    bool? enabled,
    int? emptyMinutes,
    int? lyingMinutes,
    bool? twoSides,
    bool? partner,
    int? partnerMinutes,
  }) =>
      BedCalibrationConfig(
        enabled: enabled ?? this.enabled,
        emptyMinutes: emptyMinutes ?? this.emptyMinutes,
        lyingMinutes: lyingMinutes ?? this.lyingMinutes,
        twoSides: twoSides ?? this.twoSides,
        partner: partner ?? this.partner,
        partnerMinutes: partnerMinutes ?? this.partnerMinutes,
      );

  Map<String, dynamic> toMap() => {
        'enabled': enabled,
        'emptyMinutes': emptyMinutes,
        'lyingMinutes': lyingMinutes,
        'twoSides': twoSides,
        'partner': partner,
        'partnerMinutes': partnerMinutes,
      };

  factory BedCalibrationConfig.fromMap(Map<String, dynamic>? map) {
    const d = BedCalibrationConfig();
    if (map == null) return d;
    int read(String key, int fallback) {
      final value = (map[key] as num?)?.toInt() ?? fallback;
      return value < 1 ? fallback : value;
    }

    return BedCalibrationConfig(
      enabled: map['enabled'] as bool? ?? d.enabled,
      emptyMinutes: read('emptyMinutes', d.emptyMinutes),
      lyingMinutes: read('lyingMinutes', d.lyingMinutes),
      twoSides: map['twoSides'] as bool? ?? d.twoSides,
      partner: map['partner'] as bool? ?? d.partner,
      partnerMinutes: read('partnerMinutes', d.partnerMinutes),
    );
  }

  /// Ajustes guardados en el teléfono, o los de por defecto (desactivada).
  static Future<BedCalibrationConfig> load() async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString(_prefsKey);
      if (raw != null) {
        return BedCalibrationConfig.fromMap(Map<String, dynamic>.from(jsonDecode(raw) as Map));
      }
    } catch (_) {}
    return const BedCalibrationConfig();
  }

  Future<void> save() async =>
      (await SharedPreferences.getInstance()).setString(_prefsKey, jsonEncode(toMap()));

  static const String _prefsKey = 'bed_calibration_settings';
}
