// lib/features/ema/time_range_field.dart

import 'package:flutter/material.dart';

/// Dos botones "Inicio" y "Fin" que abren directamente el reloj. El día se
/// pone solo (hoy, o el anterior si el periodo cruza la medianoche) y, con
/// [allowDayChange], una línea debajo deja cambiarlo. Al cambiar una hora, se
/// conserva el día de la otra.
class TimeRangeField extends StatelessWidget {
  final DateTime start;
  final DateTime end;
  final void Function(DateTime start, DateTime end) onChanged;
  final Color color;
  final String startLabel;
  final String endLabel;
  final IconData startIcon;
  final IconData endIcon;
  final bool allowDayChange;

  /// Reloj con el que se decide «hoy» y «ayer» y el último día elegible
  /// (el del teléfono si no se da otro; los formularios con hora inyectada
  /// pasan la suya).
  final DateTime Function()? now;

  const TimeRangeField({
    super.key,
    required this.start,
    required this.end,
    required this.onChanged,
    this.color = Colors.teal,
    this.startLabel = 'Inicio',
    this.endLabel = 'Fin',
    this.startIcon = Icons.play_arrow,
    this.endIcon = Icons.stop,
    this.allowDayChange = false,
    this.now,
  });

  static String clock(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  static const _weekdays = ['lun', 'mar', 'mié', 'jue', 'vie', 'sáb', 'dom'];

  /// Días de calendario de [from] a [to] (sin el error del cambio de hora).
  static int daysBetween(DateTime from, DateTime to) =>
      DateTime.utc(to.year, to.month, to.day).difference(DateTime.utc(from.year, from.month, from.day)).inDays;

  /// La misma hora, [days] días de calendario después (o antes, si es negativo).
  static DateTime addDays(DateTime t, int days) => DateTime(t.year, t.month, t.day + days, t.hour, t.minute);

  /// "hoy (mar 21/10)", "ayer (lun 20/10)" o "dom 19/10".
  static String dayLabel(DateTime t, {DateTime? now}) {
    final label = '${_weekdays[t.weekday - 1]} ${t.day}/${t.month}';
    switch (daysBetween(now ?? DateTime.now(), t)) {
      case 0:
        return 'hoy ($label)';
      case -1:
        return 'ayer ($label)';
      default:
        return label;
    }
  }

  /// [value] (con la hora elegida) llevado al día que tiene sentido frente a
  /// la otra hora: un inicio posterior al fin es del día anterior y un fin
  /// anterior al inicio, del siguiente.
  static (DateTime, DateTime) withTime(DateTime start, DateTime end, bool isStart, TimeOfDay picked) {
    final current = isStart ? start : end;
    var value = DateTime(current.year, current.month, current.day, picked.hour, picked.minute);
    if (isStart) {
      if (value.isAfter(end)) value = addDays(value, -1);
      // Tras cambiar a la víspera sin querer, vuelve al día del fin si cabe.
      if (daysBetween(value, end) >= 1) {
        final sameDay = DateTime(end.year, end.month, end.day, picked.hour, picked.minute);
        if (!sameDay.isAfter(end)) value = sameDay;
      }
      return (value, end);
    }
    if (value.isBefore(start)) value = addDays(value, 1);
    if (daysBetween(start, value) >= 1) {
      final sameDay = DateTime(start.year, start.month, start.day, picked.hour, picked.minute);
      if (!sameDay.isBefore(start)) value = sameDay;
    }
    return (start, value);
  }

  Future<void> _pick(BuildContext context, bool isStart) async {
    final current = isStart ? start : end;
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(current),
      helpText: isStart ? startLabel : endLabel,
    );
    if (picked == null) return;
    final (s, e) = withTime(start, end, isStart, picked);
    onChanged(s, e);
  }

  Future<void> _pickDay(BuildContext context) async {
    final now = (this.now ?? DateTime.now)();
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime(end.year, end.month, end.day),
      firstDate: DateTime(now.year, now.month, now.day - 30),
      lastDate: DateTime(now.year, now.month, now.day),
      helpText: start.day == end.day ? '¿Qué día fue?' : '¿Qué día terminó?',
    );
    if (picked == null) return;
    final days = daysBetween(end, picked);
    if (days != 0) onChanged(addDays(start, days), addDays(end, days));
  }

  @override
  Widget build(BuildContext context) {
    final minutes = end.difference(start).inMinutes;
    final sameDay = daysBetween(start, end) == 0;
    final today = (now ?? DateTime.now)();
    final days = sameDay
        ? dayLabel(end, now: today)
        : '${dayLabel(start, now: today)} → ${dayLabel(end, now: today)}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                key: const ValueKey('range_start'),
                onPressed: () => _pick(context, true),
                icon: Icon(startIcon, color: color),
                label: Text('$startLabel  ${clock(start)}', style: const TextStyle(fontSize: 16)),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: OutlinedButton.icon(
                key: const ValueKey('range_end'),
                onPressed: () => _pick(context, false),
                icon: Icon(endIcon, color: color),
                label: Text('$endLabel  ${clock(end)}', style: const TextStyle(fontSize: 16)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          minutes >= 60 ? '${minutes ~/ 60} h ${minutes % 60} min' : '$minutes min',
          textAlign: TextAlign.center,
          style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
        if (allowDayChange)
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: Text(
                  days,
                  key: const ValueKey('range_day'),
                  style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              TextButton(
                key: const ValueKey('range_change_day'),
                onPressed: () => _pickDay(context),
                child: const Text('Cambiar día'),
              ),
            ],
          ),
      ],
    );
  }
}
