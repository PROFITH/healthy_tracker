// lib/features/forms/non_wear/non_wear_form_screen.dart

import 'package:flutter/material.dart';

import '../../../core/database/database_helper.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/effort_slider.dart';
import '../../../core/widgets/form_section.dart';
import '../../../core/widgets/save_button.dart';
import '../../ema/time_range_field.dart';

/// «Me he quitado el dispositivo»: qué dispositivos, desde y hasta cuándo,
/// qué hizo mientras tanto, cuánto esfuerzo le supuso y por qué se lo quitó.
class NonWearFormScreen extends StatefulWidget {
  final String participantId;
  final List<String> availableDevices;

  const NonWearFormScreen({super.key, required this.participantId, required this.availableDevices});

  static const color = Colors.red;

  /// Valores guardados (y enviados a REDCap) con el rótulo que ve el
  /// participante.
  static const activityTypes = {
    'Sentado / Tumbado': 'Sentado o tumbado',
    'Caminar': 'Caminar',
    'Correr': 'Correr',
    'Deporte': 'Deporte',
    'Otros': 'Otra cosa',
  };

  static const reasons = {
    'Obligado por la actividad': 'La actividad lo exigía (ducha, piscina...)',
    'Molestia': 'Me molestaba',
    'Olvido al volver a colocarlo': 'Se me olvidó volver a ponérmelo',
    'Otro motivo': 'Otro motivo',
  };

  @override
  State<NonWearFormScreen> createState() => _NonWearFormScreenState();
}

class _NonWearFormScreenState extends State<NonWearFormScreen> {
  final Set<String> _selectedDevices = {};

  // Hoy, acabando ahora: el participante solo ajusta las horas.
  late DateTime _end = _roundedNow();
  late DateTime _start = _end.subtract(const Duration(minutes: 60));

  // Nada marcado de antemano: lo elige el participante (06/11/2026).
  String? _activityType;
  final TextEditingController _activityNotesController = TextEditingController();
  double? _effort;
  String? _reason;

  /// Sentado o tumbado no tiene esfuerzo que preguntar: cuenta como 0.
  bool get _sitting => _activityType == NonWearFormScreen.activityTypes.keys.first;
  final TextEditingController _notesController = TextEditingController();
  bool _saving = false;

  static DateTime _roundedNow() {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day, now.hour, now.minute - now.minute % 5);
  }

  @override
  void initState() {
    super.initState();
    // Con un solo dispositivo no hay nada que elegir.
    if (widget.availableDevices.length == 1) _selectedDevices.add(widget.availableDevices.single);
  }

  @override
  void dispose() {
    _activityNotesController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  void _say(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  Future<void> _save() async {
    if (_selectedDevices.isEmpty) {
      _say('Marca qué dispositivo te has quitado.');
      return;
    }
    if (!_end.isAfter(_start)) {
      _say('La hora de fin debe ser posterior a la de inicio.');
      return;
    }
    if (_activityType == null) {
      _say('Marca qué hiciste mientras tanto.');
      return;
    }
    if (!_sitting && _effort == null) {
      _say('Indica cuánto esfuerzo te supuso.');
      return;
    }
    if (_reason == null) {
      _say('Marca por qué te lo quitaste.');
      return;
    }
    setState(() => _saving = true);
    try {
      await DatabaseHelper.instance.insertNonWearLog({
        'participant_id': widget.participantId,
        'devices': widget.availableDevices.where(_selectedDevices.contains).join(', '),
        'start_time': _start.toIso8601String(),
        'end_time': _end.toIso8601String(),
        'activity_category': _activityType,
        'activity_type': _activityType,
        'other_activity_desc': _activityNotesController.text.trim(),
        'intensity_likert': _sitting ? 0 : _effort!.round(),
        'removal_reason': _reason,
        'notes': _notesController.text.trim(),
        'is_synced': 0,
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Guardado. ¡Gracias!'), backgroundColor: NonWearFormScreen.color),
      );
      Navigator.of(context).pop();
    } catch (e) {
      debugPrint('Error al guardar non-wear: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('No se pudo guardar: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    const color = NonWearFormScreen.color;
    final devices = widget.availableDevices;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Me he quitado el dispositivo'),
        backgroundColor: color,
        foregroundColor: Colors.white,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 32),
        children: [
          FormSection(
            title: devices.length == 1 ? 'Dispositivo' : '¿Qué te has quitado?',
            child: devices.isEmpty
                ? Text('No hay dispositivos configurados para este participante.', style: context.hintStyle)
                : Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (var i = 0; i < devices.length; i++)
                        FilterChip(
                          key: ValueKey('non_wear_device_$i'),
                          label: Text(devices[i]),
                          selected: _selectedDevices.contains(devices[i]),
                          selectedColor: context.tint(color),
                          checkmarkColor: context.accent(color),
                          onSelected: (on) => setState(() {
                            if (on) {
                              _selectedDevices.add(devices[i]);
                            } else {
                              _selectedDevices.remove(devices[i]);
                            }
                          }),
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
            title: '¿Qué hiciste mientras tanto?',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final entry in NonWearFormScreen.activityTypes.entries)
                      ChoiceChip(
                        key: ValueKey('non_wear_activity_${entry.key}'),
                        label: Text(entry.value),
                        selected: _activityType == entry.key,
                        selectedColor: context.tint(color),
                        onSelected: (_) => setState(() => _activityType = entry.key),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _activityNotesController,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Detalles (opcional)',
                    hintText: 'Ej. nadar, ducharme, fútbol, ver la tele...',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          if (_activityType != null && !_sitting)
            FormSection(
              title: '¿Cuánto esfuerzo te supuso?',
              child: EffortSlider(value: _effort, color: color, onChanged: (v) => setState(() => _effort = v)),
            ),
          FormSection(
            title: '¿Por qué te lo quitaste?',
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final entry in NonWearFormScreen.reasons.entries)
                  ChoiceChip(
                    key: ValueKey('non_wear_reason_${entry.key}'),
                    label: Text(entry.value),
                    selected: _reason == entry.key,
                    selectedColor: context.tint(color),
                    onSelected: (_) => setState(() => _reason = entry.key),
                  ),
              ],
            ),
          ),
          FormSection(
            title: 'Algo más (opcional)',
            child: TextField(
              controller: _notesController,
              maxLines: 2,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                hintText: 'Ej. me lo volví a poner al salir de la ducha',
                border: OutlineInputBorder(),
              ),
            ),
          ),
          SaveButton(key: const ValueKey('non_wear_save'), color: color, saving: _saving, onPressed: _save),
        ],
      ),
    );
  }
}
