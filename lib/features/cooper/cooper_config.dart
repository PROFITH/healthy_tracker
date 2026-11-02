// lib/features/cooper/cooper_config.dart

import 'package:shared_preferences/shared_preferences.dart';

/// Ajustes de la «Prueba de Cooper» (correr 12 min la mayor distancia
/// posible). La hace el evaluador/a el Día 8 con el móvil del participante,
/// que va en su bolsillo conectado a la banda de pecho. Se guardan en el
/// móvil, no en REDCap.
class CooperConfig {
  /// Duración de la prueba.
  static const testDuration = Duration(minutes: 12);

  /// Cuenta atrás antes del «ya».
  static const countdown = Duration(seconds: 10);

  /// Pulso que se sigue grabando después de la prueba (recuperación).
  static const recovery = Duration(minutes: 2);

  /// Longitudes de vuelta que ofrece la app (m).
  static const lapOptions = [200, 250, 300, 400];

  /// Longitud de la vuelta de la pista o del circuito, en metros.
  final int lapMeters;

  /// Último pulsómetro usado, para proponerlo primero.
  final String? lastDeviceId;

  const CooperConfig({this.lapMeters = 400, this.lastDeviceId});

  static const _lapKey = 'cooper_lap_m';
  static const _deviceKey = 'cooper_device_id';

  static Future<CooperConfig> load() async {
    final prefs = await SharedPreferences.getInstance();
    return CooperConfig(
      lapMeters: prefs.getInt(_lapKey) ?? 400,
      lastDeviceId: prefs.getString(_deviceKey),
    );
  }

  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_lapKey, lapMeters);
    if (lastDeviceId != null) await prefs.setString(_deviceKey, lastDeviceId!);
  }

  CooperConfig copyWith({int? lapMeters, String? lastDeviceId}) => CooperConfig(
        lapMeters: lapMeters ?? this.lapMeters,
        lastDeviceId: lastDeviceId ?? this.lastDeviceId,
      );
}
