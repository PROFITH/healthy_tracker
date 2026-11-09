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
import 'morning_watcher.dart';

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
  static const int scheduleVersion = 5;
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
            title: 'Cierre del día',
            body: '¿Has hecho ejercicio? ¿Te has quitado algún dispositivo? Menos de un minuto.',
          ),
        EmaKind.random || EmaKind.test => (
            title: '¿Qué estás haciendo ahora?',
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
        await _build(config, current, random);
        await prefs.setInt(_versionKey, scheduleVersion);
        await _notifications.requestPermissions();
      }

      await MorningWatcher.syncFired(_repository);
      await _repository.expireOverdue(current);
      await _scheduleUpcoming(config, current);
    } catch (e, stack) {
      debugPrint('EMA: error al programar los avisos: $e\n$stack');
    }
  }

  /// Rehace los avisos que aún no han saltado con una configuración nueva
  /// (al guardar «Ajustes de avisos»). Si el periodo de avisos ya empezó,
  /// conserva su primer día; si no, empieza mañana. Con los avisos
  /// desactivados, solo cancela los pendientes.
  Future<int> rebuild(AppStudyConfig config, {DateTime? now, Random? random}) async {
    final current = now ?? DateTime.now();
    final count = await _build(config, current, random);
    (await SharedPreferences.getInstance()).setInt(_versionKey, scheduleVersion);
    if (config.ema.enabled) {
      await _notifications.requestPermissions();
      await _scheduleUpcoming(config, current);
    }
    return count;
  }

  /// Borra los avisos futuros y genera los nuevos. Devuelve cuántos crea.
  Future<int> _build(AppStudyConfig config, DateTime current, Random? random) async {
    final ema = config.ema;
    await MorningWatcher.syncFired(_repository);
    final removed = await _repository.deleteUpcoming(config.participantId, current);
    for (final id in removed) {
      await cancelPrompt(id);
    }
    if (!ema.enabled) return 0;

    // El periodo empieza el día siguiente al Día 0 y se mantiene al rehacerlo.
    final started = await _repository.firstScheduledDay(config.participantId);
    final firstDay = started ?? DateTime(current.year, current.month, current.day + 1);

    final schedule = EmaScheduler.generate(
      config: ema,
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
    debugPrint('EMA: ${schedule.length} avisos generados desde $firstDay.');
    return schedule.length;
  }

  Future<void> _scheduleUpcoming(AppStudyConfig config, DateTime current) async {
    final upcoming = await _repository.upcoming(
      config.participantId,
      current,
      limit: maxPendingNotifications,
    );
    for (final prompt in upcoming) {
      await schedulePrompt(prompt, config: config.ema);
    }
  }

  /// Programa la notificación de un aviso. Mismo id → reemplaza la anterior.
  /// En Android, el aviso de sueño espera al primer desbloqueo de la mañana
  /// (si [config] lo tiene activado) y su hora es la de reserva.
  Future<void> schedulePrompt(EmaPrompt prompt, {EmaConfig? config}) async {
    final text = notificationText(prompt.kind);
    final expiry = prompt.expiresTime.difference(prompt.scheduledTime);
    if (prompt.kind == EmaKind.sleep && config != null && config.unlockDetection && MorningWatcher.supported) {
      final day = prompt.scheduledTime;
      // Hora de reloj (no minutos reales desde medianoche): el 25/10 el día tiene 25 h.
      final watchFrom = DateTime(day.year, day.month, day.day, 0, config.morningWatchMinute);
      final watched = watchFrom.isBefore(prompt.scheduledTime) &&
          await MorningWatcher.schedule(
            promptId: prompt.id!,
            watchFrom: watchFrom,
            fallback: prompt.scheduledTime,
            expiry: expiry,
            title: text.title,
            body: text.body,
          );
      if (watched) {
        // La notificación la publica el código nativo; quita la programada antes.
        await _notifications.cancelEmaPrompt(prompt.id!);
        return;
      }
    }
    await _notifications.scheduleEmaPrompt(
      promptId: prompt.id!,
      when: prompt.scheduledTime,
      expiry: expiry,
      title: text.title,
      body: text.body,
    );
  }

  /// Cancela la notificación de un aviso, programada o vigilada.
  Future<void> cancelPrompt(int promptId) async {
    await _notifications.cancelEmaPrompt(promptId);
    await MorningWatcher.cancel(promptId);
  }

  /// Quita de la barra la notificación de un aviso ya contestado o cerrado
  /// desde un formulario (las notificaciones no se van solas al tocarlas,
  /// para que sigan recordando el aviso hasta que se conteste o caduque).
  static Future<void> dismissNotification(int promptId) async {
    try {
      await NotificationService().cancelEmaPrompt(promptId);
    } catch (e) {
      debugPrint('EMA: no se pudo quitar la notificación $promptId: $e');
    }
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
        expiresTime: when.add(Duration(minutes: config.ema.expiryMinutes)),
      ),
    ]))
        .single;
    await schedulePrompt(prompt);
    return prompt;
  }

  /// Prueba del aviso al desbloquear: un aviso de prueba que espera al
  /// siguiente desbloqueo a partir de dentro de 20 s, o salta a los 5 min.
  Future<EmaPrompt> scheduleUnlockTest(AppStudyConfig config) async {
    final now = DateTime.now();
    final fallback = now.add(const Duration(minutes: 5));
    final prompt = (await _repository.insertAll([
      EmaPrompt(
        participantId: config.participantId,
        kind: EmaKind.test,
        scheduledTime: fallback,
        expiresTime: fallback.add(Duration(minutes: config.ema.expiryMinutes)),
      ),
    ]))
        .single;
    final watched = await MorningWatcher.schedule(
      promptId: prompt.id!,
      watchFrom: now.add(const Duration(seconds: 20)),
      fallback: fallback,
      expiry: Duration(minutes: config.ema.expiryMinutes),
      title: 'Prueba: aviso al desbloquear',
      body: 'Si ves esto justo al desbloquear, el aviso de sueño funcionará.',
    );
    if (!watched) throw StateError('El teléfono no permite vigilar el desbloqueo.');
    return prompt;
  }

  /// Extrae el id del aviso de un payload `ema:<id>`.
  static int? promptIdFromPayload(String? payload) {
    if (payload == null || !payload.startsWith(emaPayloadPrefix)) return null;
    return int.tryParse(payload.substring(emaPayloadPrefix.length));
  }
}
