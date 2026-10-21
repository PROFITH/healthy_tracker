// lib/features/ema/ema_banner.dart

import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import 'ema_prompt.dart';
import 'ema_router.dart';
import 'ema_repository.dart';
import 'morning_watcher.dart';
import 'time_range_field.dart';

/// Tarjetas en la pantalla principal con los avisos por contestar, por si el
/// participante abre la app sin pulsar la notificación.
class EmaBanner extends StatefulWidget {
  final String participantId;
  final int recallMinutes;

  /// Avisa de que se contestó (o cerró) un aviso, para refrescar el resumen.
  final VoidCallback? onAnswered;

  const EmaBanner({super.key, required this.participantId, this.recallMinutes = 30, this.onAnswered});

  @override
  State<EmaBanner> createState() => _EmaBannerState();
}

class _EmaBannerState extends State<EmaBanner> with WidgetsBindingObserver {
  final EmaRepository _repository = EmaRepository();
  List<EmaPrompt> _open = [];
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => _refresh());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    try {
      await MorningWatcher.syncFired(_repository);
      final prompts = await _repository.openPrompts(widget.participantId, DateTime.now());
      if (mounted) setState(() => _open = prompts);
    } catch (e) {
      debugPrint('EMA: no se pudieron leer los avisos abiertos: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_open.isEmpty) return const SizedBox.shrink();
    final now = DateTime.now();
    return Column(
      children: [
        for (final prompt in _open)
          PendingPromptCard(
            kind: prompt.kind,
            scheduledTime: prompt.scheduledTime,
            remaining: prompt.expiresTime.difference(now),
            onTap: () async {
              await openEmaPrompt(Navigator.of(context), prompt.id!, recallMinutes: widget.recallMinutes);
              await _refresh();
              widget.onAnswered?.call();
            },
          ),
      ],
    );
  }
}

/// Tarjeta «Por contestar» de un aviso. También la enseña el tutorial.
class PendingPromptCard extends StatelessWidget {
  final EmaKind kind;
  final DateTime scheduledTime;
  final Duration remaining;
  final VoidCallback? onTap;

  const PendingPromptCard({
    super.key,
    required this.kind,
    required this.scheduledTime,
    required this.remaining,
    this.onTap,
  });

  static IconData iconFor(EmaKind kind) => switch (kind) {
        EmaKind.sleep => Icons.bedtime,
        EmaKind.meal => Icons.restaurant,
        EmaKind.exercise => Icons.directions_run,
        EmaKind.random || EmaKind.test => Icons.notifications_active,
      };

  /// La pregunta de cada tipo de aviso, tal como la ve el participante.
  static String questionFor(EmaKind kind) => switch (kind) {
        EmaKind.sleep => '¿Qué tal has dormido?',
        EmaKind.meal => 'Registra tu comida',
        EmaKind.exercise => '¿Has hecho ejercicio hoy?',
        EmaKind.random => '¿Qué estabas haciendo?',
        EmaKind.test => 'Aviso de prueba: ¿qué estabas haciendo?',
      };

  /// «1 h 40 min», «25 min» o «menos de 1 min».
  static String remainingText(Duration remaining) {
    final minutes = remaining.inMinutes;
    if (minutes < 1) return 'menos de 1 min';
    if (minutes < 60) return '$minutes min';
    final rest = minutes % 60;
    return rest == 0 ? '${minutes ~/ 60} h' : '${minutes ~/ 60} h $rest min';
  }

  @override
  Widget build(BuildContext context) {
    const color = Colors.deepOrange;
    return Card(
      key: const ValueKey('pending_prompt'),
      color: context.tint(Colors.amber),
      margin: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
          child: Row(
            children: [
              CircleAvatar(
                radius: 22,
                backgroundColor: color.withValues(alpha: 0.18),
                child: Icon(iconFor(kind), color: context.accent(color)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Por contestar: ${questionFor(kind)}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 2),
                    Text(
                      'Aviso de las ${TimeRangeField.clock(scheduledTime)} · te quedan ${remainingText(remaining)}',
                      style: context.hintStyle,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: onTap,
                style: FilledButton.styleFrom(backgroundColor: color, foregroundColor: Colors.white),
                child: const Text('Contestar'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
