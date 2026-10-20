// lib/features/ema/morning_watcher.dart

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'ema_repository.dart';

/// Aviso de sueño al primer desbloqueo de la mañana (solo Android).
///
/// Para cada aviso de sueño, el código nativo (`MorningWatcher.kt`) pone una
/// alarma a la hora de inicio de la vigilancia (por defecto, 05:00). Esa
/// alarma arranca un servicio que espera al primer desbloqueo del móvil y
/// entonces publica la notificación. Si el participante no lo mira antes de
/// la hora del aviso (por defecto, 08:00), una segunda alarma la publica a
/// esa hora. La hora real a la que saltó se guarda en el teléfono, y
/// [syncFired] la copia en el aviso para que REDCap reciba la hora real.
///
/// En iOS no se puede saber cuándo se desbloquea el móvil: el aviso de sueño
/// salta a su hora con las demás notificaciones.
class MorningWatcher {
  static const MethodChannel _channel = MethodChannel('healthy_tracker/morning');

  static bool get supported => !kIsWeb && Platform.isAndroid;

  /// Recibe el payload (`ema:<id>`) cuando el participante pulsa una
  /// notificación publicada por el código nativo con la app abierta.
  static void init({required void Function(String payload) onPayload}) {
    if (!supported) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onPayload' && call.arguments is String) onPayload(call.arguments as String);
    });
  }

  /// Payload de la notificación nativa que abrió la app desde cerrada.
  static Future<String?> launchPayload() => _call<String>('launchPayload');

  /// Programa (o reprograma, con el mismo id) la vigilancia de un aviso.
  static Future<bool> schedule({
    required int promptId,
    required DateTime watchFrom,
    required DateTime fallback,
    required Duration expiry,
    required String title,
    required String body,
  }) async =>
      await _call<bool>('schedule', {
        'id': promptId,
        'watchFrom': watchFrom.millisecondsSinceEpoch,
        'fallback': fallback.millisecondsSinceEpoch,
        'expiryMs': expiry.inMilliseconds,
        'title': title,
        'body': body,
      }) ==
      true;

  static Future<void> cancel(int promptId) => _call<void>('cancel', {'id': promptId});

  /// Ids de los avisos vigilados que siguen pendientes de saltar.
  static Future<List<int>> pending() async => [
    for (final id in await _call<List<Object?>>('pending') ?? const []) (id as num).toInt(),
  ];

  /// Copia en la base de datos la hora real de los avisos que ya saltaron.
  static Future<void> syncFired(EmaRepository repository) async {
    if (!supported) return;
    final fired = await _call<Map<Object?, Object?>>('fired');
    if (fired == null || fired.isEmpty) return;
    for (final entry in fired.entries) {
      final id = int.tryParse(entry.key.toString());
      final millis = entry.value as num?;
      if (id == null || millis == null) continue;
      await repository.moveFired(id, DateTime.fromMillisecondsSinceEpoch(millis.toInt()));
    }
    await _call<void>('clearFired', {
      'ids': [for (final key in fired.keys) int.tryParse(key.toString())].whereType<int>().toList(),
    });
  }

  static Future<T?> _call<T>(String method, [Object? arguments]) async {
    if (!supported) return null;
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on MissingPluginException {
      return null;
    } on PlatformException catch (e) {
      debugPrint('MorningWatcher.$method: $e');
      return null;
    }
  }
}
