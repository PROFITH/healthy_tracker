// lib/features/forms/generic/generic_form_screen.dart

import 'package:flutter/material.dart';

import '../../../core/database/compendium_repository.dart';
import '../../../core/database/database_helper.dart';
import '../../../core/widgets/effort_slider.dart';
import '../../../core/widgets/form_section.dart';
import '../../../core/widgets/save_button.dart';
import '../../compendium/quick_activities.dart';
import '../../ema/time_range_field.dart';

/// «Registrar actividad»: una actividad física desde la pantalla principal.
/// La actividad se elige en el compendio completo (el mismo buscador que los
/// avisos), con las últimas elegidas a un toque.
class GenericFormScreen extends StatefulWidget {
  final String participantId;
  final CompendiumRepository? compendium;

  const GenericFormScreen({super.key, required this.participantId, this.compendium});

  static const color = Colors.green;

  @override
  State<GenericFormScreen> createState() => _GenericFormScreenState();
}

class _GenericFormScreenState extends State<GenericFormScreen> {
  CompendiumActivity? _activity;

  // Hoy, acabando ahora: el participante solo ajusta las horas.
  late DateTime _end = _roundedNow();
  late DateTime _start = _end.subtract(const Duration(minutes: 30));

  double? _effort;
  final TextEditingController _notesController = TextEditingController();
  bool _saving = false;

  static DateTime _roundedNow() {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day, now.hour, now.minute - now.minute % 5);
  }

  @override
  void dispose() {
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final activity = _activity;
    if (activity == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Elige qué actividad has hecho.')));
      return;
    }
    if (!_end.isAfter(_start)) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('La hora de fin debe ser posterior a la de inicio.')));
      return;
    }
    final effort = _effort;
    if (effort == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Indica cuánto esfuerzo te supuso.')));
      return;
    }
    setState(() => _saving = true);
    try {
      await DatabaseHelper.instance.insertGenericActivityLog({
        'participant_id': widget.participantId,
        'activity_code': activity.code,
        'activity_description': activity.description,
        'mets': activity.mets,
        'start_time': _start.toIso8601String(),
        'end_time': _end.toIso8601String(),
        'intensity_likert': effort.round(),
        'borg_rpe': effort.round(),
        'notes': _notesController.text.trim(),
        'is_synced': 0,
      });
      await QuickActivities.use(activity);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('No se pudo guardar: $e'), backgroundColor: Colors.red),
        );
      }
      return;
    }
    if (!mounted) return;
    setState(() => _saving = false);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Actividad guardada. ¡Gracias!'), backgroundColor: GenericFormScreen.color),
    );
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    const color = GenericFormScreen.color;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Registrar actividad'),
        backgroundColor: color,
        foregroundColor: Colors.white,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 32),
        children: [
          FormSection(
            title: '¿Qué actividad has hecho?',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                QuickActivityPicker(
                  participantId: widget.participantId,
                  selected: _activity,
                  onChanged: (activity) => setState(() => _activity = activity),
                  color: color,
                  searchTitle: '¿Qué actividad hiciste?',
                  repository: widget.compendium,
                ),
              ],
            ),
          ),
          FormSection(
            title: '¿Desde cuándo hasta cuándo?',
            child: TimeRangeField(
              start: _start,
              end: _end,
              color: color,
              allowDayChange: true,
              onChanged: (start, end) => setState(() {
                _start = start;
                _end = end;
              }),
            ),
          ),
          FormSection(
            title: '¿Cuánto esfuerzo te supuso?',
            child: EffortSlider(value: _effort, color: color, onChanged: (v) => setState(() => _effort = v)),
          ),
          FormSection(
            title: 'Algo más (opcional)',
            child: TextField(
              controller: _notesController,
              maxLines: 2,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                hintText: 'Ej. por el parque, con cuestas',
                border: OutlineInputBorder(),
              ),
            ),
          ),
          SaveButton(key: const ValueKey('generic_save'), color: color, saving: _saving, onPressed: _save),
        ],
      ),
    );
  }
}
