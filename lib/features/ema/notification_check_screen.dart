// lib/features/ema/notification_check_screen.dart

import 'package:flutter/material.dart';

import '../../core/constants/app_config.dart';
import '../../core/services/notification_service.dart';
import 'ema_service.dart';
import 'morning_watcher.dart';

/// «Comprobar avisos»: estado de los permisos, avisos programados y dos
/// pruebas (una notificación ahora y un aviso real dentro de un minuto).
/// Pensada para revisar el teléfono con el participante el Día 0.
class NotificationCheckScreen extends StatefulWidget {
  final AppStudyConfig config;

  const NotificationCheckScreen({super.key, required this.config});

  @override
  State<NotificationCheckScreen> createState() => _NotificationCheckScreenState();
}

class _NotificationCheckScreenState extends State<NotificationCheckScreen> {
  final NotificationService _notifications = NotificationService();
  NotificationDiagnostics? _diag;
  int _morningPending = 0;
  String? _message;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    try {
      final diag = await _notifications.diagnostics();
      final morning = (await MorningWatcher.pending()).length;
      if (mounted) {
        setState(() {
          _diag = diag;
          _morningPending = morning;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _message = 'No se pudo leer el estado: $e');
    }
  }

  Future<void> _run(Future<void> Function() action, String done) async {
    try {
      await action();
      if (mounted) setState(() => _message = done);
    } catch (e) {
      if (mounted) setState(() => _message = 'Error: $e');
    }
    await _refresh();
  }

  Widget _row(String label, bool? ok, {String? fix, VoidCallback? onFix}) => ListTile(
        leading: Icon(
          ok == null ? Icons.help_outline : (ok ? Icons.check_circle : Icons.error),
          color: ok == null ? Colors.grey : (ok ? Colors.green : Colors.red),
        ),
        title: Text(label),
        subtitle: ok == false && fix != null ? Text(fix) : null,
        trailing: ok == false && onFix != null
            ? TextButton(onPressed: onFix, child: const Text('Arreglar'))
            : null,
      );

  @override
  Widget build(BuildContext context) {
    final d = _diag;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Comprobar avisos'),
        backgroundColor: Colors.teal,
        foregroundColor: Colors.white,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (d == null)
            const Center(child: CircularProgressIndicator())
          else ...[
            _row(
              'Notificaciones permitidas',
              d.notificationsEnabled,
              fix: 'Actívalas en Ajustes del teléfono > Aplicaciones > healthy_tracker > Notificaciones.',
              onFix: () => _run(_notifications.requestPermissions, 'Permiso solicitado.'),
            ),
            _row(
              'Avisos a la hora exacta',
              d.exactAlarmsAllowed,
              fix: 'Sin este permiso los avisos pueden llegar unos minutos tarde.',
              onFix: () => _run(_notifications.requestExactAlarms, 'Ajuste abierto.'),
            ),
            ListTile(
              leading: const Icon(Icons.schedule, color: Colors.teal),
              title: Text('Avisos programados en el teléfono: ${d.pendingCount + _morningPending}'),
              subtitle: widget.config.ema.enabled
                  ? null
                  : const Text('Los avisos están desactivados en «Ajustes de avisos».'),
            ),
            ListTile(
              leading: const Icon(Icons.lock_open, color: Colors.teal),
              title: const Text('Aviso de sueño al primer desbloqueo'),
              subtitle: Text(
                !MorningWatcher.supported
                    ? 'No disponible en este teléfono: el aviso de sueño salta a su hora.'
                    : widget.config.ema.unlockDetection
                        ? 'Activo. Avisos de sueño esperando al desbloqueo: $_morningPending.'
                        : 'Desactivado en «Ajustes de avisos»: el aviso de sueño salta a su hora.',
              ),
            ),
            if (d.lastError != null)
              ListTile(
                leading: const Icon(Icons.warning, color: Colors.red),
                title: const Text('Último error al programar'),
                subtitle: Text(d.lastError!),
              ),
          ],
          const Divider(height: 32),
          FilledButton.icon(
            onPressed: () => _run(
              _notifications.showTestNotification,
              'Enviada. Debe aparecer en la barra de notificaciones.',
            ),
            icon: const Icon(Icons.notifications),
            label: const Text('Mostrar una notificación ahora'),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: () => _run(
              () => EmaService().scheduleTestPrompt(widget.config),
              'Programado. Sal de la app o bloquea el teléfono: el aviso debe llegar en 1 minuto. '
              'Es un aviso de prueba y no se envía a REDCap.',
            ),
            icon: const Icon(Icons.timer),
            label: const Text('Aviso de prueba dentro de 1 minuto'),
          ),
          if (MorningWatcher.supported) ...[
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: () => _run(
                () => EmaService().scheduleUnlockTest(widget.config),
                'Bloquea el teléfono, espera 30 segundos y desbloquéalo: el aviso debe llegar al desbloquear '
                '(o a los 5 minutos si no lo desbloqueas). No se envía a REDCap.',
              ),
              icon: const Icon(Icons.lock_open),
              label: const Text('Prueba del aviso al desbloquear'),
            ),
          ],
          if (_message != null) ...[
            const SizedBox(height: 16),
            Text(_message!, style: const TextStyle(fontSize: 15)),
          ],
          const SizedBox(height: 24),
          Text(
            'Si la notificación inmediata llega pero el aviso programado no, revisa que el ahorro '
            'de batería no esté restringiendo la app (Ajustes > Batería > healthy_tracker > Sin restricciones).',
            style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}
