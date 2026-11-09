// lib/features/forms/sleeping/phone_use.dart

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Un cambio del móvil: `on` (pantalla encendida), `off` (apagada),
/// `unlock` (desbloqueo) o `lock` (bloqueo).
class PhoneEvent {
  final DateTime time;
  final String kind;
  const PhoneEvent(this.time, this.kind);
}

/// Un periodo sin usar el móvil: del último bloqueo al primer desbloqueo.
class PhoneGap {
  final DateTime lastLock;
  final DateTime firstUnlock;
  const PhoneGap(this.lastLock, this.firstUnlock);

  Duration get length => firstUnlock.difference(lastLock);

  @override
  String toString() => 'PhoneGap($lastLock → $firstUnlock)';
}

/// Bloqueos y desbloqueos del móvil, del registro de uso de Android (hace
/// falta el permiso «Acceso a datos de uso»). En iOS no se pueden leer.
class PhoneUse {
  static const MethodChannel _channel = MethodChannel('healthy_tracker/morning');

  static bool get supported => !kIsWeb && Platform.isAndroid;

  static Future<bool> hasAccess() async => await _call<bool>('usageAccess') == true;

  static Future<void> openSettings() => _call<void>('openUsageAccess');

  /// Ficha de la app en Ajustes, para «Permitir ajustes restringidos» (Android 13+).
  static Future<void> openAppDetails() => _call<void>('openAppDetails');

  static Future<List<PhoneEvent>> events(DateTime from, DateTime to) async {
    final raw = await _call<List<Object?>>('phoneEvents', {
      'from': from.millisecondsSinceEpoch,
      'to': to.millisecondsSinceEpoch,
    });
    return [
      for (final item in raw ?? const [])
        if (item is List && item.length == 2)
          PhoneEvent(DateTime.fromMillisecondsSinceEpoch((item[0] as num).toInt()), item[1].toString()),
    ];
  }

  static Future<T?> _call<T>(String method, [Object? arguments]) async {
    if (!supported) return null;
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on MissingPluginException {
      return null;
    } on PlatformException catch (e) {
      debugPrint('PhoneUse.$method: $e');
      return null;
    }
  }

  /// Periodos sin usar el móvil entre [from] y [to]. Se usa desde que se
  /// desbloquea hasta que se bloquea o se apaga la pantalla; encender la
  /// pantalla para ver la hora sin desbloquear no cuenta (salvo en móviles
  /// sin bloqueo, que no registran desbloqueos). Los usos de menos de
  /// [bridge] que empiezan antes de [bridgeUntil] no parten un periodo:
  /// mirar la hora a las 3 no corta la noche, pero un rato de móvil al
  /// levantarse sí la termina.
  static List<PhoneGap> gaps(
    List<PhoneEvent> events, {
    required DateTime from,
    required DateTime to,
    Duration bridge = const Duration(minutes: 10),
    DateTime? bridgeUntil,
  }) {
    final sorted = [...events]..sort((a, b) => a.time.compareTo(b.time));
    final hasUnlocks = sorted.any((e) => e.kind == 'unlock');
    final starts = hasUnlocks ? const {'unlock'} : const {'on'};
    const ends = {'lock', 'off'};

    // Usos: [inicio, fin].
    final uses = <(DateTime, DateTime)>[];
    DateTime? useStart;
    for (final e in sorted) {
      if (starts.contains(e.kind)) {
        useStart ??= e.time;
      } else if (ends.contains(e.kind)) {
        // Un apagado sin desbloqueo (mirar la hora) no es un uso, salvo el
        // primero, que marca dónde acaba el uso anterior al registro.
        if (useStart != null || uses.isEmpty) uses.add((useStart ?? e.time, e.time));
        useStart = null;
      }
    }
    // Quien abre el formulario está usando el móvil ahora: el último
    // periodo sin uso acaba aquí aunque el registro aún no traiga el desbloqueo.
    uses.add((useStart ?? to, to));
    if (uses.length < 2) return const [];

    final out = <PhoneGap>[];
    for (var i = 0; i + 1 < uses.length; i++) {
      var gapStart = uses[i].$2;
      var gapEnd = uses[i + 1].$1;
      if (!gapEnd.isAfter(gapStart)) continue;
      // Une el hueco anterior si el uso entre ambos fue breve.
      final brief = uses[i].$2.difference(uses[i].$1) < bridge &&
          (bridgeUntil == null || uses[i].$1.isBefore(bridgeUntil));
      if (out.isNotEmpty && brief && out.last.firstUnlock == uses[i].$1) {
        gapStart = out.removeLast().lastLock;
      }
      out.add(PhoneGap(gapStart, gapEnd));
    }
    return [
      for (final g in out)
        if (!g.firstUnlock.isBefore(from) && !g.lastLock.isAfter(to)) g,
    ];
  }

  /// La noche anterior a [now]: el periodo sin usar el móvil más largo que
  /// cubre parte de la madrugada (de 00:00 a 06:00 del día en que terminó) y
  /// dura al menos una hora.
  static PhoneGap? lastNight(List<PhoneEvent> events, DateTime now) {
    // La mañana de hoy, o la de ayer si aún es de madrugada y no ha acabado.
    final day = now.hour < 6 ? DateTime(now.year, now.month, now.day - 1) : DateTime(now.year, now.month, now.day);
    final coreStart = DateTime(day.year, day.month, day.day);
    final coreEnd = DateTime(day.year, day.month, day.day, 6);
    final candidates = gaps(
      events,
      from: DateTime(day.year, day.month, day.day - 1, 18),
      to: now,
      bridgeUntil: coreEnd,
    ).where((g) => g.length >= const Duration(hours: 1) && g.firstUnlock.isAfter(coreStart) && g.lastLock.isBefore(coreEnd));
    PhoneGap? best;
    for (final g in candidates) {
      if (best == null || g.length > best.length) best = g;
    }
    return best;
  }

  /// La siesta de hoy: el periodo sin usar el móvil más largo de las últimas
  /// ocho horas, de 12:00 a 21:00, entre 15 min y 4 h.
  static PhoneGap? lastNap(List<PhoneEvent> events, DateTime now) {
    final noon = DateTime(now.year, now.month, now.day, 12);
    final evening = DateTime(now.year, now.month, now.day, 21);
    final candidates = gaps(
      events,
      from: now.subtract(const Duration(hours: 8)),
      to: now,
      bridge: const Duration(minutes: 3),
    ).where((g) =>
        !g.lastLock.isBefore(noon) &&
        !g.firstUnlock.isAfter(evening) &&
        g.length >= const Duration(minutes: 15) &&
        g.length <= const Duration(hours: 4));
    PhoneGap? best;
    for (final g in candidates) {
      if (best == null || g.length > best.length) best = g;
    }
    return best;
  }
}
