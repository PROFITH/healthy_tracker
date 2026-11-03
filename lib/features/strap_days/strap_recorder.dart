// lib/features/strap_days/strap_recorder.dart

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/storage/app_files.dart';
import '../cooper/heart_rate_monitor.dart';

/// Graba la banda de pecho durante un día de banda: pulso y intervalos RR
/// (solo eso, que ocupa poco por Bluetooth; el ECG y el acelerómetro de la
/// H10 pierden paquetes si el móvil está lejos) en un CSV por día en la
/// carpeta `banda` de la app:
///
///     banda_<participante>_<AAAAMMDD>.csv
///     time_local,bpm,rr_ms
///     2026-11-10T08:01:02.345+01:00,72,812;830
///
/// Si la banda se desconecta (el móvil se quedó lejos), vuelve a intentarlo
/// cada [retryEvery] mientras la grabación siga en marcha. Lo que la banda
/// pierde mientras tanto no se recupera aquí: el protocolo usa además la
/// memoria interna de la H10 como respaldo.
class StrapRecorder {
  StrapRecorder({
    required this.participantId,
    HeartRateSource? source,
    Directory? folder,
    this.retryEvery = const Duration(seconds: 30),
    this.flushEvery = const Duration(seconds: 30),
  }) : _source = source ?? BleHeartRateMonitor(),
       _folderOverride = folder;

  static const folderName = 'banda';
  static const _deviceIdKey = 'strap_device_id';
  static const _deviceNameKey = 'strap_device_name';

  final String participantId;
  final HeartRateSource _source;
  final Directory? _folderOverride;
  final Duration retryEvery;
  final Duration flushEvery;

  HeartRateSource get source => _source;

  /// Muestras guardadas desde que empezó la grabación.
  final ValueNotifier<int> samples = ValueNotifier(0);

  /// Última muestra recibida (para la pantalla).
  final ValueNotifier<HeartRateSample?> last = ValueNotifier(null);

  /// Veces que se ha perdido la conexión durante la grabación.
  int disconnections = 0;

  HeartRateDevice? _device;
  StreamSubscription<HeartRateSample>? _sub;
  Timer? _flushTimer;
  Timer? _retryTimer;
  final _buffer = StringBuffer();
  File? _file;
  bool _recording = false;

  bool get recording => _recording;
  HeartRateDevice? get device => _device;
  File? get file => _file;

  /// La banda conectada la última vez, para reconectar sin buscar.
  static Future<HeartRateDevice?> rememberedDevice() async {
    final prefs = await SharedPreferences.getInstance();
    final id = prefs.getString(_deviceIdKey);
    if (id == null) return null;
    return HeartRateDevice(id: id, name: prefs.getString(_deviceNameKey) ?? '');
  }

  static Future<void> _remember(HeartRateDevice device) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_deviceIdKey, device.id);
    await prefs.setString(_deviceNameKey, device.name);
  }

  static String fileName(String participantId, DateTime day) {
    String two(int v) => v.toString().padLeft(2, '0');
    final safe = participantId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    return 'banda_${safe}_${day.year}${two(day.month)}${two(day.day)}.csv';
  }

  /// Archivos de la banda que hay en el móvil.
  static Future<List<File>> files({Directory? folder}) async {
    final dir = folder ?? await AppFiles.dir(folderName);
    if (!await dir.exists()) return const [];
    return dir.listSync().whereType<File>().where((f) => f.path.endsWith('.csv')).toList()
      ..sort((a, b) => a.path.compareTo(b.path));
  }

  /// Empieza a grabar con [device] (lo conecta y lo recuerda).
  Future<void> start(HeartRateDevice device, {DateTime? now}) async {
    final day = (now ?? DateTime.now());
    final dir = _folderOverride ?? await AppFiles.dir(folderName);
    await dir.create(recursive: true);
    _file = File(p.join(dir.path, fileName(participantId, day)));
    if (!await _file!.exists()) {
      await _file!.writeAsString('time_local,bpm,rr_ms\n');
    }
    _device = device;
    _recording = true;
    await _remember(device);
    _sub ??= _source.samples.listen(_onSample);
    _source.connection.addListener(_onConnection);
    _flushTimer?.cancel();
    _flushTimer = Timer.periodic(flushEvery, (_) => flush());
    await _source.connect(device);
  }

  void _onSample(HeartRateSample s) {
    if (!_recording) return;
    _buffer.writeln('${localWithOffset(s.time)},${s.bpm},${s.rrMs.join(';')}');
    samples.value++;
    last.value = s;
  }

  void _onConnection() {
    if (!_recording) return;
    if (_source.connection.value == HeartRateConnection.disconnected) {
      disconnections++;
      _retryTimer?.cancel();
      _retryTimer = Timer(retryEvery, () {
        final device = _device;
        if (_recording && device != null && _source.connection.value == HeartRateConnection.disconnected) {
          _source.connect(device);
        }
      });
    }
  }

  /// Escribe en el archivo lo que haya en memoria.
  Future<void> flush() async {
    final file = _file;
    if (file == null || _buffer.isEmpty) return;
    final text = _buffer.toString();
    _buffer.clear();
    try {
      await file.writeAsString(text, mode: FileMode.append, flush: true);
    } catch (e) {
      debugPrint('Banda: no se pudo escribir el archivo: $e');
      _buffer.write(text);
    }
  }

  /// Para la grabación, guarda lo pendiente y desconecta la banda.
  Future<void> stop() async {
    _recording = false;
    _retryTimer?.cancel();
    _flushTimer?.cancel();
    _source.connection.removeListener(_onConnection);
    await flush();
    await _source.disconnect();
  }

  Future<void> dispose() async {
    if (_recording) await stop();
    await _sub?.cancel();
    _sub = null;
  }

  /// Hora local con su diferencia con UTC, por ejemplo
  /// 2026-11-10T08:01:02.345+01:00.
  static String localWithOffset(DateTime when) {
    final t = when.toLocal();
    final offset = t.timeZoneOffset;
    final sign = offset.isNegative ? '-' : '+';
    final minutes = offset.inMinutes.abs();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${t.toIso8601String()}$sign${two(minutes ~/ 60)}:${two(minutes % 60)}';
  }
}
