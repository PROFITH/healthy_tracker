// lib/features/ema/ema_prompt_screen.dart

import 'package:flutter/material.dart';

import 'ema_prompt.dart';
import 'ema_repository.dart';

/// Pantalla de un aviso aleatorio: una pregunta con respuesta de un toque y
/// una escala de esfuerzo opcional.
class EmaPromptScreen extends StatefulWidget {
  final int promptId;
  final EmaRepository? repository;

  const EmaPromptScreen({super.key, required this.promptId, this.repository});

  @override
  State<EmaPromptScreen> createState() => _EmaPromptScreenState();
}

class _EmaPromptScreenState extends State<EmaPromptScreen> {
  late final EmaRepository _repository = widget.repository ?? EmaRepository();

  EmaPrompt? _prompt;
  bool _loading = true;
  EmaActivity? _selected;
  int? _borg;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final now = DateTime.now();
    final prompt = await _repository.getById(widget.promptId);
    if (prompt != null && prompt.isOpenAt(now)) {
      await _repository.markOpened(widget.promptId, now);
    }
    if (!mounted) return;
    setState(() {
      _prompt = prompt;
      _loading = false;
    });
  }

  Future<void> _save() async {
    final activity = _selected;
    if (activity == null) return;

    setState(() => _saving = true);
    final saved = await _repository.answer(widget.promptId, activity, _borg, DateTime.now());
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
        title: const Text('Aviso rápido'),
        backgroundColor: Colors.teal,
        foregroundColor: Colors.white,
      ),
      body: SafeArea(child: _buildBody(context)),
    );
  }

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
          '¿Qué estás haciendo ahora mismo?',
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 4),
        Text(
          'Justo antes de mirar el móvil.',
          style: TextStyle(color: Colors.grey.shade700),
        ),
        const SizedBox(height: 16),
        for (final activity in EmaActivity.values)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: ChoiceChip(
              key: ValueKey('ema_${activity.name}'),
              label: SizedBox(
                width: double.infinity,
                child: Text(activity.label, style: const TextStyle(fontSize: 17)),
              ),
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
              selected: _selected == activity,
              onSelected: (_) => setState(() => _selected = activity),
            ),
          ),
        if (_selected != null) ...[
          const SizedBox(height: 16),
          const Text(
            '¿Cuánto esfuerzo te supone? (opcional)',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          Text(
            '0 = ninguno, 10 = máximo',
            style: TextStyle(color: Colors.grey.shade700),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (var value = 0; value <= 10; value++)
                ChoiceChip(
                  label: Text('$value'),
                  selected: _borg == value,
                  onSelected: (on) => setState(() => _borg = on ? value : null),
                ),
            ],
          ),
          const SizedBox(height: 24),
          FilledButton(
            key: const ValueKey('ema_save'),
            onPressed: _saving ? null : _save,
            style: FilledButton.styleFrom(
              backgroundColor: Colors.teal,
              padding: const EdgeInsets.symmetric(vertical: 16),
            ),
            child: const Text('Guardar', style: TextStyle(fontSize: 16)),
          ),
        ],
      ],
    );
  }
}
