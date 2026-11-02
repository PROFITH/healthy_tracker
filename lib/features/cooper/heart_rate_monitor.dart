// lib/features/cooper/heart_rate_monitor.dart

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:permission_handler/permission_handler.dart';

/// Una medida del pulsómetro: la hora a la que llegó, las pulsaciones y los
/// intervalos RR que traía (en ms).
class HeartRateSample {
  final DateTime time;
  final int bpm;
  final List<int> rrMs;

  const HeartRateSample(this.time, this.bpm, [this.rrMs = const []]);
}

/// Un pulsómetro encontrado al buscar.
class HeartRateDevice {
  final String id;
  final String name;
  final int rssi;

  const HeartRateDevice({required this.id, required this.name, this.rssi = 0});

  /// Nombre con el que se guarda en REDCap (`cooper_hr_device`).
  String get label => name.isEmpty ? id : '$name ($id)';
}

/// Estado de la conexión con el pulsómetro, para la pantalla.
enum HeartRateConnection { disconnected, connecting, connected }

/// Fuente de pulso para la prueba de Cooper. La real es [BleHeartRateMonitor];
/// las pruebas usan una falsa.
abstract class HeartRateSource {
  /// Busca pulsómetros cercanos (servicio estándar de frecuencia cardiaca).
  Stream<HeartRateDevice> scan();

  /// Se conecta a [device]; las medidas llegan por [samples].
  Future<void> connect(HeartRateDevice device);

  Stream<HeartRateSample> get samples;
  ValueListenable<HeartRateConnection> get connection;

  Future<void> disconnect();
}

/// Lee la característica Heart Rate Measurement (0x2A37) del servicio
/// estándar de frecuencia cardiaca (0x180D), según la especificación del
/// Bluetooth SIG: el byte de banderas dice si el pulso viene en 8 o 16 bits,
/// si hay energía gastada (que se salta) y si hay intervalos RR (en 1/1024 s).
/// Devuelve null si el paquete no tiene pulso.
HeartRateSample? parseHeartRateMeasurement(List<int> data, DateTime time) {
  if (data.length < 2) return null;
  final flags = data[0];
  final wide = flags & 0x01 != 0;
  final hasEnergy = flags & 0x08 != 0;
  final hasRr = flags & 0x10 != 0;
  var i = 1;
  int bpm;
  if (wide) {
    if (data.length < 3) return null;
    bpm = data[1] | (data[2] << 8);
    i = 3;
  } else {
    bpm = data[1];
    i = 2;
  }
  if (hasEnergy) i += 2;
  final rr = <int>[];
  if (hasRr) {
    while (i + 1 < data.length) {
      final raw = data[i] | (data[i + 1] << 8);
      rr.add((raw * 1000 / 1024).round());
      i += 2;
    }
  }
  if (bpm <= 0) return null;
  return HeartRateSample(time, bpm, rr);
}

/// Pulsómetro por Bluetooth de baja energía: la Polar H10 o cualquier banda
/// que ofrezca el servicio estándar de frecuencia cardiaca.
class BleHeartRateMonitor implements HeartRateSource {
  static final heartRateService = Uuid.parse('180d');
  static final heartRateMeasurement = Uuid.parse('2a37');

  final FlutterReactiveBle _ble;
  final _samples = StreamController<HeartRateSample>.broadcast();
  final _connection = ValueNotifier(HeartRateConnection.disconnected);
  StreamSubscription<ConnectionStateUpdate>? _link;
  StreamSubscription<List<int>>? _measurements;

  BleHeartRateMonitor([FlutterReactiveBle? ble]) : _ble = ble ?? FlutterReactiveBle();

  @override
  Stream<HeartRateSample> get samples => _samples.stream;

  @override
  ValueListenable<HeartRateConnection> get connection => _connection;

  /// Permisos de Bluetooth (Android 12+) o de ubicación (Android 11 y
  /// anteriores, que la piden para buscar). Devuelve false si se niegan.
  static Future<bool> requestPermissions() async {
    if (defaultTargetPlatform != TargetPlatform.android) return true;
    final statuses = await [
      Permission.bluetoothScan,
      Permission.bluetoothConnect,
      Permission.locationWhenInUse,
    ].request();
    final scan = statuses[Permission.bluetoothScan];
    final connect = statuses[Permission.bluetoothConnect];
    final location = statuses[Permission.locationWhenInUse];
    final bluetoothOk = (scan?.isGranted ?? false) && (connect?.isGranted ?? false);
    return bluetoothOk || (location?.isGranted ?? false);
  }

  @override
  Stream<HeartRateDevice> scan() async* {
    await requestPermissions();
    yield* _ble
        .scanForDevices(withServices: [heartRateService], scanMode: ScanMode.lowLatency)
        .map((d) => HeartRateDevice(id: d.id, name: d.name, rssi: d.rssi));
  }

  @override
  Future<void> connect(HeartRateDevice device) async {
    await disconnect();
    _connection.value = HeartRateConnection.connecting;
    _link = _ble
        .connectToDevice(id: device.id, connectionTimeout: const Duration(seconds: 15))
        .listen((update) {
      switch (update.connectionState) {
        case DeviceConnectionState.connected:
          _connection.value = HeartRateConnection.connected;
          _subscribe(device.id);
        case DeviceConnectionState.disconnected:
          _connection.value = HeartRateConnection.disconnected;
        case DeviceConnectionState.connecting:
        case DeviceConnectionState.disconnecting:
          break;
      }
    }, onError: (Object e) {
      debugPrint('Pulsómetro: error de conexión: $e');
      _connection.value = HeartRateConnection.disconnected;
    });
  }

  void _subscribe(String deviceId) {
    _measurements?.cancel();
    final characteristic = QualifiedCharacteristic(
      serviceId: heartRateService,
      characteristicId: heartRateMeasurement,
      deviceId: deviceId,
    );
    _measurements = _ble.subscribeToCharacteristic(characteristic).listen((data) {
      final sample = parseHeartRateMeasurement(data, DateTime.now());
      if (sample != null) _samples.add(sample);
    }, onError: (Object e) => debugPrint('Pulsómetro: error al leer el pulso: $e'));
  }

  @override
  Future<void> disconnect() async {
    await _measurements?.cancel();
    await _link?.cancel();
    _measurements = null;
    _link = null;
    _connection.value = HeartRateConnection.disconnected;
  }
}
