// lib/features/ema/exercise_prompt_screen.dart

import 'package:flutter/material.dart';

import '../../core/database/compendium_repository.dart';
import '../../core/database/database_helper.dart';
import '../compendium/compendium_picker.dart';
import 'ema_prompt.dart';
import 'ema_repository.dart';
import 'time_range_field.dart';

/// Una sesión de ejercicio que el participante va rellenando.
class _Session {
  CompendiumActivity? activity;
  DateTime start;
  DateTime end;
  double intensity = 5;
  final TextEditingController notes = TextEditingController();

  _Session(this.start, this.end);

  bool get complete => activity != null && end.isAfter(start);
}

/// Una actividad que el participante ya registró ese día.
class _Logged {
  final String description;
  final DateTime start;
  final DateTime end;

  const _Logged(this.description, this.start, this.end);
}

/// Aviso de la noche: ¿has hecho ejercicio físico hoy? Si contesta que sí,
/// registra cada sesión (actividad del compendio, inicio y fin, intensidad
/// percibida y notas). Las sesiones se guardan como registros de actividad
/// (`generic_activity_logs`, origen `ema_exercise`).
///
/// Lo que ya registró ese día en «Registrar Actividad» sale arriba, para que
/// no lo apunte dos veces: con «Sí» no se abre ninguna sesión vacía y puede
/// guardar sin añadir nada.
class ExercisePromptScreen extends StatefulWidget {
  final int promptId;
  final EmaRepository? repository;
  final CompendiumRepository? compendium;

  const ExercisePromptScreen({super.key, required this.promptId, this.repository, this.compendium});

  @override
  State<ExercisePromptScreen> createState() => _ExercisePromptScreenState();
}

class _ExercisePromptScreenState extends State<ExercisePromptScreen> {
  late final EmaRepository _repository = widget.repository ?? EmaRepository();

  EmaPrompt? _prompt;
  bool _loading = true;
  bool _saving = false;
  bool? _done;
  final List<_Session> _sessions = [];
  List<_Logged> _logged = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final s in _sessions) {
      s.notes.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final now = DateTime.now();
    final prompt = await _repository.getById(widget.promptId);
    if (prompt != null && prompt.isOpenAt(now)) {
      await _repository.markOpened(widget.promptId, now);
    }
    final logged = prompt == null ? const <_Logged>[] : await _loggedOn(prompt);
    if (!mounted) return;
    setState(() {
      _prompt = prompt;
      _logged = logged;
      _loading = false;
    });
  }

  /// Actividades registradas el día del aviso.
  Future<List<_Logged>> _loggedOn(EmaPrompt prompt) async {
    try {
      final rows = await DatabaseHelper.instance.activityLogsOn(prompt.participantId, prompt.scheduledTime);
      return [
        for (final row in rows)
          _Logged(
            row['activity_description']?.toString() ?? '',
            DateTime.parse(row['start_time'].toString()),
            DateTime.parse(row['end_time'].toString()),
          ),
      ];
    } catch (e) {
      debugPrint('No se pudieron leer las actividades del día: $e');
      return const [];
    }
  }

  void _addSession() {
    final now = DateTime.now();
    final end = DateTime(now.year, now.month, now.day, now.hour);
    setState(() => _sessions.add(_Session(end.subtract(const Duration(hours: 1)), end)));
  }

  Future<void> _pickActivity(_Session session) async {
    final picked = await pickCompendiumActivity(
      context,
      participantId: _prompt!.participantId,
      title: '¿Qué ejercicio hiciste?',
      repository: widget.compendium,
    );
    if (picked != null && mounted) setState(() => session.activity = picked);
  }

  bool get _complete =>
      _done == false ||
      (_done == true && (_sessions.isNotEmpty || _logged.isNotEmpty) && _sessions.every((s) => s.complete));

  Future<void> _save() async {
    if (!_complete) return;
    setState(() => _saving = true);
    final now = DateTime.now();
    final saved = await _repository.answerExercise(widget.promptId, _done!, now);
    if (saved && _done == true) {
      for (final s in _sessions) {
        await DatabaseHelper.instance.insertGenericActivityLog({
          'participant_id': _prompt!.participantId,
          'activity_code': s.activity!.code,
          'activity_description': s.activity!.description,
          'mets': s.activity!.mets,
          'start_time': s.start.toIso8601String(),
          'end_time': s.end.toIso8601String(),
          'intensity_likert': s.intensity.round(),
          'borg_rpe': s.intensity.round(),
          'notes': s.notes.text.trim(),
          'source': 'ema_exercise',
          'is_synced': 0,
        });
      }
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(saved
            ? '¡Gracias! Respuesta guardada.'
            : 'Este aviso ya ha caducado y no se ha guardado.'),
        backgroundColor: saved ? Colors.teal : Colors.orange,
      ),
    );
    Navigator.of(context).pop(saved);
  }

  static String intensityLabel(int value) {
    if (value == 0) return '0 · Reposo, nada de esfuerzo';
    if (value <= 2) return '$value · Muy suave';
    if (value <= 4) return '$value · Moderado';
    if (value <= 6) return '$value · Algo intenso';
    if (value <= 8) return '$value · Muy intenso';
    return '$value · Máximo';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Ejercicio de hoy'),
        backgroundColor: Colors.green,
        foregroundColor: Colors.white,
      ),
      body: SafeArea(child: _buildBody(context)),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());

    final prompt = _prompt;
    if (prompt == null || !prompt.isOpenAt(DateTime.now())) {
      final message = prompt?.status == EmaStatus.answered
          ? 'Ya contestaste este aviso. ¡Gracias!'
          : 'Este aviso ha caducado. Si hiciste ejercicio, puedes registrarlo desde «Registrar Actividad».';
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(message, textAlign: TextAlign.center, style: const TextStyle(fontSize: 16)),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        if (_logged.isNotEmpty) _loggedCard(),
        const Text(
          '¿Has hecho ejercicio físico hoy?',
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: ChoiceChip(
                key: const ValueKey('exercise_yes'),
                label: const Center(child: Text('Sí', style: TextStyle(fontSize: 17))),
                selected: _done == true,
                onSelected: (_) {
                  setState(() => _done = true);
                  if (_sessions.isEmpty && _logged.isEmpty) _addSession();
                },
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: ChoiceChip(
                key: const ValueKey('exercise_no'),
                label: const Center(child: Text('No', style: TextStyle(fontSize: 17))),
                selected: _done == false,
                onSelected: (_) => setState(() => _done = false),
              ),
            ),
          ],
        ),
        if (_done == true) ...[
          for (var i = 0; i < _sessions.length; i++) _sessionCard(i),
          TextButton.icon(
            key: const ValueKey('exercise_add'),
            onPressed: _addSession,
            icon: const Icon(Icons.add),
            label: Text(_sessions.isEmpty ? 'Añadir una sesión' : 'Añadir otra sesión'),
          ),
        ],
        const SizedBox(height: 24),
        FilledButton(
          key: const ValueKey('exercise_save'),
          onPressed: _saving || !_complete ? null : _save,
          style: FilledButton.styleFrom(
            backgroundColor: Colors.green,
            padding: const EdgeInsets.symmetric(vertical: 16),
          ),
          child: const Text('Guardar', style: TextStyle(fontSize: 16)),
        ),
      ],
    );
  }

  Widget _loggedCard() => Card(
        key: const ValueKey('exercise_logged'),
        color: Colors.green.shade50,
        margin: const EdgeInsets.only(bottom: 20),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Ya has registrado hoy', style: TextStyle(fontWeight: FontWeight.bold)),
              for (final a in _logged)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.check_circle, color: Colors.green),
                  title: Text(a.description),
                  subtitle: Text('${TimeRangeField.clock(a.start)}-${TimeRangeField.clock(a.end)}'),
                ),
              Text(
                'No hace falta volver a apuntarlo. Si marcas «Sí», añade solo el ejercicio que no esté aquí.',
                style: TextStyle(color: Colors.grey.shade700, fontSize: 13),
              ),
            ],
          ),
        ),
      );

  Widget _sessionCard(int index) {
    final s = _sessions[index];
    return Card(
      margin: const EdgeInsets.only(top: 16),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text('Sesión ${index + 1}', style: const TextStyle(fontWeight: FontWeight.bold)),
                const Spacer(),
                if (_sessions.length > 1 || _logged.isNotEmpty)
                  IconButton(
                    tooltip: 'Quitar sesión',
                    icon: const Icon(Icons.delete_outline, color: Colors.red),
                    onPressed: () => setState(() => _sessions.removeAt(index).notes.dispose()),
                  ),
              ],
            ),
            ListTile(
              key: ValueKey('exercise_activity_$index'),
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.search, color: Colors.green),
              title: Text(s.activity?.description ?? 'Tipo de ejercicio'),
              subtitle: Text(s.activity?.heading ?? 'Buscar en el compendio de actividades'),
              trailing: const Icon(Icons.arrow_forward_ios, size: 16),
              onTap: () => _pickActivity(s),
            ),
            const SizedBox(height: 8),
            TimeRangeField(
              start: s.start,
              end: s.end,
              color: Colors.green,
              onChanged: (start, end) => setState(() {
                s.start = start;
                s.end = end;
              }),
            ),
            const SizedBox(height: 12),
            Text('Intensidad percibida: ${intensityLabel(s.intensity.round())}'),
            Slider(
              value: s.intensity,
              min: 0,
              max: 10,
              divisions: 10,
              label: s.intensity.round().toString(),
              activeColor: Colors.green,
              onChanged: (v) => setState(() => s.intensity = v),
            ),
            TextField(
              controller: s.notes,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Notas u observaciones (opcional)',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
