// lib/features/forms/sleeping/sleeping_form_screen.dart

import 'package:flutter/material.dart';

import '../../../core/database/database_helper.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/form_section.dart';
import '../../../core/widgets/save_button.dart';
import '../../ema/ema_prompt.dart';
import '../../ema/ema_repository.dart';
import '../../ema/ema_service.dart';
import '../../ema/morning_watcher.dart';
import '../../ema/time_range_field.dart';
import 'phone_use.dart';

/// «Registrar sueño»: una noche o una siesta.
///
/// Las horas se proponen solas: en Android, con el permiso de uso del móvil,
/// el último bloqueo de la noche y el primer desbloqueo de la mañana; sin él,
/// las del último registro del mismo tipo. El participante solo corrige.
class SleepingFormScreen extends StatefulWidget {
  final String participantId;

  /// Aviso de sueño que abrió el formulario, si lo hubo.
  final int? emaPromptId;

  /// Para las pruebas: hora actual y eventos del móvil.
  final DateTime Function()? now;
  final Future<List<PhoneEvent>?> Function(DateTime from, DateTime to)? phoneEvents;

  const SleepingFormScreen({
    super.key,
    required this.participantId,
    this.emaPromptId,
    this.now,
    this.phoneEvents,
  });

  static const color = Colors.indigo;
  static const night = 'Sueño Nocturno';
  static const nap = 'Siesta';

  /// «4 · Buena»: el rótulo de cada número de estrellas.
  static String ratingText(int rating) => switch (rating) {
        1 => '1 · Muy mala',
        2 => '2 · Mala',
        3 => '3 · Regular',
        4 => '4 · Buena',
        5 => '5 · Excelente',
        _ => '',
      };

  @override
  State<SleepingFormScreen> createState() => _SleepingFormScreenState();
}

/// De dónde salen las horas propuestas.
enum _Source { phone, habitual, standard }

class _SleepingFormScreenState extends State<SleepingFormScreen> with WidgetsBindingObserver {
  String _selectedSleepType = SleepingFormScreen.night;

  late DateTime _start;
  late DateTime _end;
  _Source _source = _Source.standard;
  bool _edited = false;

  /// null: aún no se sabe; false: Android sin permiso de uso.
  bool? _phoneAccess;

  int _qualityRating = 4;
  int _awakeningsCount = 0;

  final TextEditingController _notesController = TextEditingController();
  bool _saving = false;

  DateTime _now() => (widget.now ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final standard = _standardTimes(_selectedSleepType);
    _start = standard.$1;
    _end = standard.$2;
    _propose();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _notesController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Vuelve de Ajustes tras dar el permiso: propone las horas del móvil.
    if (state == AppLifecycleState.resumed && _phoneAccess == false) _propose();
  }

  (DateTime, DateTime) _standardTimes(String type) {
    final now = _now();
    if (type == SleepingFormScreen.nap) {
      final end = DateTime(now.year, now.month, now.day, now.hour, now.minute - now.minute % 5);
      return (end.subtract(const Duration(minutes: 45)), end);
    }
    return (
      DateTime(now.year, now.month, now.day - 1, 23),
      DateTime(now.year, now.month, now.day, 7),
    );
  }

  /// Horas de un registro anterior llevadas a la última noche (o a hoy).
  (DateTime, DateTime)? _habitualTimes(Map<String, dynamic>? log, String type) {
    if (log == null) return null;
    final start = DateTime.tryParse(log['start_time']?.toString() ?? '');
    final end = DateTime.tryParse(log['end_time']?.toString() ?? '');
    if (start == null || end == null || !end.isAfter(start)) return null;
    final now = _now();
    final endToday = DateTime(now.year, now.month, now.day, end.hour, end.minute);
    final days = TimeRangeField.daysBetween(start, end);
    final startDay = DateTime(now.year, now.month, now.day - days);
    final startProjected = DateTime(startDay.year, startDay.month, startDay.day, start.hour, start.minute);
    if (type == SleepingFormScreen.nap && endToday.isAfter(now)) return null;
    return (startProjected, endToday);
  }

  Future<void> _propose() async {
    final type = _selectedSleepType;
    final now = _now();
    (DateTime, DateTime)? times;
    var source = _Source.standard;

    bool? access;
    List<PhoneEvent>? events;
    if (widget.phoneEvents != null) {
      events = await widget.phoneEvents!(DateTime(now.year, now.month, now.day - 1, 12), now);
      access = events != null;
    } else if (PhoneUse.supported) {
      access = await PhoneUse.hasAccess();
      if (access) events = await PhoneUse.events(DateTime(now.year, now.month, now.day - 1, 12), now);
    }
    if (events != null && events.isNotEmpty) {
      final gap = type == SleepingFormScreen.night ? PhoneUse.lastNight(events, now) : PhoneUse.lastNap(events, now);
      if (gap != null) {
        times = (_minute(gap.lastLock), _minute(gap.firstUnlock));
        source = _Source.phone;
      }
    }
    if (times == null) {
      try {
        final last = await DatabaseHelper.instance.lastSleepingLog(widget.participantId, type);
        times = _habitualTimes(last, type);
        if (times != null) source = _Source.habitual;
      } catch (e) {
        debugPrint('Sin registros de sueño anteriores: $e');
      }
    }
    times ??= _standardTimes(type);
    if (!mounted || type != _selectedSleepType) return;
    setState(() {
      _phoneAccess = access;
      if (!_edited) {
        _start = times!.$1;
        _end = times.$2;
        _source = source;
      }
    });
  }

  static DateTime _minute(DateTime t) => DateTime(t.year, t.month, t.day, t.hour, t.minute);

  Future<bool> _confirmUnusual() async {
    final hours = _end.difference(_start).inMinutes / 60.0;
    final night = _selectedSleepType == SleepingFormScreen.night;
    final unusual = night ? (hours < 2 || hours > 14) : hours > 4;
    if (!unusual) return true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Son correctas las horas?'),
        content: Text(
          'Has puesto ${hours.toStringAsFixed(1).replaceAll('.', ',')} h de '
          '${night ? 'sueño' : 'siesta'}: de ${TimeRangeField.dayLabel(_start)} a las ${TimeRangeField.clock(_start)} '
          'a ${TimeRangeField.dayLabel(_end)} a las ${TimeRangeField.clock(_end)}.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Corregir')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Sí, guardar')),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _save() async {
    if (!_end.isAfter(_start)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('La hora de despertarte debe ser posterior a la de acostarte.')),
      );
      return;
    }
    if (!await _confirmUnusual() || !mounted) return;

    setState(() => _saving = true);
    try {
      await DatabaseHelper.instance.insertSleepingLog({
        'participant_id': widget.participantId,
        'sleep_type': _selectedSleepType,
        'start_time': _start.toIso8601String(),
        'end_time': _end.toIso8601String(),
        'quality_rating': _qualityRating,
        'awakenings': _awakeningsCount,
        'notes': _notesController.text.trim(),
        'is_synced': 0,
      });
      final repository = EmaRepository();
      await MorningWatcher.syncFired(repository);
      final closed = await repository.closeForForm(
        widget.participantId,
        EmaKind.sleep,
        DateTime.now(),
        promptId: widget.emaPromptId,
      );
      if (closed != null) await EmaService.dismissNotification(closed);

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Sueño guardado. ¡Gracias!'), backgroundColor: SleepingFormScreen.color),
      );
      Navigator.of(context).pop();
    } catch (e) {
      debugPrint('Error al guardar sleeping: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('No se pudo guardar: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _sourceNote() {
    final style = context.hintStyle;
    if (_edited) return const SizedBox.shrink();
    switch (_source) {
      case _Source.phone:
        return Text(
          'Propuesto con el móvil: lo bloqueaste a las ${TimeRangeField.clock(_start)} y lo desbloqueaste a las '
          '${TimeRangeField.clock(_end)}. Corrígelo si te dormiste o despertaste a otra hora.',
          key: const ValueKey('sleep_source_phone'),
          style: style,
        );
      case _Source.habitual:
        return Text(
          'Propuesto con las horas de tu último registro. Corrígelo si hoy fue distinto.',
          key: const ValueKey('sleep_source_habitual'),
          style: style,
        );
      case _Source.standard:
        return Text('Toca cada hora para corregirla.', style: style);
    }
  }

  Widget _permissionCard() {
    return Card(
      key: const ValueKey('sleep_phone_permission'),
      color: context.tint(SleepingFormScreen.color),
      margin: const EdgeInsets.only(top: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('¿Te proponemos las horas solas?', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            const Text(
              'Con el permiso de «Acceso a datos de uso», la app propone la hora a la que bloqueaste el móvil '
              'por la noche y la del primer desbloqueo por la mañana. Solo lee cuándo se bloquea y desbloquea, '
              'no lo que haces con él.',
              style: TextStyle(fontSize: 13),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: PhoneUse.openSettings,
                icon: const Icon(Icons.settings),
                label: const Text('Dar permiso'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    const color = SleepingFormScreen.color;
    final night = _selectedSleepType == SleepingFormScreen.night;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Registrar sueño'),
        backgroundColor: color,
        foregroundColor: Colors.white,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 32),
        children: [
          FormSection(
            title: '¿Noche o siesta?',
            child: SegmentedButton<String>(
              segments: const [
                ButtonSegment(
                  value: SleepingFormScreen.night,
                  label: Text('Sueño nocturno'),
                  icon: Icon(Icons.nightlight_round),
                ),
                ButtonSegment(
                  value: SleepingFormScreen.nap,
                  label: Text('Siesta'),
                  icon: Icon(Icons.wb_sunny_outlined),
                ),
              ],
              selected: {_selectedSleepType},
              onSelectionChanged: (Set<String> newSelection) {
                setState(() {
                  _selectedSleepType = newSelection.first;
                  _edited = false;
                  final standard = _standardTimes(_selectedSleepType);
                  _start = standard.$1;
                  _end = standard.$2;
                  _source = _Source.standard;
                });
                _propose();
              },
            ),
          ),
          FormSection(
            title: night ? '¿A qué hora te acostaste y te despertaste?' : '¿Cuándo empezó y acabó la siesta?',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TimeRangeField(
                  start: _start,
                  end: _end,
                  color: color,
                  startLabel: night ? 'Me acosté' : 'Empezó',
                  endLabel: night ? 'Me desperté' : 'Acabó',
                  startIcon: Icons.bedtime,
                  endIcon: Icons.wb_sunny,
                  allowDayChange: true,
                  now: _now,
                  onChanged: (start, end) => setState(() {
                    _start = start;
                    _end = end;
                    _edited = true;
                  }),
                ),
                const SizedBox(height: 4),
                _sourceNote(),
                if (_phoneAccess == false && _source != _Source.phone) _permissionCard(),
              ],
            ),
          ),
          FormSection(
            title: night ? '¿Qué tal has dormido?' : '¿Qué tal la siesta?',
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: List.generate(5, (index) {
                    final ratingValue = index + 1;
                    return IconButton(
                      key: ValueKey('sleep_star_$ratingValue'),
                      iconSize: 40,
                      icon: Icon(ratingValue <= _qualityRating ? Icons.star : Icons.star_border, color: Colors.amber),
                      onPressed: () => setState(() => _qualityRating = ratingValue),
                    );
                  }),
                ),
                Text(
                  SleepingFormScreen.ratingText(_qualityRating),
                  style: TextStyle(fontWeight: FontWeight.bold, color: context.accent(color)),
                ),
              ],
            ),
          ),
          FormSection(
            title: night ? '¿Cuántas veces te despertaste durante la noche?' : '¿Cuántas veces te despertaste?',
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  key: const ValueKey('sleep_awakenings_minus'),
                  icon: const Icon(Icons.remove_circle_outline, size: 36),
                  onPressed: _awakeningsCount > 0 ? () => setState(() => _awakeningsCount--) : null,
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Text(
                    '$_awakeningsCount',
                    key: const ValueKey('sleep_awakenings'),
                    style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
                  ),
                ),
                IconButton(
                  key: const ValueKey('sleep_awakenings_plus'),
                  icon: const Icon(Icons.add_circle_outline, size: 36),
                  onPressed: () => setState(() => _awakeningsCount++),
                ),
              ],
            ),
          ),
          FormSection(
            title: 'Algo más (opcional)',
            child: TextField(
              controller: _notesController,
              maxLines: 2,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                hintText: 'Ej. tardé en dormirme',
                border: OutlineInputBorder(),
              ),
            ),
          ),
          SaveButton(key: const ValueKey('sleep_save'), color: color, saving: _saving, onPressed: _save),
        ],
      ),
    );
  }
}
