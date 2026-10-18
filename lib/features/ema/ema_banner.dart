// lib/features/ema/ema_banner.dart

import 'dart:async';

import 'package:flutter/material.dart';

import 'ema_prompt.dart';
import 'ema_prompt_screen.dart';
import 'ema_repository.dart';

/// Tarjeta en la pantalla principal cuando hay un aviso por contestar, por si
/// el participante abre la app sin pulsar la notificación.
class EmaBanner extends StatefulWidget {
  final String participantId;

  const EmaBanner({super.key, required this.participantId});

  @override
  State<EmaBanner> createState() => _EmaBannerState();
}

class _EmaBannerState extends State<EmaBanner> with WidgetsBindingObserver {
  final EmaRepository _repository = EmaRepository();
  EmaPrompt? _open;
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
    final prompt = await _repository.openPrompt(widget.participantId, DateTime.now());
    if (mounted && prompt?.id != _open?.id) setState(() => _open = prompt);
  }

  @override
  Widget build(BuildContext context) {
    final prompt = _open;
    if (prompt == null) return const SizedBox.shrink();

    final minutesLeft = prompt.expiresTime.difference(DateTime.now()).inMinutes;

    return Card(
      color: Colors.amber.shade100,
      margin: const EdgeInsets.only(bottom: 16),
      child: ListTile(
        leading: const Icon(Icons.notifications_active, color: Colors.deepOrange),
        title: const Text('Tienes un aviso por contestar'),
        subtitle: Text('Quedan $minutesLeft min'),
        trailing: const Icon(Icons.arrow_forward_ios, size: 18),
        onTap: () async {
          await Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => EmaPromptScreen(promptId: prompt.id!)),
          );
          _refresh();
        },
      ),
    );
  }
}
