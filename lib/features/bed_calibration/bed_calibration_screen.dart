// lib/features/bed_calibration/bed_calibration_screen.dart

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/services/notification_service.dart';
import '../../core/theme/app_theme.dart';
import 'bed_calibration_config.dart';
import 'bed_calibration_repository.dart';

/// Aviso de fin de fase: notificación programada (por si la pantalla se
/// apaga) y sonido y vibración si la app está delante.
abstract class BedStepAlarm {
  Future<void> schedule(DateTime when, BedPhase phase);
  Future<void> cancel();
  void ring();
}

class NotificationBedStepAlarm implements BedStepAlarm {
  const NotificationBedStepAlarm();

  @override
  Future<void> schedule(DateTime when, BedPhase phase) async {
    try {
      await NotificationService().scheduleBedStepEnd(
        when: when,
        title: 'Prueba de la cama',
        body: 'Ha terminado el paso «${BedCalibrationScreen.titleOf(phase)}». Abre la app para seguir.',
      );
    } catch (e) {
      debugPrint('No se pudo programar el aviso de la prueba de la cama: $e');
    }
  }

  @override
  Future<void> cancel() async {
    try {
      await NotificationService().cancelBedStepEnd();
    } catch (_) {}
  }

  @override
  void ring() {
    SystemSound.play(SystemSoundType.alert);
    HapticFeedback.heavyImpact();
  }
}

/// «Prueba de la cama»: guía al participante, la primera noche en casa y con
/// el sensor ya bajo el colchón, por unos minutos con la cama vacía y otros
/// tumbado (y, si quiere, su pareja sola en su lado). Guarda la hora de
/// inicio y fin de cada fase; en el análisis fijan cómo es la señal con la
/// cama vacía y con la persona encima.
class BedCalibrationScreen extends StatefulWidget {
  final String participantId;
  final BedCalibrationConfig config;
  final BedCalibrationRepository? repository;
  final BedStepAlarm alarm;

  /// Reloj (para las pruebas).
  final DateTime Function() now;

  const BedCalibrationScreen({
    super.key,
    required this.participantId,
    required this.config,
    this.repository,
    this.alarm = const NotificationBedStepAlarm(),
    this.now = DateTime.now,
  });

  static const color = Colors.indigo;

  static String titleOf(BedPhase phase) => switch (phase) {
        BedPhase.empty => 'Cama vacía',
        BedPhase.lying => 'Tumbado',
        BedPhase.lyingLeft => 'Tumbado sobre el lado izquierdo',
        BedPhase.lyingRight => 'Tumbado sobre el lado derecho',
        BedPhase.partner => 'Tu pareja',
      };

  /// Qué hacer antes de pulsar «Empezar» en cada paso.
  static String beforeOf(BedPhase phase) => switch (phase) {
        BedPhase.empty => 'Sal de la cama. Cuando pulses «Empezar», nadie debe sentarse, tumbarse ni apoyarse '
            'en ella hasta que suene el aviso. Deja el móvil con sonido.',
        BedPhase.lying => 'Túmbate en tu lado de la cama, en la postura en la que sueles dormir. '
            'Cuando estés colocado, pulsa «Empezar» y quédate quieto hasta que suene el aviso.',
        BedPhase.lyingLeft => 'Túmbate en tu lado de la cama sobre el costado izquierdo. '
            'Cuando estés colocado, pulsa «Empezar» y quédate quieto hasta que suene el aviso.',
        BedPhase.lyingRight => 'Ahora date la vuelta y túmbate sobre el costado derecho. '
            'Cuando estés colocado, pulsa «Empezar» y quédate quieto hasta que suene el aviso.',
        BedPhase.partner => 'Solo si duermes acompañado: levántate y pide a tu pareja que se tumbe sola en su '
            'lado. Pulsa «Empezar» y no toques la cama hasta que suene el aviso.',
      };

  /// Qué hacer mientras corre el tiempo.
  static String duringOf(BedPhase phase) => switch (phase) {
        BedPhase.empty => 'Que nadie toque la cama.',
        BedPhase.partner => 'Que tu pareja se quede quieta en su lado; tú no toques la cama.',
        _ => 'Quédate quieto en la cama.',
      };

  @override
  State<BedCalibrationScreen> createState() => _BedCalibrationScreenState();
}

enum _Stage { intro, ready, running, done }

class _BedCalibrationScreenState extends State<BedCalibrationScreen> with WidgetsBindingObserver {
  late final BedCalibrationRepository _repository = widget.repository ?? BedCalibrationRepository();
  late final List<BedStep> _steps = widget.config.steps;

  _Stage _stage = _Stage.intro;
  int _index = 0;
  DateTime? _run;
  DateTime? _phaseStart;
  Timer? _timer;
  bool _saving = false;

  BedStep get _step => _steps[_index];
  DateTime get _phaseEnd => _phaseStart!.add(_step.duration);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _tick();
  }

  void _begin() {
    setState(() {
      _run = widget.now();
      _index = 0;
      _stage = _Stage.ready;
    });
  }

  Future<void> _startStep() async {
    final start = widget.now();
    setState(() {
      _phaseStart = start;
      _stage = _Stage.running;
    });
    await widget.alarm.schedule(start.add(_step.duration), _step.phase);
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  /// Comprueba si la fase en curso ha terminado (también al volver a la app).
  void _tick() {
    if (!mounted || _stage != _Stage.running || _saving) return;
    if (widget.now().isBefore(_phaseEnd)) {
      setState(() {});
      return;
    }
    _timer?.cancel();
    widget.alarm.ring();
    // La fase acaba a su hora prevista, aunque la app lo note más tarde.
    _finishPhase(_phaseEnd, BedPhaseStatus.done);
  }

  Future<void> _save(BedPhase phase, DateTime start, DateTime end, BedPhaseStatus status) =>
      _repository.insert(BedPhaseRecord(
        participantId: widget.participantId,
        run: _run!,
        phase: phase,
        start: start,
        end: end,
        status: status,
      ));

  Future<void> _finishPhase(DateTime end, BedPhaseStatus status) async {
    _saving = true;
    try {
      await _save(_step.phase, _phaseStart!, end, status);
    } finally {
      _saving = false;
    }
    if (!mounted) return;
    _next();
  }

  void _next() {
    setState(() {
      _phaseStart = null;
      if (_index + 1 < _steps.length) {
        _index++;
        _stage = _Stage.ready;
      } else {
        _stage = _Stage.done;
      }
    });
  }

  /// La pareja no está: se apunta como saltada y se sigue.
  Future<void> _skip() async {
    final now = widget.now();
    await _save(_step.phase, now, now, BedPhaseStatus.skipped);
    if (mounted) _next();
  }

  Future<bool> _confirmCancel() async {
    final cancel = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('¿Dejar la prueba?'),
        content: const Text('Lo que ya has terminado se guarda. Puedes repetir la prueba más tarde.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Seguir')),
          TextButton(
            key: const ValueKey('bed_cancel_confirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Dejarla'),
          ),
        ],
      ),
    );
    return cancel == true;
  }

  Future<void> _cancel() async {
    if (!await _confirmCancel()) return;
    _timer?.cancel();
    await widget.alarm.cancel();
    if (_stage == _Stage.running && _phaseStart != null) {
      await _save(_step.phase, _phaseStart!, widget.now(), BedPhaseStatus.cancelled);
    }
    if (mounted) Navigator.of(context).pop(false);
  }

  static String _clock(Duration d) {
    final s = d.isNegative ? 0 : d.inSeconds;
    return '${(s ~/ 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}';
  }

  static String _minutes(Duration d) {
    final m = d.inSeconds / 60;
    return m == m.roundToDouble() ? '${m.round()} min' : '${m.toStringAsFixed(1).replaceAll('.', ',')} min';
  }

  Widget _stepList() {
    return Column(
      children: [
        for (var i = 0; i < _steps.length; i++)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              _stage == _Stage.done || i < _index
                  ? Icons.check_circle
                  : i == _index && _stage != _Stage.intro
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
              color: context.accent(BedCalibrationScreen.color),
            ),
            title: Text(BedCalibrationScreen.titleOf(_steps[i].phase)),
            trailing: Text(_minutes(_steps[i].duration), style: context.hintStyle),
          ),
      ],
    );
  }

  Widget _body() {
    switch (_stage) {
      case _Stage.intro:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Esta prueba ayuda a saber, con el sensor que tienes bajo el colchón, cuándo estás en la cama. '
              'Hazla la primera noche, antes de acostarte.',
              style: TextStyle(fontSize: 16),
            ),
            const SizedBox(height: 12),
            Text(
              '1. Comprueba que el sensor está bajo el colchón, en tu lado y a la altura del pecho.\n'
              '2. Ten el móvil con sonido: avisa al terminar cada paso.\n'
              '3. Dura unos ${_minutes(widget.config.total)} en total.',
              style: const TextStyle(fontSize: 15, height: 1.4),
            ),
            const SizedBox(height: 12),
            _stepList(),
            const SizedBox(height: 16),
            FilledButton.icon(
              key: const ValueKey('bed_begin'),
              icon: const Icon(Icons.play_arrow),
              label: const Text('Empezar la prueba'),
              onPressed: _begin,
            ),
          ],
        );
      case _Stage.ready:
        final phase = _step.phase;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Paso ${_index + 1} de ${_steps.length}', style: context.hintStyle),
            const SizedBox(height: 4),
            Text(BedCalibrationScreen.titleOf(phase),
                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            Text(BedCalibrationScreen.beforeOf(phase), style: const TextStyle(fontSize: 16, height: 1.4)),
            const SizedBox(height: 8),
            Text('Dura ${_minutes(_step.duration)}.', style: context.hintStyle),
            const SizedBox(height: 20),
            FilledButton.icon(
              key: const ValueKey('bed_step_start'),
              icon: const Icon(Icons.timer_outlined),
              label: const Text('Empezar'),
              onPressed: _startStep,
            ),
            if (phase == BedPhase.partner) ...[
              const SizedBox(height: 8),
              OutlinedButton(
                key: const ValueKey('bed_skip'),
                onPressed: _skip,
                child: const Text('No duermo acompañado: saltar este paso'),
              ),
            ],
            const SizedBox(height: 24),
            _stepList(),
          ],
        );
      case _Stage.running:
        final left = _phaseEnd.difference(widget.now());
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Paso ${_index + 1} de ${_steps.length}', style: context.hintStyle),
            const SizedBox(height: 4),
            Text(BedCalibrationScreen.titleOf(_step.phase),
                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
            const SizedBox(height: 24),
            Center(
              child: Text(
                _clock(left),
                key: const ValueKey('bed_countdown'),
                style: TextStyle(
                  fontSize: 64,
                  fontWeight: FontWeight.w300,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: context.accent(BedCalibrationScreen.color),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(BedCalibrationScreen.duringOf(_step.phase),
                textAlign: TextAlign.center, style: const TextStyle(fontSize: 16)),
            const SizedBox(height: 8),
            Text('Sonará un aviso al terminar, aunque apagues la pantalla.',
                textAlign: TextAlign.center, style: context.hintStyle),
            const SizedBox(height: 24),
            _stepList(),
          ],
        );
      case _Stage.done:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Icon(Icons.check_circle, size: 56, color: context.accent(BedCalibrationScreen.color)),
            const SizedBox(height: 12),
            const Text('Prueba terminada', textAlign: TextAlign.center,
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            const Text(
              'Gracias. Ya puedes levantarte y, cuando quieras, acostarte como siempre. '
              'No muevas el sensor de debajo del colchón en toda la semana.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16, height: 1.4),
            ),
            const SizedBox(height: 20),
            FilledButton(
              key: const ValueKey('bed_close'),
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Cerrar'),
            ),
          ],
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final busy = _stage == _Stage.ready || _stage == _Stage.running;
    return PopScope(
      canPop: !busy,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _cancel();
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Prueba de la cama'),
          backgroundColor: AppTheme.seed,
          foregroundColor: Colors.white,
          actions: [
            if (busy)
              TextButton(
                key: const ValueKey('bed_cancel'),
                onPressed: _cancel,
                style: TextButton.styleFrom(foregroundColor: Colors.white),
                child: const Text('Dejar'),
              ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
          children: [_body()],
        ),
      ),
    );
  }
}
