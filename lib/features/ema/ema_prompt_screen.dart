// lib/features/ema/ema_prompt_screen.dart

import 'package:flutter/material.dart';

import '../../core/database/compendium_repository.dart';
import '../../core/theme/app_theme.dart';
import '../compendium/compendium_picker.dart';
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
    this.recallMinutes = 30,
    this.repository,
    this.compendium,
  });

  @override
  State<EmaPromptScreen> createState() => _EmaPromptScreenState();
}

class _EmaPromptScreenState extends State<EmaPromptScreen> {
  late final EmaRepository _repository = widget.repository ?? EmaRepository();
  late final CompendiumRepository _compendium = widget.compendium ?? CompendiumRepository();

  EmaPrompt? _prompt;
  bool _loading = true;
  bool _saving = false;

  late DateTime _start;
  late DateTime _end;
  CompendiumActivity? _activity;
  List<CompendiumActivity> _recent = [];
  EmaContext? _context;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _end = DateTime(now.year, now.month, now.day, now.hour, now.minute);
    _start = _end.subtract(Duration(minutes: widget.recallMinutes));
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
    }
    var recent = <CompendiumActivity>[];
    if (prompt != null) {
      try {
        recent = await _compendium.recent(prompt.participantId, limit: 4);
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      _prompt = prompt;
      _recent = recent;
      _loading = false;
    });
  }

  Future<void> _pickActivity() async {
    final picked = await pickCompendiumActivity(
      context,
      participantId: _prompt!.participantId,
      title: '¿Qué estabas haciendo?',
      repository: widget.compendium,
    );
    if (picked != null && mounted) setState(() => _activity = picked);
  }

  bool get _complete => _activity != null && _context != null && _end.isAfter(_start);

  Future<void> _save() async {
    if (!_complete) return;
    setState(() => _saving = true);
    final saved = await _repository.answerRandom(
      widget.promptId,
      EmaRandomAnswer(
        start: _start,
        end: _end,
        activityCode: _activity!.code,
        activityDescription: _activity!.description,
        activityMets: _activity!.mets,
        context: _context!,
      ),
      DateTime.now(),
    );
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
        const Text(
          '¿Qué estabas haciendo justo antes de este aviso?',
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
        ),
        if (DateTime.now().difference(prompt.scheduledTime) > const Duration(minutes: 10))
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              'El aviso llegó a las ${TimeRangeField.clock(prompt.scheduledTime)}.',
              key: const ValueKey('ema_prompt_time'),
              style: context.hintStyle,
            ),
          ),
        const SizedBox(height: 12),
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
          color: _activity == null ? null : context.tint(Colors.teal),
          child: ListTile(
            key: const ValueKey('ema_pick_activity'),
            leading: const Icon(Icons.search, color: Colors.teal),
            title: Text(_activity?.description ?? 'Buscar la actividad'),
            subtitle: Text(_activity?.heading ?? 'Compendio de actividades físicas'),
            trailing: const Icon(Icons.arrow_forward_ios, size: 16),
            onTap: _pickActivity,
          ),
        ),
        _question('¿Desde cuándo y hasta cuándo?'),
        TimeRangeField(
          start: _start,
          end: _end,
          onChanged: (start, end) => setState(() {
            _start = start;
            _end = end;
          }),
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
