// lib/features/forms/sleeping/sleeping_form_screen.dart

import 'package:flutter/material.dart';
import '../../../core/database/database_helper.dart';
import '../../ema/ema_prompt.dart';
import '../../ema/ema_repository.dart';
import '../../ema/morning_watcher.dart';

class SleepingFormScreen extends StatefulWidget {
  final String participantId;

  /// Aviso de sueño que abrió el formulario, si lo hubo.
  final int? emaPromptId;

  const SleepingFormScreen({
    super.key,
    required this.participantId,
    this.emaPromptId,
  });

  @override
  State<SleepingFormScreen> createState() => _SleepingFormScreenState();
}

class _SleepingFormScreenState extends State<SleepingFormScreen> {
  // 1. Tipo de descanso (Sueño Nocturno o Siesta)
  String _selectedSleepType = 'Sueño Nocturno';

  // 2. Marcas Temporales
  DateTime _startDate = DateTime.now().subtract(const Duration(days: 1));
  TimeOfDay _startTime = const TimeOfDay(hour: 23, minute: 00);
  DateTime _endDate = DateTime.now();
  TimeOfDay _endTime = const TimeOfDay(hour: 07, minute: 00);

  // 3. Calidad del sueño (1 a 5)
  int _qualityRating = 4;

  // 4. Número de despertares
  int _awakeningsCount = 0;

  final TextEditingController _notesController = TextEditingController();
  bool _isSaving = false;

  @override
  void dispose() {
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _selectDateTime(bool isStart) async {
    final DateTime? pickedDate = await showDatePicker(
      context: context,
      initialDate: isStart ? _startDate : _endDate,
      firstDate: DateTime(2024),
      lastDate: DateTime(2030),
    );

    if (pickedDate == null || !mounted) return;

    final TimeOfDay? pickedTime = await showTimePicker(
      context: context,
      initialTime: isStart ? _startTime : _endTime,
    );

    if (pickedTime != null && mounted) {
      setState(() {
        if (isStart) {
          _startDate = pickedDate;
          _startTime = pickedTime;
        } else {
          _endDate = pickedDate;
          _endTime = pickedTime;
        }
      });
    }
  }

  void _saveSleepingLog() async {
    final startDateTime = DateTime(
      _startDate.year,
      _startDate.month,
      _startDate.day,
      _startTime.hour,
      _startTime.minute,
    );

    final endDateTime = DateTime(
      _endDate.year,
      _endDate.month,
      _endDate.day,
      _endTime.hour,
      _endTime.minute,
    );

    if (endDateTime.isBefore(startDateTime)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('La hora de despertarse debe ser posterior a la de acostarse.'),
        ),
      );
      return;
    }

    setState(() {
      _isSaving = true;
    });

    try {
      final logData = {
        'participant_id': widget.participantId,
        'sleep_type': _selectedSleepType,
        'start_time': startDateTime.toIso8601String(),
        'end_time': endDateTime.toIso8601String(),
        'quality_rating': _qualityRating,
        'awakenings': _awakeningsCount,
        'notes': _notesController.text.trim(),
        'is_synced': 0,
      };

      await DatabaseHelper.instance.insertSleepingLog(logData);
      await MorningWatcher.syncFired(EmaRepository());
      await EmaRepository().completeForForm(
        widget.participantId,
        EmaKind.sleep,
        DateTime.now(),
        promptId: widget.emaPromptId,
      );

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Registro de descanso guardado correctamente.'),
          backgroundColor: Colors.indigo,
        ),
      );

      Navigator.of(context).pop();
    } catch (e) {
      debugPrint('Error al guardar sleeping: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error al guardar: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isSaving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Registrar Sueño (${widget.participantId})'),
        backgroundColor: Colors.indigo,
        foregroundColor: Colors.white,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 1. Tipo de Descanso
            const Text(
              '1. Tipo de periodo de descanso:',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(
                  value: 'Sueño Nocturno',
                  label: Text('Sueño Nocturno'),
                  icon: Icon(Icons.nightlight_round),
                ),
                ButtonSegment(
                  value: 'Siesta',
                  label: Text('Siesta'),
                  icon: Icon(Icons.wb_sunny_outlined),
                ),
              ],
              selected: {_selectedSleepType},
              onSelectionChanged: (Set<String> newSelection) {
                setState(() {
                  _selectedSleepType = newSelection.first;
                });
              },
            ),

            const Divider(height: 32),

            // 2. Horarios de Acostarse y Levantarse
            const Text(
              '2. Periodo de descanso (Inicio y Fin):',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _selectDateTime(true),
                    icon: const Icon(Icons.bedtime, color: Colors.indigo),
                    label: Text(
                      'Acostarse:\n${_startDate.day}/${_startDate.month} ${_startTime.format(context)}',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _selectDateTime(false),
                    icon: const Icon(Icons.wb_sunny, color: Colors.indigo),
                    label: Text(
                      'Levantarse:\n${_endDate.day}/${_endDate.month} ${_endTime.format(context)}',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              ],
            ),

            const Divider(height: 32),

            // 3. Calidad Percibida del Sueño (1 a 5)
            const Text(
              '3. Calidad subjetiva del descanso:',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: List.generate(5, (index) {
                final ratingValue = index + 1;
                return IconButton(
                  iconSize: 36,
                  icon: Icon(
                    ratingValue <= _qualityRating ? Icons.star : Icons.star_border,
                    color: Colors.amber,
                  ),
                  onPressed: () {
                    setState(() {
                      _qualityRating = ratingValue;
                    });
                  },
                );
              }),
            ),
            Center(
              child: Text(
                _getRatingText(_qualityRating),
                style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.indigo),
              ),
            ),

            const Divider(height: 32),

            // 4. Número de Despertares
            const Text(
              '4. Número de despertares durante el descanso:',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  icon: const Icon(Icons.remove_circle_outline, size: 32),
                  onPressed: _awakeningsCount > 0
                      ? () => setState(() => _awakeningsCount--)
                      : null,
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20.0),
                  child: Text(
                    '$_awakeningsCount',
                    style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.add_circle_outline, size: 32),
                  onPressed: () => setState(() => _awakeningsCount++),
                ),
              ],
            ),

            const Divider(height: 32),

            // 5. Observaciones
            const Text(
              '5. Observaciones opcionales:',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _notesController,
              maxLines: 2,
              decoration: const InputDecoration(
                hintText: 'Ej. Tardé en conciliar el sueño...',
                border: OutlineInputBorder(),
              ),
            ),

            const SizedBox(height: 24),

            ElevatedButton.icon(
              onPressed: _isSaving ? null : _saveSleepingLog,
              icon: const Icon(Icons.save),
              label: _isSaving
                  ? const CircularProgressIndicator(color: Colors.white)
                  : const Text('GUARDAR DESCANSO LOCALMENTE', style: TextStyle(fontSize: 16)),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.indigo,
                foregroundColor: Colors.white,
                minimumSize: const Size(double.infinity, 50),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _getRatingText(int rating) {
    switch (rating) {
      case 1:
        return '1 - Muy Malo';
      case 2:
        return '2 - Malo';
      case 3:
        return '3 - Regular / Aceptable';
      case 4:
        return '4 - Bueno';
      case 5:
        return '5 - Excelente';
      default:
        return '';
    }
  }
}