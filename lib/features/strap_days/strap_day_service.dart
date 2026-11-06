// lib/features/strap_days/strap_day_service.dart

import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/services/notification_service.dart';
import 'strap_days.dart';

/// Guarda el sorteo de los días de banda y mantiene sus recordatorios: la
/// víspera a [StrapDaysConfig.eveningMinute] y la mañana a
/// [StrapDaysConfig.morningMinute]. Nada más: la banda no añade avisos.
class StrapDayService {
  StrapDayService({NotificationService? notifications, this.scheduleReminders = true})
    : _notifications = notifications ?? NotificationService();

  final NotificationService _notifications;

  /// Las pruebas lo apagan (no hay plugin de notificaciones).
  final bool scheduleReminders;

  static const String _planKey = 'strap_days_plan';

  static Future<StrapDayPlan?> loadPlan() async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString(_planKey);
      if (raw != null) return StrapDayPlan.fromMap(Map<String, dynamic>.from(jsonDecode(raw) as Map));
    } catch (e) {
      debugPrint('Días de banda: no se pudo leer el sorteo: $e');
    }
    return null;
  }

  static Future<void> _savePlan(StrapDayPlan plan) async =>
      (await SharedPreferences.getInstance()).setString(_planKey, jsonEncode(plan.toMap()));

  /// Borra el sorteo (desde «Ajustes del estudio», para volver a sortear).
  Future<void> clear() async {
    await (await SharedPreferences.getInstance()).remove(_planKey);
    await _cancelAll();
  }

  /// Sortea los días si el participante aún no tiene sorteo (o el que hay es
  /// de otro participante). El periodo empieza el día siguiente a [now] (la
  /// visita del Día 0). Reprograma los recordatorios. Seguro en cada arranque.
  Future<StrapDayPlan?> ensureDrawn(
    String participantId,
    StrapDaysConfig config, {
    DateTime? now,
    Random? random,
  }) async {
    if (!config.enabled) return null;
    final current = now ?? DateTime.now();
    var plan = await loadPlan();
    if (plan == null || plan.participantId != participantId) {
      plan = StrapDayPlan.draw(
        participantId: participantId,
        firstDay: DateTime(current.year, current.month, current.day + 1),
        days: config.days,
        random: random,
        now: current,
      );
      await _savePlan(plan);
      debugPrint('Días de banda sorteados: ${plan.strapDays.map((d) => strapDayLabel(d.date)).join(', ')}');
    }
    await _reschedule(plan, config, current);
    return plan;
  }

  /// Cambia el día [index] por [newDate] y reprograma los recordatorios.
  Future<StrapDayPlan> swap(
    StrapDayPlan plan,
    int index,
    DateTime newDate, {
    required String reason,
    required StrapDaysConfig config,
    DateTime? now,
  }) async {
    final current = now ?? DateTime.now();
    final updated = plan.swap(index, newDate, reason: reason, now: current, swapsPerDay: config.swapsPerDay);
    await _savePlan(updated);
    await _reschedule(updated, config, current);
    return updated;
  }

  /// Recordatorios de [plan] que aún no han pasado en [now].
  static List<({int slot, DateTime when, String title, String body})> reminders(
    StrapDayPlan plan,
    StrapDaysConfig config,
    DateTime now,
  ) {
    final out = <({int slot, DateTime when, String title, String body})>[];
    for (var i = 0; i < plan.strapDays.length; i++) {
      final d = plan.strapDays[i].date;
      final evening = DateTime(d.year, d.month, d.day - 1, 0, config.eveningMinute);
      final morning = DateTime(d.year, d.month, d.day, 0, config.morningMinute);
      final bedtime = DateTime(d.year, d.month, d.day, 0, config.bedtimeMinute);
      if (evening.isAfter(now)) {
        out.add((
          slot: 3 * i,
          when: evening,
          title: 'Mañana toca la banda de pecho',
          body: 'Déjala a mano, junto al móvil. Mañana llévala desde que te levantes hasta que te acuestes.',
        ));
      }
      if (morning.isAfter(now)) {
        out.add((
          slot: 3 * i + 1,
          when: morning,
          title: 'Hoy toca la banda de pecho',
          body: 'Humedece los electrodos, póntela y toca aquí para conectarla.',
        ));
      }
      if (bedtime.isAfter(now)) {
        out.add((
          slot: 3 * i + 2,
          when: bedtime,
          title: 'Al acostarte, termina la banda',
          body: 'Abre la app, toca «Terminar al acostarme» y quítate la banda. ¡Gracias!',
        ));
      }
    }
    return out;
  }

  Future<void> _reschedule(StrapDayPlan plan, StrapDaysConfig config, DateTime now) async {
    if (!scheduleReminders) return;
    try {
      await _cancelAll();
      for (final r in reminders(plan, config, now)) {
        await _notifications.scheduleStrapReminder(slot: r.slot, when: r.when, title: r.title, body: r.body);
      }
    } catch (e) {
      debugPrint('Días de banda: no se pudieron programar los recordatorios: $e');
    }
  }

  Future<void> _cancelAll() async {
    if (!scheduleReminders) return;
    // 3 por día de banda (víspera, mañana y al acostarse); las versiones
    // anteriores usaban 2.
    for (var slot = 0; slot < 6; slot++) {
      try {
        await _notifications.cancelStrapReminder(slot);
      } catch (_) {}
    }
  }
}
