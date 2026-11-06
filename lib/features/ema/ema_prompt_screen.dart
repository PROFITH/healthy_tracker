// lib/features/ema/ema_prompt_screen.dart

import 'package:flutter/material.dart';

import '../../core/database/compendium_repository.dart';
import '../../core/theme/app_theme.dart';
import '../compendium/quick_activities.dart';
import 'ema_prompt.dart';
import 'ema_repository.dart';
import 'time_range_field.dart';

/// Pantalla de un aviso aleatorio: qué estaba haciendo el participante justo
/// antes del aviso, entre qué horas y en qué contexto.
class EmaPromptScreen extends StatefulWidget {
  final int promptId;

  /// Minutos del periodo previo que se proponen (el participante lo ajusta).
  final int recallMinutes;
  final EmaRepository? repository;
  final CompendiumRepository? compendium;

  const EmaPromptScreen({
    super.key,
    required this.promptId,
    this.recallMinutes = 15,
    this.repository,
    this.compendium,
  });

  @override
  State<EmaPromptScreen> createState() => _EmaPromptScreenState();
}

class _EmaPromptScreenState extends State<EmaPromptScreen> {
  late final EmaRepository _repository = widget.repository ?? EmaRepository();

  EmaPrompt? _prompt;
  bool _loading = true;
  bool _saving = false;

  late DateTime _start;
  late DateTime _end;
  CompendiumActivity? _activity;
  EmaContext? _context;

  /// «Todavía la sigo haciendo».
  bool _ongoing = false;

  /// La hora por la que se pregunta: cuando llegó el aviso.
  late DateTime _anchor;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _end = DateTime(now.year, now.month, now.day, now.hour, now.minute);
    _start = _end.subtract(Duration(minutes: widget.recallMinutes));
    _anchor = _end;
    _load();
  }

  Future<void> _load() async {
    final now = DateTime.now();
    final prompt = await _repository.getById(widget.promptId);
    if (prompt != null && prompt.isOpenAt(now)) {
      await _repository.markOpened(widget.promptId, now);
    }
    if (prompt != null) {
      // El periodo propuesto acaba cuando llegó el aviso, no cuando se abre:
      // se puede contestar hasta un par de horas después.
      final at = prompt.scheduledTime;
      _end = DateTime(at.year, at.month, at.day, at.hour, at.minute);
      _start = _end.subtract(Duration(minutes: widget.recallMinutes));
      _anchor = _end;
    }
    if (!mounted) return;
    setState(() {
      _prompt = prompt;
      _loading = false;
    });
  }

  bool get _complete => _activity != null && _context != null;

  /// La actividad debe cubrir la hora del aviso.
  String? get _timeProblem {
    if (_start.isAfter(_anchor)) {
      return 'Empezaste después de las ${TimeRangeField.clock(_anchor)}: marca la actividad que hacías a esa hora.';
    }
    if (!_ongoing && _end.isBefore(_anchor)) {
      return 'Terminaste antes de las ${TimeRangeField.clock(_anchor)}: marca la actividad que hacías a esa hora.';
    }
    if (!_ongoing && !_end.isAfter(_start)) return 'El fin debe ser posterior al inicio.';
    return null;
  }

  Future<void> _save() async {
    if (!_complete) return;
    final problem = _timeProblem;
    if (problem != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(problem)));
      return;
    }
    setState(() => _saving = true);
    final now = DateTime.now();
    final saved = await _repository.answerRandom(
      widget.promptId,
      EmaRandomAnswer(
        start: _start,
        end: _ongoing ? DateTime(now.year, now.month, now.day, now.hour, now.minute) : _end,
        ongoing: _ongoing,
        activityCode: _activity!.code,
        activityDescription: _activity!.description,
        activityMets: _activity!.mets,
        context: _context!,
      ),
      DateTime.now(),
    );
    if (saved) await QuickActivities.use(_activity!);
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_prompt?.kind == EmaKind.test ? 'Aviso de prueba' : 'Aviso rápido'),
        backgroundColor: Colors.teal,
        foregroundColor: Colors.white,
      ),
      body: SafeArea(child: _buildBody(context)),
    );
  }

  Widget _question(String text) => Padding(
        padding: const EdgeInsets.only(top: 20, bottom: 8),
        child: Text(text, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
      );

  Widget _buildBody(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    final prompt = _prompt;
    if (prompt == null || !prompt.isOpenAt(DateTime.now())) {
      final message = prompt?.status == EmaStatus.answered
          ? 'Ya contestaste este aviso. ¡Gracias!'
          : 'Este aviso ha caducado. No pasa nada: contesta el siguiente cuando llegue.';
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
        Text(
          '¿Qué estabas haciendo a las ${TimeRangeField.clock(_anchor)}?',
          key: const ValueKey('ema_question'),
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            DateTime.now().difference(prompt.scheduledTime) > const Duration(minutes: 10)
                ? 'Es la hora a la que llegó el aviso.'
                : 'Justo cuando llegó el aviso.',
            key: const ValueKey('ema_prompt_time'),
            style: context.hintStyle,
          ),
        ),
        const SizedBox(height: 12),
        QuickActivityPicker(
          participantId: prompt.participantId,
          selected: _activity,
          onChanged: (activity) => setState(() => _activity = activity),
          searchTitle: '¿Qué estabas haciendo?',
          repository: widget.compendium,
        ),
        _question('¿Cuándo empezaste y terminaste esa actividad?'),
        if (_ongoing)
          TimeRangeField(
            start: _start,
            end: _anchor.isAfter(_start) ? _anchor : _start.add(const Duration(minutes: 1)),
            endLabel: 'Sigo',
            onChanged: (start, _) => setState(() => _start = start),
          )
        else
          TimeRangeField(
            start: _start,
            end: _end,
            onChanged: (start, end) => setState(() {
              _start = start;
              _end = end;
            }),
          ),
        CheckboxListTile(
          key: const ValueKey('ema_ongoing'),
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          value: _ongoing,
          onChanged: (v) => setState(() => _ongoing = v ?? false),
          title: const Text('Todavía la sigo haciendo'),
        ),
        _question('¿En qué contexto?'),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final c in EmaContext.values)
              ChoiceChip(
                key: ValueKey('ema_context_${c.name}'),
                label: Text(c.label),
                selected: _context == c,
                onSelected: (_) => setState(() => _context = c),
              ),
          ],
        ),
        const SizedBox(height: 28),
        FilledButton(
          key: const ValueKey('ema_save'),
          onPressed: _saving || !_complete ? null : _save,
          style: FilledButton.styleFrom(
            backgroundColor: Colors.teal,
            padding: const EdgeInsets.symmetric(vertical: 16),
          ),
          child: const Text('Guardar', style: TextStyle(fontSize: 16)),
        ),
      ],
    );
  }
}
