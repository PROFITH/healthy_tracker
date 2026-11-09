// lib/features/strap_days/strap_day_screen.dart

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/export/records_export.dart';
import '../../core/theme/app_theme.dart';
import '../cooper/heart_rate_monitor.dart';
import 'strap_day_service.dart';
import 'strap_days.dart';
import 'strap_recorder.dart';

/// La grabación de la banda en curso. Vive fuera de la pantalla: al salir de
/// ella (o apagar la pantalla) la banda sigue grabando, con el servicio en
/// primer plano de Android (`StrapRecordingService.kt`) que mantiene la app
/// viva.
class StrapSession extends ChangeNotifier {
  StrapSession._();
  static final StrapSession instance = StrapSession._();

  static const _channel = MethodChannel('healthy_tracker/strap');

  /// Para las pruebas: fuente de pulso falsa y sin servicio nativo.
  @visibleForTesting
  static HeartRateSource? sourceOverride;

  StrapRecorder? recorder;

  bool get recording => recorder?.recording ?? false;

  Future<void> start(String participantId, HeartRateDevice device, {DateTime? now}) async {
    var r = recorder;
    if (r == null || r.participantId != participantId) {
      await r?.dispose();
      r = StrapRecorder(participantId: participantId, source: sourceOverride);
      recorder = r;
    }
    await r.start(device, now: now);
    if (sourceOverride == null && defaultTargetPlatform == TargetPlatform.android) {
      try {
        await _channel.invokeMethod('start');
      } catch (e) {
        debugPrint('Banda: no se pudo arrancar el servicio en primer plano: $e');
      }
    }
    notifyListeners();
  }

  Future<void> stop() async {
    await recorder?.stop();
    if (sourceOverride == null && defaultTargetPlatform == TargetPlatform.android) {
      try {
        await _channel.invokeMethod('stop');
      } catch (_) {}
    }
    notifyListeners();
  }
}

/// Pantalla del día de banda: conectar la banda, ver que llega el pulso y
/// terminar al acostarse. También muestra los dos días y deja cambiar cada
/// uno una vez.
class StrapDayScreen extends StatefulWidget {
  final String participantId;
  final StrapDayPlan plan;
  final StrapDaysConfig config;
  final StrapDayService? service;
  final DateTime Function() now;

  const StrapDayScreen({
    super.key,
    required this.participantId,
    required this.plan,
    required this.config,
    this.service,
    this.now = DateTime.now,
  });

  static const color = Colors.red;

  @override
  State<StrapDayScreen> createState() => _StrapDayScreenState();
}

class _StrapDayScreenState extends State<StrapDayScreen> {
  late StrapDayPlan _plan = widget.plan;
  late final StrapDayService _service = widget.service ?? StrapDayService();
  final _session = StrapSession.instance;

  HeartRateSource? _scanSource;
  StreamSubscription<HeartRateDevice>? _scan;
  final Map<String, HeartRateDevice> _found = {};
  HeartRateDevice? _remembered;
  bool _starting = false;

  @override
  void initState() {
    super.initState();
    StrapRecorder.rememberedDevice().then((d) {
      if (mounted) setState(() => _remembered = d);
    });
  }

  @override
  void dispose() {
    _scan?.cancel();
    super.dispose();
  }

  bool get _isStrapDay => _plan.strapDayOn(widget.now()) != null;

  void _startScan() {
    _scan?.cancel();
    _scanSource ??= StrapSession.sourceOverride ?? BleHeartRateMonitor();
    _scan = _scanSource!.scan().listen((d) {
      if (mounted) setState(() => _found[d.id] = d);
    }, onError: (Object e) => debugPrint('Banda: no se pudo buscar: $e'));
    setState(() {});
  }

  Future<void> _start(HeartRateDevice device) async {
    setState(() => _starting = true);
    await _scan?.cancel();
    _scan = null;
    if (StrapSession.sourceOverride == null) await BleHeartRateMonitor.requestPermissions();
    await _session.start(widget.participantId, device, now: widget.now());
    if (mounted) setState(() => _starting = false);
  }

  Future<void> _stop() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('¿Terminar por hoy?'),
        content: const Text('Hazlo al acostarte, cuando te quites la banda.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Seguir grabando')),
          FilledButton(
            key: const ValueKey('strap_stop_confirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Terminar'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await _session.stop();
      if (mounted) setState(() {});
    }
  }

  Future<void> _swap(int index) async {
    final options = _plan.swapOptions(index, widget.now(), swapsPerDay: widget.config.swapsPerDay);
    if (options.isEmpty) return;
    DateTime? picked = options.first;
    final reason = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialog) => AlertDialog(
          title: const Text('Cambiar el día de banda'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Solo se puede cambiar una vez, por otro día del mismo tipo.'),
              RadioGroup<DateTime>(
                groupValue: picked,
                onChanged: (v) => setDialog(() => picked = v),
                child: Column(
                  children: [
                    for (final d in options)
                      RadioListTile<DateTime>(
                        key: ValueKey('strap_swap_option_${d.day}'),
                        value: d,
                        title: Text(strapDayLabel(d)),
                      ),
                  ],
                ),
              ),
              TextField(
                key: const ValueKey('strap_swap_reason'),
                controller: reason,
                decoration: const InputDecoration(labelText: '¿Por qué no puedes ese día?'),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancelar')),
            FilledButton(
              key: const ValueKey('strap_swap_confirm'),
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Cambiar'),
            ),
          ],
        ),
      ),
    );
    final target = picked;
    if (ok != true || target == null) return;
    final updated = await _service.swap(
      _plan,
      index,
      target,
      reason: reason.text,
      config: widget.config,
      now: widget.now(),
    );
    if (mounted) setState(() => _plan = updated);
  }

  Future<void> _saveFiles() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final files = await StrapRecorder.files();
      await _session.recorder?.flush();
      for (final f in files) {
        await RecordsExport.saveFileToDownloads(f, mime: 'text/csv');
      }
      messenger.showSnackBar(SnackBar(content: Text('${files.length} archivos en Descargas/healthy_tracker')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('No se pudieron guardar: $e')));
    }
  }

  Widget _days() {
    final today = widget.now();
    return Card(
      child: Column(
        children: [
          for (var i = 0; i < _plan.strapDays.length; i++)
            ListTile(
              key: ValueKey('strap_day_$i'),
              leading: Icon(Icons.event, color: context.accent(StrapDayScreen.color)),
              title: Text(strapDayLabel(_plan.strapDays[i].date)),
              subtitle: Text(_plan.strapDays[i].type == StrapDayType.weekday ? 'Día laborable' : 'Fin de semana'),
              trailing: _plan.swapOptions(i, today, swapsPerDay: widget.config.swapsPerDay).isEmpty
                  ? null
                  : TextButton(key: ValueKey('strap_swap_$i'), onPressed: () => _swap(i), child: const Text('Cambiar')),
            ),
        ],
      ),
    );
  }

  Widget _recording(StrapRecorder r) {
    return ValueListenableBuilder<HeartRateConnection>(
      valueListenable: r.source.connection,
      builder: (context, state, _) => ValueListenableBuilder<HeartRateSample?>(
        valueListenable: r.last,
        builder: (context, last, _) {
          final text = switch (state) {
            HeartRateConnection.connected => last == null ? 'Conectada, esperando pulso…' : '${last.bpm} lpm',
            HeartRateConnection.connecting => 'Conectando…',
            HeartRateConnection.disconnected => 'Desconectada: acerca el móvil a la banda',
          };
          return Card(
            color: context.tint(StrapDayScreen.color),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.favorite, color: state == HeartRateConnection.connected ? Colors.red : Colors.grey),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(text, key: const ValueKey('strap_status'), style: const TextStyle(fontSize: 20)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  const Text('Grabando. Puedes salir de la app y apagar la pantalla; lleva el móvil contigo.'),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    key: const ValueKey('strap_stop'),
                    onPressed: _stop,
                    icon: const Icon(Icons.stop),
                    label: const Text('Terminar al acostarme'),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _connect() {
    final devices = _found.values.toList()..sort((a, b) => b.rssi.compareTo(a.rssi));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Humedece los electrodos, ponte la banda y conéctala. Llévala hasta que te acuestes '
          '(quítatela solo para ducharte).',
        ),
        const SizedBox(height: 12),
        if (_remembered != null)
          FilledButton.icon(
            key: const ValueKey('strap_connect_remembered'),
            onPressed: _starting ? null : () => _start(_remembered!),
            icon: const Icon(Icons.bluetooth_connected),
            label: Text('Conectar ${_remembered!.name.isEmpty ? 'mi banda' : _remembered!.name}'),
          ),
        // La primera vez, buscar la banda es la acción principal del día.
        if (_remembered == null)
          FilledButton.icon(
            key: const ValueKey('strap_scan'),
            onPressed: _startScan,
            style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16)),
            icon: const Icon(Icons.bluetooth_searching),
            label: const Text('Buscar y conectar la banda'),
          )
        else
          TextButton(
            key: const ValueKey('strap_scan'),
            onPressed: _startScan,
            child: const Text('Buscar otra banda'),
          ),
        if (_scan != null && devices.isEmpty)
          const ListTile(leading: CircularProgressIndicator(), title: Text('Buscando…')),
        for (final d in devices)
          Card(
            child: ListTile(
              key: ValueKey('strap_device_${d.id}'),
              leading: const Icon(Icons.monitor_heart_outlined),
              title: Text(d.name.isEmpty ? 'Pulsómetro sin nombre' : d.name),
              subtitle: Text(d.id),
              onTap: _starting ? null : () => _start(d),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Días de banda'), backgroundColor: AppTheme.seed, foregroundColor: Colors.white),
      body: ListenableBuilder(
        listenable: _session,
        builder: (context, _) {
          final r = _session.recorder;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text('Tus días de banda', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              _days(),
              const SizedBox(height: 16),
              if (r != null && r.recording)
                _recording(r)
              else if (_isStrapDay)
                _connect()
              else
                Text(
                  'Hoy no toca la banda. Te avisaremos la víspera y la mañana de cada día.',
                  style: context.hintStyle,
                ),
              const SizedBox(height: 24),
              TextButton.icon(
                key: const ValueKey('strap_save_files'),
                onPressed: _saveFiles,
                icon: const Icon(Icons.save_alt),
                label: const Text('Guardar los archivos de la banda en Descargas'),
              ),
            ],
          );
        },
      ),
    );
  }
}
