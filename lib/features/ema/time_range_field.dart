// lib/features/ema/time_range_field.dart

import 'package:flutter/material.dart';

/// Dos botones "Inicio" y "Fin" para ajustar un periodo del mismo día (o que
/// cruza la medianoche). Al cambiar una hora, se conserva el día de la otra.
class TimeRangeField extends StatelessWidget {
  final DateTime start;
  final DateTime end;
  final void Function(DateTime start, DateTime end) onChanged;
  final Color color;

  const TimeRangeField({
    super.key,
    required this.start,
    required this.end,
    required this.onChanged,
    this.color = Colors.teal,
  });

  static String clock(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  Future<void> _pick(BuildContext context, bool isStart) async {
    final current = isStart ? start : end;
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(current),
      helpText: isStart ? 'Hora de inicio' : 'Hora de fin',
    );
    if (picked == null) return;
    var value = DateTime(current.year, current.month, current.day, picked.hour, picked.minute);
    if (isStart && value.isAfter(end)) {
      // Un inicio posterior al fin se entiende como del día anterior.
      value = value.subtract(const Duration(days: 1));
    } else if (!isStart && value.isBefore(start)) {
      value = value.add(const Duration(days: 1));
    }
    onChanged(isStart ? value : start, isStart ? end : value);
  }

  @override
  Widget build(BuildContext context) {
    final minutes = end.difference(start).inMinutes;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                key: const ValueKey('range_start'),
                onPressed: () => _pick(context, true),
                icon: Icon(Icons.play_arrow, color: color),
                label: Text('Inicio  ${clock(start)}', style: const TextStyle(fontSize: 16)),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: OutlinedButton.icon(
                key: const ValueKey('range_end'),
                onPressed: () => _pick(context, false),
                icon: Icon(Icons.stop, color: color),
                label: Text('Fin  ${clock(end)}', style: const TextStyle(fontSize: 16)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          minutes >= 60 ? '${minutes ~/ 60} h ${minutes % 60} min' : '$minutes min',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.grey.shade700),
        ),
      ],
    );
  }
}
