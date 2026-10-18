// lib/features/ema/ema_service.dart

import 'dart:math';

import 'package:flutter/foundation.dart';

import '../../core/constants/app_config.dart';
import '../../core/services/notification_service.dart';
import 'ema_prompt.dart';
import 'ema_repository.dart';
import 'ema_scheduler.dart';

/// Crea el calendario de avisos de un participante y mantiene programadas
/// sus notificaciones.
class EmaService {
  EmaService({EmaRepository? repository, NotificationService? notifications})
      : _repository = repository ?? EmaRepository(),
        _notifications = notifications ?? NotificationService();

  final EmaRepository _repository;
  final NotificationService _notifications;

  /// iOS admite 64 notificaciones pendientes por app; dejamos sitio para el
  /// recordatorio diario y otros avisos.
  static const int maxPendingNotifications = 60;

  /// Genera el calendario si el participante aún no tiene uno (empieza el día
  /// siguiente a la visita del Día 0) y programa los avisos futuros.
  /// Es seguro llamarlo en cada arranque de la app.
  Future<void> ensureScheduled(AppStudyConfig config, {DateTime? now, Random? random}) async {
    final ema = config.ema;
    if (!ema.enabled) return;

    final current = now ?? DateTime.now();

    try {
      if (await _repository.countForParticipant(config.participantId) == 0) {
        final firstDay = DateTime(current.year, current.month, current.day + 1);
        final times = EmaScheduler.generate(
          config: ema,
          firstDay: firstDay,
          random: random,
          notBefore: current,
        );
        await _repository.insertAll([
          for (final time in times)
            EmaPrompt(
              participantId: config.participantId,
              scheduledTime: time,
              expiresTime: time.add(Duration(minutes: ema.expiryMinutes)),
            ),
        ]);
        await _notifications.requestPermissions();
        debugPrint('EMA: ${times.length} avisos generados desde $firstDay.');
      }

      await _repository.expireOverdue(current);

      final upcoming = await _repository.upcoming(
        config.participantId,
        current,
        limit: maxPendingNotifications,
      );
      for (final prompt in upcoming) {
        // Mismo id → reemplaza la notificación si ya estaba programada.
        await _notifications.scheduleEmaPrompt(
          promptId: prompt.id!,
          when: prompt.scheduledTime,
          expiry: prompt.expiresTime.difference(prompt.scheduledTime),
        );
      }
    } catch (e, stack) {
      debugPrint('EMA: error al programar los avisos: $e\n$stack');
    }
  }

  /// Extrae el id del aviso de un payload `ema:<id>`.
  static int? promptIdFromPayload(String? payload) {
    if (payload == null || !payload.startsWith(emaPayloadPrefix)) return null;
    return int.tryParse(payload.substring(emaPayloadPrefix.length));
  }
}
