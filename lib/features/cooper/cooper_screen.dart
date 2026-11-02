// lib/features/cooper/cooper_screen.dart

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../core/services/notification_service.dart';
import '../../core/theme/app_theme.dart';
import 'cooper_config.dart';
import 'cooper_repository.dart';
import 'heart_rate_monitor.dart';

/// Señales de la prueba: el aviso programado del final (suena aunque la
/// pantalla se apague), los pitidos y la pantalla encendida.
abstract class CooperCues {
  Future<void> scheduleEnd(DateTime when);
  Future<void> cancelEnd();

  /// Cuenta atrás (3, 2, 1) y cada minuto.
  void beep();

  /// El «ya» y el final.
  void longBeep();
  Future<void> keepScreenOn(bool on);
}

class DeviceCooperCues implements CooperCues {
  const DeviceCooperCues();

  @override
  Future<void> scheduleEnd(DateTime when) async {
    try {
      await NotificationService().scheduleCooperEnd(when);
    } catch (e) {
      debugPrint('No se pudo programar el aviso del final de la prueba de Cooper: $e');
    }
  }

  @override
  Future<void> cancelEnd() async {
    try {
      await NotificationService().cancelCooperEnd();
    } catch (_) {}
  }

  @override
  void beep() {
    SystemSound.play(SystemSoundType.alert);
    HapticFeedback.mediumImpact();
  }

  @override
  void longBeep() {
    SystemSound.play(SystemSoundType.alert);
    HapticFeedback.vibrate();
    Future.delayed(const Duration(milliseconds: 300), () {
      SystemSound.play(SystemSoundType.alert);
      HapticFeedback.vibrate();
    });
  }

  @override
  Future<void> keepScreenOn(bool on) async {
    try {
      on ? await WakelockPlus.enable() : await WakelockPlus.disable();
    } catch (_) {}
  }
}

enum _Stage { connect, ready, countdown, running, result, saved }

/// «Prueba de Cooper»: correr 12 min la mayor distancia posible. La guía el
/// móvil del participante, en su bolsillo y conectado a la banda de pecho
/// (Polar H10 u otra con el servicio estándar de frecuencia cardiaca), porque
/// el ordenador del laboratorio pierde la conexión Bluetooth en cuanto el
/// participante se aleja. El evaluador/a cuenta las vueltas y, al terminar,
/// escribe las vueltas y los metros de la última en el móvil.
class CooperScreen extends StatefulWidget {
  final String participantId;
  final CooperConfig config;
  final HeartRateSource? source;
  final CooperRepository? repository;
  final CooperCues cues;

  /// Reloj y duraciones (para las pruebas).
  final DateTime Function() now;
  final Duration testDuration;
  final Duration countdown;
  final Duration recovery;

  const CooperScreen({
    super.key,
    required this.participantId,
    required this.config,
    this.source,
    this.repository,
    this.cues = const DeviceCooperCues(),
    this.now = DateTime.now,
    this.testDuration = CooperConfig.testDuration,
    this.countdown = CooperConfig.countdown,
    this.recovery = CooperConfig.recovery,
  });

  static const color = Colors.deepOrange;

  @override
  State<CooperScreen> createState() => _CooperScreenState();
}

class _CooperScreenState extends State<CooperScreen> {
  late final HeartRateSource _source = widget.source ?? BleHeartRateMonitor();
  late final CooperRepository _repository = widget.repository ?? CooperRepository();
  late CooperConfig _config = widget.config;

  _Stage _stage = _Stage.connect;

  // Pulsómetro.
  final Map<String, HeartRateDevice> _found = {};
  StreamSubscription<HeartRateDevice>? _scan;
  StreamSubscription<HeartRateSample>? _hrSub;
  HeartRateDevice? _device;
  HeartRateSample? _lastHr;
  bool _recordHr = false;
  final List<HeartRateSample> _hr = [];

  // Tiempos.
  Timer? _timer;
  DateTime? _start;
  DateTime? _end;
  int _lastCue = -1;
  bool _completed = false;

  // Resultado.
  final _laps = TextEditingController();
  final _extra = TextEditingController();
  final _notes = TextEditingController();
  int? _rpe;
  int _incident = 0;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _hrSub = _source.samples.listen((s) {
      if (!mounted) return;
      setState(() => _lastHr = s);
      if (_recordHr) _hr.add(s);
    });
    _startScan();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _scan?.cancel();
    _hrSub?.cancel();
    _source.disconnect();
    widget.cues.keepScreenOn(false);
    if (_stage == _Stage.countdown || _stage == _Stage.running) widget.cues.cancelEnd();
    _laps.dispose();
    _extra.dispose();
    _notes.dispose();
    super.dispose();
  }

  void _startScan() {
    _scan?.cancel();
    _scan = _source.scan().listen((d) {
      if (mounted) setState(() => _found[d.id] = d);
    }, onError: (Object e) => debugPrint('No se pudo buscar pulsómetros: $e'));
  }

  Future<void> _connect(HeartRateDevice device) async {
    setState(() => _device = device);
    unawaited(_scan?.cancel());
    await _source.connect(device);
    _config = _config.copyWith(lastDeviceId: device.id);
    await _config.save();
  }

  void _withoutMonitor() {
    _scan?.cancel();
    _source.disconnect();
    setState(() {
      _device = null;
      _lastHr = null;
      _stage = _Stage.ready;
    });
  }

  // --- Prueba -------------------------------------------------------------

  void _begin() {
    final now = widget.now();
    _start = now.add(widget.countdown);
    _recordHr = _device != null;
    _hr.clear();
    _lastCue = -1;
    widget.cues.keepScreenOn(true);
    widget.cues.scheduleEnd(_start!.add(widget.testDuration));
    setState(() => _stage = _Stage.countdown);
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(milliseconds: 200), (_) => _tick());
  }

  void _tick() {
    final now = widget.now();
    switch (_stage) {
      case _Stage.countdown:
        final left = _start!.difference(now);
        if (left <= Duration.zero) {
          widget.cues.longBeep();
          _lastCue = 0;
          setState(() => _stage = _Stage.running);
          return;
        }
        final s = (left.inMilliseconds / 1000).ceil();
        if (s <= 3 && s != _lastCue) {
          _lastCue = s;
          widget.cues.beep();
        }
        setState(() {});
      case _Stage.running:
        final elapsed = now.difference(_start!);
        if (elapsed >= widget.testDuration) {
          _finish(completed: true, at: _start!.add(widget.testDuration));
          return;
        }
        // Un pitido y una vibración al cumplir cada minuto.
        final minute = elapsed.inSeconds ~/ 60;
        if (minute > _lastCue) {
          _lastCue = minute;
          widget.cues.beep();
        }
        setState(() {});
      case _Stage.result:
        // Recuperación: el pulso se graba hasta [recovery] después del final.
        if (_recordHr && now.difference(_end!) >= widget.recovery) _recordHr = false;
        setState(() {});
      default:
        break;
    }
  }

  void _finish({required bool completed, DateTime? at}) {
    _end = at ?? widget.now();
    _completed = completed;
    widget.cues.longBeep();
    widget.cues.keepScreenOn(false);
    if (!completed) widget.cues.cancelEnd();
    if (!completed && _incident == 0) _incident = 3;
    setState(() => _stage = _Stage.result);
  }

  Future<void> _cancelCountdown() async {
    _timer?.cancel();
    _recordHr = false;
    await widget.cues.cancelEnd();
    await widget.cues.keepScreenOn(false);
    setState(() => _stage = _Stage.ready);
  }

  int? get _lapsValue => int.tryParse(_laps.text.trim());
  double? get _extraValue => _extra.text.trim().isEmpty ? 0 : double.tryParse(_extra.text.trim().replaceAll(',', '.'));
  bool get _resultValid => _lapsValue != null && _lapsValue! >= 0 && _extraValue != null && _extraValue! >= 0;

  double get _distance => (_lapsValue ?? 0) * _config.lapMeters + (_extraValue ?? 0);

  Future<void> _save() async {
    if (!_resultValid || _saving) return;
    setState(() => _saving = true);
    _recordHr = false;
    _timer?.cancel();
    final result = CooperResult(
      participantId: widget.participantId,
      start: _start!,
      end: _end!,
      completed: _completed,
      lapMeters: _config.lapMeters,
      laps: _lapsValue!,
      extraMeters: _extraValue!,
      rpe: _rpe,
      incident: _incident,
      notes: _notes.text.trim(),
      hrDevice: _device?.label ?? '',
      hr: List.of(_hr),
    );
    try {
      await _repository.insert(result);
      await _source.disconnect();
      if (mounted) setState(() => _stage = _Stage.saved);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('No se pudo guardar: $e')));
      }
    }
  }

  // --- Pantallas ----------------------------------------------------------

  static String _clock(Duration d) {
    final s = d.inSeconds.clamp(0, 359999);
    return '${(s ~/ 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}';
  }

  Widget _hrChip() {
    return ValueListenableBuilder<HeartRateConnection>(
      valueListenable: _source.connection,
      builder: (context, state, _) {
        final text = switch (state) {
          HeartRateConnection.connected => _lastHr == null ? 'Conectado, esperando pulso…' : '${_lastHr!.bpm} lpm',
          HeartRateConnection.connecting => 'Conectando…',
          HeartRateConnection.disconnected => _device == null ? 'Sin pulsómetro' : 'Pulsómetro desconectado',
        };
        return Chip(
          key: const ValueKey('cooper_hr'),
          avatar: Icon(Icons.favorite, color: state == HeartRateConnection.connected ? Colors.red : Colors.grey),
          label: Text(text),
        );
      },
    );
  }

  Widget _connectStage() {
    final devices = _found.values.toList()
      ..sort((a, b) {
        if (a.id == _config.lastDeviceId) return -1;
        if (b.id == _config.lastDeviceId) return 1;
        return b.rssi.compareTo(a.rssi);
      });
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text('1. Conecta la banda de pecho', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        const Text('Humedece los electrodos y ponte la banda. Con el Bluetooth del móvil encendido, toca tu '
            'pulsómetro en la lista. Si usa otro móvil u ordenador (por ejemplo, el del laboratorio), '
            'desconéctalo antes.'),
        const SizedBox(height: 12),
        _hrChip(),
        const SizedBox(height: 8),
        if (devices.isEmpty)
          const ListTile(leading: CircularProgressIndicator(), title: Text('Buscando pulsómetros…')),
        for (final d in devices)
          Card(
            child: ListTile(
              key: ValueKey('cooper_device_${d.id}'),
              leading: const Icon(Icons.monitor_heart_outlined),
              title: Text(d.name.isEmpty ? 'Pulsómetro sin nombre' : d.name),
              subtitle: Text(d.id == _config.lastDeviceId ? '${d.id} · el último usado' : d.id),
              trailing: _device?.id == d.id ? const Icon(Icons.check_circle, color: Colors.green) : null,
              onTap: () => _connect(d),
            ),
          ),
        const SizedBox(height: 16),
        ValueListenableBuilder<HeartRateConnection>(
          valueListenable: _source.connection,
          builder: (context, state, _) => FilledButton(
            key: const ValueKey('cooper_next'),
            onPressed: state == HeartRateConnection.connected && _lastHr != null
                ? () => setState(() => _stage = _Stage.ready)
                : null,
            child: const Text('Seguir'),
          ),
        ),
        TextButton(onPressed: _startScan, child: const Text('Buscar otra vez')),
        TextButton(
          key: const ValueKey('cooper_without_hr'),
          onPressed: _withoutMonitor,
          child: const Text('Hacer la prueba sin pulsómetro'),
        ),
      ],
    );
  }

  Widget _readyStage() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text('2. Prepara la salida', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        const SizedBox(height: 12),
        _hrChip(),
        const SizedBox(height: 12),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Longitud de la vuelta'),
          trailing: DropdownButton<int>(
            key: const ValueKey('cooper_lap'),
            value: _config.lapMeters,
            items: [
              for (final m in {...CooperConfig.lapOptions, _config.lapMeters}.toList()..sort())
                DropdownMenuItem(value: m, child: Text('$m m')),
            ],
            onChanged: (m) {
              if (m == null) return;
              setState(() => _config = _config.copyWith(lapMeters: m));
              _config.save();
            },
          ),
        ),
        const SizedBox(height: 8),
        Text('Al pulsar «Empezar» hay una cuenta atrás de ${widget.countdown.inSeconds} s: guarda el móvil en el '
            'bolsillo y ve a la línea de salida. Con el pitido largo, corre ${widget.testDuration.inMinutes} min '
            'la mayor distancia que puedas. El móvil vibra cada minuto y avisa al final: entonces para y '
            'quédate donde estás para que midan los metros.'),
        const SizedBox(height: 24),
        FilledButton.icon(
          key: const ValueKey('cooper_start'),
          icon: const Icon(Icons.play_arrow),
          label: const Text('Empezar'),
          onPressed: _begin,
        ),
        if (_device == null)
          TextButton(
            onPressed: () {
              setState(() => _stage = _Stage.connect);
              _startScan();
            },
            child: const Text('Conectar un pulsómetro'),
          ),
      ],
    );
  }

  Widget _bigTime(String text, String caption) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(caption, style: const TextStyle(fontSize: 20)),
          Text(text, key: const ValueKey('cooper_clock'), style: const TextStyle(fontSize: 88, fontWeight: FontWeight.bold)),
        ],
      );

  Widget _countdownStage() {
    final left = _start!.difference(widget.now());
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _bigTime('${(left.inMilliseconds / 1000).ceil().clamp(0, 999)}', 'Ve a la salida'),
          const SizedBox(height: 16),
          _hrChip(),
          const SizedBox(height: 32),
          TextButton(onPressed: _cancelCountdown, child: const Text('Cancelar')),
        ],
      ),
    );
  }

  Widget _runningStage() {
    final elapsed = widget.now().difference(_start!);
    final left = widget.testDuration - elapsed;
    // En el bolsillo: la pantalla no responde a toques; solo se detiene
    // manteniendo pulsado el botón.
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _bigTime(_clock(left), '¡Corre!'),
          Text('Minuto ${elapsed.inMinutes + 1} de ${widget.testDuration.inMinutes}', style: const TextStyle(fontSize: 18)),
          const SizedBox(height: 16),
          _hrChip(),
          const SizedBox(height: 48),
          GestureDetector(
            key: const ValueKey('cooper_stop'),
            onLongPress: () => _finish(completed: false),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
              decoration: BoxDecoration(
                border: Border.all(color: Theme.of(context).colorScheme.error),
                borderRadius: BorderRadius.circular(32),
              ),
              child: Text('Mantén pulsado para detener',
                  style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _resultStage() {
    final recovering = _recordHr && _end != null;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(_completed ? '¡Tiempo!' : 'Prueba detenida',
            style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
        const SizedBox(height: 4),
        Text(_completed
            ? 'Quédate donde estás hasta que midan los metros de la última vuelta.'
            : 'Detenida a los ${_clock(_end!.difference(_start!))}.'),
        if (recovering) ...[
          const SizedBox(height: 8),
          Text('Grabando la recuperación: ${_clock(widget.recovery - widget.now().difference(_end!))}. '
              'Mejor de pie y sin hablar.'),
        ],
        const SizedBox(height: 8),
        _hrChip(),
        const SizedBox(height: 16),
        TextField(
          key: const ValueKey('cooper_laps'),
          controller: _laps,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: InputDecoration(labelText: 'Vueltas completas de ${_config.lapMeters} m'),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 8),
        TextField(
          key: const ValueKey('cooper_extra'),
          controller: _extra,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(labelText: 'Metros de la última vuelta incompleta'),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 12),
        if (_resultValid)
          Text('Distancia: ${_distance.toStringAsFixed(0)} m',
              key: const ValueKey('cooper_distance'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        const SizedBox(height: 12),
        const Text('Esfuerzo al terminar (0 nada, 10 máximo)'),
        Wrap(
          spacing: 4,
          children: [
            for (var i = 0; i <= 10; i++)
              ChoiceChip(
                key: ValueKey('cooper_rpe_$i'),
                label: Text('$i'),
                selected: _rpe == i,
                onSelected: (_) => setState(() => _rpe = i),
              ),
          ],
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<int>(
          key: const ValueKey('cooper_incident'),
          initialValue: _incident,
          decoration: const InputDecoration(labelText: 'Incidencias'),
          items: const [
            DropdownMenuItem(value: 0, child: Text('Sin incidencias')),
            DropdownMenuItem(value: 1, child: Text('Detenido por fatiga')),
            DropdownMenuItem(value: 2, child: Text('Dolor o molestia')),
            DropdownMenuItem(value: 3, child: Text('No completado')),
          ],
          onChanged: (v) => setState(() => _incident = v ?? 0),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _notes,
          decoration: const InputDecoration(labelText: 'Observaciones (opcional)'),
          maxLines: 2,
        ),
        const SizedBox(height: 16),
        FilledButton(
          key: const ValueKey('cooper_save'),
          onPressed: _resultValid && !_saving ? _save : null,
          child: Text(recovering ? 'Guardar (corta la recuperación)' : 'Guardar'),
        ),
      ],
    );
  }

  Widget _savedStage() => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.check_circle, size: 64, color: context.accent(Colors.green)),
              const SizedBox(height: 12),
              Text('Prueba guardada: ${_distance.toStringAsFixed(0)} m', style: const TextStyle(fontSize: 20)),
              const SizedBox(height: 8),
              const Text('Se envía con el resto de registros.', textAlign: TextAlign.center),
              const SizedBox(height: 24),
              FilledButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cerrar')),
            ],
          ),
        ),
      );

  Future<bool> _confirmLeave() async {
    if (_stage == _Stage.connect || _stage == _Stage.ready || _stage == _Stage.saved) return true;
    final leave = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('¿Salir de la prueba?'),
        content: const Text('Lo que no esté guardado se pierde.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Seguir')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Salir')),
        ],
      ),
    );
    return leave ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final body = switch (_stage) {
      _Stage.connect => _connectStage(),
      _Stage.ready => _readyStage(),
      _Stage.countdown => _countdownStage(),
      _Stage.running => _runningStage(),
      _Stage.result => _resultStage(),
      _Stage.saved => _savedStage(),
    };
    return PopScope(
      canPop: _stage == _Stage.connect || _stage == _Stage.ready || _stage == _Stage.saved,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (_stage == _Stage.running) return; // en el bolsillo, atrás no hace nada
        if (await _confirmLeave() && mounted) Navigator.of(this.context).pop();
      },
      child: Scaffold(
        appBar: _stage == _Stage.running || _stage == _Stage.countdown
            ? null
            : AppBar(
                title: const Text('Prueba de Cooper'),
                backgroundColor: context.tint(CooperScreen.color),
              ),
        body: SafeArea(child: body),
      ),
    );
  }
}
