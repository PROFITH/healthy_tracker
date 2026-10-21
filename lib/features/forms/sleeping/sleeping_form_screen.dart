// lib/features/forms/sleeping/sleeping_form_screen.dart

import 'package:flutter/material.dart';
import '../../../core/database/database_helper.dart';
import '../../ema/ema_prompt.dart';
import '../../ema/ema_repository.dart';
import '../../ema/morning_watcher.dart';
import '../../ema/time_range_field.dart';
import 'phone_use.dart';

/// Registro de un periodo de descanso (sueño nocturno o siesta).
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

  static const night = 'Sueño Nocturno';
  static const nap = 'Siesta';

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
  bool _isSaving = false;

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
          ElevatedButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Sí, guardar')),
        ],
      ),
    );
    return ok == true;
  }

  void _saveSleepingLog() async {
    if (!_end.isAfter(_start)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('La hora de despertarse debe ser posterior a la de acostarse.')),
      );
      return;
    }
    if (!await _confirmUnusual() || !mounted) return;

    setState(() => _isSaving = true);

    try {
      final logData = {
        'participant_id': widget.participantId,
        'sleep_type': _selectedSleepType,
        'start_time': _start.toIso8601String(),
        'end_time': _end.toIso8601String(),
        'quality_rating': _qualityRating,
        'awakenings': _awakeningsCount,
        'notes': _notesController.text.trim(),
        'is_synced': 0,
      };

      await DatabaseHelper.instance.insertSleepingLog(logData);
      await MorningWatcher.syncFired(EmaRepository());
      await EmaRepository().completeForForm(
        widget.participantId,
        EmaKind.sleep,
        DateTime.now(),
        promptId: widget.emaPromptId,
      );

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Registro de descanso guardado correctamente.'),
          backgroundColor: Colors.indigo,
        ),
      );

      Navigator.of(context).pop();
    } catch (e) {
      debugPrint('Error al guardar sleeping: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error al guardar: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Widget _sourceNote() {
    final style = TextStyle(color: Colors.grey.shade700, fontSize: 13);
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
      color: Colors.indigo.shade50,
      margin: const EdgeInsets.only(top: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '¿Te proponemos las horas solas?',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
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
    final night = _selectedSleepType == SleepingFormScreen.night;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Registrar sueño'),
        backgroundColor: Colors.indigo,
        foregroundColor: Colors.white,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '1. Tipo de periodo de descanso:',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            SegmentedButton<String>(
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

            const Divider(height: 32),

            Text(
              night ? '2. ¿A qué hora te acostaste y te despertaste?' : '2. ¿Cuándo empezó y acabó la siesta?',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            TimeRangeField(
              start: _start,
              end: _end,
              color: Colors.indigo,
              startLabel: night ? 'Me acosté' : 'Empezó',
              endLabel: night ? 'Me desperté' : 'Acabó',
              startIcon: Icons.bedtime,
              endIcon: Icons.wb_sunny,
              allowDayChange: true,
              onChanged: (start, end) => setState(() {
                _start = start;
                _end = end;
                _edited = true;
              }),
            ),
            const SizedBox(height: 4),
            _sourceNote(),
            if (_phoneAccess == false && _source != _Source.phone) _permissionCard(),

            const Divider(height: 32),

            const Text(
              '3. Calidad subjetiva del descanso:',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: List.generate(5, (index) {
                final ratingValue = index + 1;
                return IconButton(
                  iconSize: 36,
                  icon: Icon(
                    ratingValue <= _qualityRating ? Icons.star : Icons.star_border,
                    color: Colors.amber,
                  ),
                  onPressed: () => setState(() => _qualityRating = ratingValue),
                );
              }),
            ),
            Center(
              child: Text(
                _getRatingText(_qualityRating),
                style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.indigo),
              ),
            ),

            const Divider(height: 32),

            Text(
              night ? '4. ¿Cuántas veces te despertaste durante la noche?' : '4. ¿Cuántas veces te despertaste?',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  icon: const Icon(Icons.remove_circle_outline, size: 32),
                  onPressed: _awakeningsCount > 0 ? () => setState(() => _awakeningsCount--) : null,
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20.0),
                  child: Text(
                    '$_awakeningsCount',
                    style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.add_circle_outline, size: 32),
                  onPressed: () => setState(() => _awakeningsCount++),
                ),
              ],
            ),

            const Divider(height: 32),

            const Text(
              '5. Observaciones (opcional):',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _notesController,
              maxLines: 2,
              decoration: const InputDecoration(
                hintText: 'Ej. Tardé en conciliar el sueño...',
                border: OutlineInputBorder(),
              ),
            ),

            const SizedBox(height: 24),

            ElevatedButton.icon(
              key: const ValueKey('sleep_save'),
              onPressed: _isSaving ? null : _saveSleepingLog,
              icon: const Icon(Icons.save),
              label: _isSaving
                  ? const CircularProgressIndicator(color: Colors.white)
                  : const Text('GUARDAR', style: TextStyle(fontSize: 16)),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.indigo,
                foregroundColor: Colors.white,
                minimumSize: const Size(double.infinity, 50),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _getRatingText(int rating) {
    switch (rating) {
      case 1:
        return '1 - Muy mala';
      case 2:
        return '2 - Mala';
      case 3:
        return '3 - Regular';
      case 4:
        return '4 - Buena';
      case 5:
        return '5 - Excelente';
      default:
        return '';
    }
  }
}
