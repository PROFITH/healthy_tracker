// lib/features/ema/ema_banner.dart

import 'dart:async';

import 'package:flutter/material.dart';

import 'ema_prompt.dart';
import 'ema_router.dart';
import 'ema_repository.dart';
import 'morning_watcher.dart';

/// Tarjetas en la pantalla principal con los avisos por contestar, por si el
/// participante abre la app sin pulsar la notificación.
class EmaBanner extends StatefulWidget {
  final String participantId;
  final int recallMinutes;

  const EmaBanner({super.key, required this.participantId, this.recallMinutes = 30});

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
    await MorningWatcher.syncFired(_repository);
    final prompts = await _repository.openPrompts(widget.participantId, DateTime.now());
    if (mounted) setState(() => _open = prompts);
  }

  static IconData _icon(EmaKind kind) => switch (kind) {
        EmaKind.sleep => Icons.bedtime,
        EmaKind.meal => Icons.restaurant,
        EmaKind.exercise => Icons.directions_run,
        EmaKind.random || EmaKind.test => Icons.notifications_active,
      };

  @override
  Widget build(BuildContext context) {
    if (_open.isEmpty) return const SizedBox.shrink();

    return Column(
      children: [
        for (final prompt in _open)
          Card(
            color: Colors.amber.shade100,
            margin: const EdgeInsets.only(bottom: 12),
            child: ListTile(
              leading: Icon(_icon(prompt.kind), color: Colors.deepOrange),
              title: Text('Por contestar: ${prompt.kind.label.toLowerCase()}'),
              subtitle: Text('Quedan ${prompt.expiresTime.difference(DateTime.now()).inMinutes} min'),
              trailing: const Icon(Icons.arrow_forward_ios, size: 18),
              onTap: () async {
                await openEmaPrompt(Navigator.of(context), prompt.id!, recallMinutes: widget.recallMinutes);
                _refresh();
              },
            ),
          ),
      ],
    );
  }
}
