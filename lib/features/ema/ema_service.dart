// lib/features/ema/ema_service.dart

import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/constants/app_config.dart';
import '../../core/services/notification_service.dart';
import 'ema_config.dart';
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

  /// Sube este número cuando cambie la forma del calendario: los avisos que
  /// aún no han saltado se rehacen con la versión nueva.
  static const int scheduleVersion = 2;
  static const String _versionKey = 'ema_schedule_version';

  /// Texto de la notificación de cada tipo de aviso.
  static ({String title, String body}) notificationText(EmaKind kind) => switch (kind) {
        EmaKind.sleep => (
            title: 'Buenos días. ¿Qué tal has dormido?',
            body: 'Toca para registrar tu sueño de anoche.',
          ),
        EmaKind.meal => (
            title: 'Registro de comida',
            body: 'Toca para registrar tu comida: tipo, horario, foto y alimentos.',
          ),
        EmaKind.exercise => (
            title: '¿Has hecho ejercicio hoy?',
            body: 'Toca para contestar. Si entrenaste, cuéntanos qué hiciste.',
          ),
        EmaKind.random || EmaKind.test => (
            title: '¿Qué estabas haciendo?',
            body: 'Toca para contestar. Solo te llevará unos segundos.',
          ),
      };

  /// Genera el calendario si el participante aún no tiene uno (empieza el día
  /// siguiente a la visita del Día 0) y programa los avisos futuros.
  /// Es seguro llamarlo en cada arranque de la app.
  Future<void> ensureScheduled(AppStudyConfig config, {DateTime? now, Random? random}) async {
    final ema = config.ema;
    if (!ema.enabled) return;

    final current = now ?? DateTime.now();

    try {
      final prefs = await SharedPreferences.getInstance();
      final existing = await _repository.countForParticipant(config.participantId);
      final outdated = existing > 0 && (prefs.getInt(_versionKey) ?? 1) < scheduleVersion;

      if (existing == 0 || outdated) {
        // Calendario nuevo desde mañana; si se rehace, desde ahora mismo.
        var firstDay = DateTime(current.year, current.month, current.day + 1);
        var days = ema.days;
        if (outdated) {
          final upcomingPrompts = await _repository.upcoming(config.participantId, current);
          final removed = await _repository.deleteUpcoming(config.participantId, current);
          for (final id in removed) {
            await _notifications.cancelEmaPrompt(id);
          }
          if (upcomingPrompts.isEmpty) {
            await prefs.setInt(_versionKey, scheduleVersion);
            return; // El periodo de avisos ya terminó.
          }
          final last = upcomingPrompts.last.scheduledTime;
          firstDay = DateTime(current.year, current.month, current.day);
          days = DateTime(last.year, last.month, last.day).difference(firstDay).inDays + 1;
        }

        final schedule = EmaScheduler.generate(
          config: _withDays(ema, days),
          firstDay: firstDay,
          random: random,
          notBefore: current,
        );
        await _repository.insertAll([
          for (final item in schedule)
            EmaPrompt(
              participantId: config.participantId,
              kind: item.kind,
              scheduledTime: item.time,
              expiresTime: item.time.add(Duration(
                minutes: item.kind == EmaKind.random ? ema.expiryMinutes : ema.fixedExpiryMinutes,
              )),
            ),
        ]);
        await prefs.setInt(_versionKey, scheduleVersion);
        await _notifications.requestPermissions();
        debugPrint('EMA: ${schedule.length} avisos generados desde $firstDay.');
      }

      await _repository.expireOverdue(current);

      final upcoming = await _repository.upcoming(
        config.participantId,
        current,
        limit: maxPendingNotifications,
      );
      for (final prompt in upcoming) {
        await schedulePrompt(prompt);
      }
    } catch (e, stack) {
      debugPrint('EMA: error al programar los avisos: $e\n$stack');
    }
  }

  /// Programa la notificación de un aviso. Mismo id → reemplaza la anterior.
  Future<void> schedulePrompt(EmaPrompt prompt) {
    final text = notificationText(prompt.kind);
    return _notifications.scheduleEmaPrompt(
      promptId: prompt.id!,
      when: prompt.scheduledTime,
      expiry: prompt.expiresTime.difference(prompt.scheduledTime),
      title: text.title,
      body: text.body,
    );
  }

  /// Crea un aviso aleatorio de prueba que salta dentro de [delay]. No se
  /// envía a REDCap.
  Future<EmaPrompt> scheduleTestPrompt(AppStudyConfig config, {Duration delay = const Duration(minutes: 1)}) async {
    final when = DateTime.now().add(delay);
    final prompt = (await _repository.insertAll([
      EmaPrompt(
        participantId: config.participantId,
        kind: EmaKind.test,
        scheduledTime: when,
        expiresTime: when.add(Duration(minutes: config.ema.enabled ? config.ema.expiryMinutes : 30)),
      ),
    ]))
        .single;
    await schedulePrompt(prompt);
    return prompt;
  }

  static EmaConfig _withDays(EmaConfig c, int days) => EmaConfig(
        enabled: c.enabled,
        promptsPerDay: c.promptsPerDay,
        startHour: c.startHour,
        endHour: c.endHour,
        mealMinute: c.mealMinute,
        exerciseMinute: c.exerciseMinute,
        minGapMinutes: c.minGapMinutes,
        days: days,
        expiryMinutes: c.expiryMinutes,
        fixedExpiryMinutes: c.fixedExpiryMinutes,
        recallMinutes: c.recallMinutes,
      );

  /// Extrae el id del aviso de un payload `ema:<id>`.
  static int? promptIdFromPayload(String? payload) {
    if (payload == null || !payload.startsWith(emaPayloadPrefix)) return null;
    return int.tryParse(payload.substring(emaPayloadPrefix.length));
  }
}
