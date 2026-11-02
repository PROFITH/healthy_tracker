// lib/features/forms/generic/generic_form_screen.dart

import 'package:flutter/material.dart';

import '../../../core/database/compendium_repository.dart';
import '../../../core/database/database_helper.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/effort_slider.dart';
import '../../../core/widgets/form_section.dart';
import '../../../core/widgets/save_button.dart';
import '../../compendium/compendium_picker.dart';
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
  late final CompendiumRepository _compendium = widget.compendium ?? CompendiumRepository();

  CompendiumActivity? _activity;
  List<CompendiumActivity> _recent = const [];

  // Hoy, acabando ahora: el participante solo ajusta las horas.
  late DateTime _end = _roundedNow();
  late DateTime _start = _end.subtract(const Duration(minutes: 30));

  double _effort = 3;
  final TextEditingController _notesController = TextEditingController();
  bool _saving = false;

  static DateTime _roundedNow() {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day, now.hour, now.minute - now.minute % 5);
  }

  @override
  void initState() {
    super.initState();
    _loadRecent();
  }

  @override
  void dispose() {
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _loadRecent() async {
    try {
      final recent = await _compendium.recent(widget.participantId, limit: 4);
      if (mounted) setState(() => _recent = recent);
    } catch (e) {
      debugPrint('Sin actividades recientes: $e');
    }
  }

  Future<void> _pickActivity() async {
    final picked = await pickCompendiumActivity(
      context,
      participantId: widget.participantId,
      title: '¿Qué actividad hiciste?',
      repository: widget.compendium,
    );
    if (picked != null && mounted) setState(() => _activity = picked);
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
    setState(() => _saving = true);
    try {
      await DatabaseHelper.instance.insertGenericActivityLog({
        'participant_id': widget.participantId,
        'activity_code': activity.code,
        'activity_description': activity.description,
        'mets': activity.mets,
        'start_time': _start.toIso8601String(),
        'end_time': _end.toIso8601String(),
        'intensity_likert': _effort.round(),
        'borg_rpe': _effort.round(),
        'notes': _notesController.text.trim(),
        'is_synced': 0,
      });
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
                if (_recent.isNotEmpty && _activity == null) ...[
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final activity in _recent)
                        ActionChip(
                          avatar: const Icon(Icons.history, size: 18),
                          label: Text(activity.description),
                          onPressed: () => setState(() => _activity = activity),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                ],
                Card(
                  color: _activity == null ? null : context.tint(color),
                  child: ListTile(
                    key: const ValueKey('generic_pick_activity'),
                    leading: Icon(_activity == null ? Icons.search : Icons.check_circle, color: context.accent(color)),
                    title: Text(_activity?.description ?? 'Buscar la actividad'),
                    subtitle: Text(_activity?.heading ?? 'Caminar, correr, bici, limpiar, jardín...'),
                    trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                    onTap: _pickActivity,
                  ),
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
