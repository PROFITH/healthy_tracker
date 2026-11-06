// lib/features/ema/exercise_prompt_screen.dart

import 'package:flutter/material.dart';

import '../../core/database/compendium_repository.dart';
import '../../core/database/database_helper.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/effort_slider.dart';
import '../../core/constants/app_config.dart';
import '../compendium/compendium_picker.dart';
import '../compendium/quick_activities.dart';
import '../forms/non_wear/non_wear_form_screen.dart';
import 'ema_prompt.dart';
import 'ema_repository.dart';
import 'time_range_field.dart';

/// Una sesión de ejercicio que el participante va rellenando.
class _Session {
  CompendiumActivity? activity;
  DateTime start;
  DateTime end;
  /// null: aún sin elegir.
  double? intensity;
  final TextEditingController notes = TextEditingController();

  _Session(this.start, this.end);

  bool get complete => activity != null && intensity != null && end.isAfter(start);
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

  /// Configuración del participante: si se le pregunta por los dispositivos
  /// y por las zapatillas.
  AppStudyConfig? _config;
  List<_Logged> _nonWear = const [];

  /// ¿Te has quitado hoy algún dispositivo? (null: sin contestar).
  bool? _removed;

  /// Zapatillas con sensor: 1 casi todo el día, 2 solo un rato, 3 no.
  int? _shoes;

  bool get _asksDevices => _config != null && _config!.enableNonWear && _config!.removableDevices.isNotEmpty;
  bool get _asksShoes => _config?.hasShoeSensor ?? false;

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
    final config = await AppStudyConfig.loadSaved();
    final nonWear = prompt == null ? const <_Logged>[] : await _nonWearOn(prompt);
    if (!mounted) return;
    setState(() {
      _prompt = prompt;
      _logged = logged;
      _config = config;
      _nonWear = nonWear;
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

  /// Periodos sin dispositivo apuntados el día del aviso.
  Future<List<_Logged>> _nonWearOn(EmaPrompt prompt) async {
    try {
      final rows = await DatabaseHelper.instance.nonWearLogsOn(prompt.participantId, prompt.scheduledTime);
      return [
        for (final row in rows)
          _Logged(
            row['devices']?.toString() ?? '',
            DateTime.parse(row['start_time'].toString()),
            DateTime.parse(row['end_time'].toString()),
          ),
      ];
    } catch (e) {
      debugPrint('No se pudieron leer los periodos sin dispositivo: $e');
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
      (_done == false ||
          (_done == true && (_sessions.isNotEmpty || _logged.isNotEmpty) && _sessions.every((s) => s.complete))) &&
      (!_asksDevices || _removed != null) &&
      (!_asksShoes || _shoes != null);

  Future<void> _save() async {
    if (!_complete) return;
    setState(() => _saving = true);
    final now = DateTime.now();
    final saved = await _repository.answerExercise(
      widget.promptId,
      _done!,
      now,
      nonWearToday: _asksDevices ? _removed : null,
      shoesWorn: _asksShoes ? _shoes : null,
    );
    if (saved && _done == true) {
      for (final s in _sessions) {
        await DatabaseHelper.instance.insertGenericActivityLog({
          'participant_id': _prompt!.participantId,
          'activity_code': s.activity!.code,
          'activity_description': s.activity!.description,
          'mets': s.activity!.mets,
          'start_time': s.start.toIso8601String(),
          'end_time': s.end.toIso8601String(),
          'intensity_likert': s.intensity!.round(),
          'borg_rpe': s.intensity!.round(),
          'notes': s.notes.text.trim(),
          'source': 'ema_exercise',
          'is_synced': 0,
        });
        await QuickActivities.use(s.activity!);
      }
    }
    if (!mounted) return;
    // «Sí, y no lo he apuntado»: abre «Sin dispositivo» en su lugar.
    if (saved && _removed == true) {
      final config = _config!;
      await Navigator.of(context).pushReplacement(MaterialPageRoute<void>(
        builder: (_) => NonWearFormScreen(participantId: config.participantId, availableDevices: config.removableDevices),
      ));
      return;
    }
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Cierre del día'),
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
        if (_asksDevices) ..._devicesQuestion(),
        if (_asksShoes) ..._shoesQuestion(),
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

  Widget _yesNo(String yesKey, String noKey, String yes, String no, bool? value, ValueChanged<bool> onChanged) => Row(
        children: [
          Expanded(
            child: ChoiceChip(
              key: ValueKey(yesKey),
              label: Center(child: Text(yes, textAlign: TextAlign.center)),
              selected: value == true,
              onSelected: (_) => onChanged(true),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: ChoiceChip(
              key: ValueKey(noKey),
              label: Center(child: Text(no, textAlign: TextAlign.center)),
              selected: value == false,
              onSelected: (_) => onChanged(false),
            ),
          ),
        ],
      );

  List<Widget> _devicesQuestion() => [
        const SizedBox(height: 28),
        Text(
          _nonWear.isEmpty ? '¿Te has quitado hoy algún dispositivo?' : '¿Te lo has quitado alguna otra vez hoy?',
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
        if (_nonWear.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            'Ya apuntaste: ${_nonWear.map((n) => '${n.description} ${TimeRangeField.clock(n.start)}-${TimeRangeField.clock(n.end)}').join(' · ')}',
            style: context.hintStyle,
          ),
        ],
        const SizedBox(height: 4),
        Text('Sin contar el calzado. Un «No» también nos ayuda mucho.', style: context.hintStyle),
        const SizedBox(height: 12),
        _yesNo('closure_removed_yes', 'closure_removed_no', 'Sí', 'No', _removed, (v) => setState(() => _removed = v)),
        if (_removed == true)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text('Al guardar se abre «Sin dispositivo» para que lo apuntes.', style: context.hintStyle),
          ),
      ];

  List<Widget> _shoesQuestion() => [
        const SizedBox(height: 28),
        const Text(
          '¿Has llevado hoy las zapatillas con sensor?',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (value, label) in const [(1, 'Casi todo el día'), (2, 'Solo un rato'), (3, 'No')])
              ChoiceChip(
                key: ValueKey('closure_shoes_$value'),
                label: Text(label),
                selected: _shoes == value,
                onSelected: (_) => setState(() => _shoes = value),
              ),
          ],
        ),
      ];

  Widget _loggedCard() => Card(
        key: const ValueKey('exercise_logged'),
        color: context.tint(Colors.green),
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
                style: context.hintStyle,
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
              leading: Icon(s.activity == null ? Icons.search : Icons.check_circle, color: context.accent(Colors.green)),
              title: Text(s.activity?.description ?? 'Buscar el ejercicio'),
              subtitle: Text(s.activity?.heading ?? 'Correr, pesas, fútbol, natación...'),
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
            const Text('¿Cuánto esfuerzo te supuso?', style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            EffortSlider(value: s.intensity, color: Colors.green, onChanged: (v) => setState(() => s.intensity = v)),
            const SizedBox(height: 12),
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
