// lib/features/ema/ema_settings_screen.dart

import 'package:flutter/material.dart';

import '../../core/constants/app_config.dart';
import 'ema_config.dart';
import 'ema_service.dart';
import 'morning_watcher.dart';

/// «Ajustes de avisos»: número de avisos, horas fijas y plazos. Lo ajusta el
/// equipo en la visita del Día 0; al guardar se rehacen los avisos que aún no
/// han saltado. Devuelve la configuración guardada.
class EmaSettingsScreen extends StatefulWidget {
  final AppStudyConfig config;

  /// Para las pruebas: qué hacer al guardar (por defecto, rehacer los avisos).
  final Future<void> Function(AppStudyConfig config)? onSaved;

  const EmaSettingsScreen({super.key, required this.config, this.onSaved});

  @override
  State<EmaSettingsScreen> createState() => _EmaSettingsScreenState();
}

class _EmaSettingsScreenState extends State<EmaSettingsScreen> {
  late EmaConfig _ema = widget.config.ema;
  bool _saving = false;

  void _set(EmaConfig ema) => setState(() => _ema = ema);

  Future<int?> _pickClock(int minutes, String help) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60),
      helpText: help,
    );
    return picked == null ? null : picked.hour * 60 + picked.minute;
  }

  Widget _clockTile(String key, String title, int minutes, void Function(int) onChanged, {String? subtitle}) =>
      ListTile(
        key: ValueKey('ema_settings_$key'),
        title: Text(title),
        subtitle: subtitle == null ? null : Text(subtitle),
        trailing: Text(EmaConfig.formatClock(minutes), style: const TextStyle(fontSize: 18)),
        onTap: () async {
          final value = await _pickClock(minutes, title);
          if (value != null) onChanged(value);
        },
      );

  Widget _numberTile(
    String key,
    String title,
    int value,
    int min,
    int max,
    void Function(int) onChanged, {
    String? subtitle,
    int step = 1,
  }) => ListTile(
    title: Text(title),
    subtitle: subtitle == null ? null : Text(subtitle),
    trailing: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          key: ValueKey('ema_settings_${key}_minus'),
          icon: const Icon(Icons.remove_circle_outline),
          onPressed: value - step >= min ? () => onChanged(value - step) : null,
        ),
        SizedBox(
          width: 40,
          child: Text(
            '$value',
            key: ValueKey('ema_settings_${key}_value'),
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 18),
          ),
        ),
        IconButton(
          key: ValueKey('ema_settings_${key}_plus'),
          icon: const Icon(Icons.add_circle_outline),
          onPressed: value + step <= max ? () => onChanged(value + step) : null,
        ),
      ],
    ),
  );

  String _summary() {
    final fixed = _ema.fixedPrompts.entries.toList()..sort((a, b) => a.key.compareTo(b.key));
    final label = {
      FixedPromptKind.sleep: 'sueño',
      FixedPromptKind.meal: 'comida',
      FixedPromptKind.exercise: 'cierre del día',
      FixedPromptKind.last: 'último',
    };
    final parts = [for (final e in fixed) '${EmaConfig.formatClock(e.key)} ${label[e.value]}'];
    return 'Cada día: ${parts.join(' · ')} y ${_ema.randomPerDay} al azar entre '
        '${EmaConfig.formatClock(_ema.firstMinute)} y ${EmaConfig.formatClock(_ema.lastMinute)}.';
  }

  Future<void> _save() async {
    final problems = _ema.validate();
    if (problems.isNotEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(problems.join('\n')), backgroundColor: Colors.red));
      return;
    }
    setState(() => _saving = true);
    final config = widget.config.withEma(_ema);
    await _ema.save();
    await (widget.onSaved ?? (c) => EmaService().rebuild(c))(config);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Ajustes guardados. Avisos pendientes rehechos.'), backgroundColor: Colors.teal),
    );
    Navigator.of(context).pop(_ema);
  }

  @override
  Widget build(BuildContext context) {
    final meals = [..._ema.mealMinutes]..sort();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Ajustes de avisos'),
        backgroundColor: Colors.teal,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            key: const ValueKey('ema_settings_defaults'),
            tooltip: 'Valores por defecto',
            icon: const Icon(Icons.restart_alt),
            onPressed: () => _set(const EmaConfig()),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          SwitchListTile(
            key: const ValueKey('ema_settings_enabled'),
            title: const Text('Avisos activados'),
            value: _ema.enabled,
            onChanged: (v) => _set(_ema.copyWith(enabled: v)),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Text(_summary(), key: const ValueKey('ema_settings_summary'), style: const TextStyle(fontSize: 15)),
          ),
          const Divider(),
          _numberTile(
            'total',
            'Avisos por día',
            _ema.totalPerDay,
            _ema.fixedPrompts.length,
            20,
            (v) => _set(_ema.copyWith(totalPerDay: v)),
            subtitle: 'Incluye los de hora fija; el resto son al azar',
          ),
          _clockTile(
            'first',
            'Primer aviso (sueño)',
            _ema.firstMinute,
            (v) => _set(_ema.copyWith(firstMinute: v)),
            subtitle: MorningWatcher.supported && _ema.unlockDetection
                ? 'Hora límite: antes, salta al primer desbloqueo'
                : null,
          ),
          SwitchListTile(
            key: const ValueKey('ema_settings_unlock'),
            title: const Text('Lanzar el primer aviso al desbloquear el móvil'),
            subtitle: Text(
              MorningWatcher.supported
                  ? 'Al primer desbloqueo de la mañana; si no, a la hora del primer aviso'
                  : 'Solo en Android; en este teléfono salta a la hora del primer aviso',
            ),
            value: _ema.unlockDetection,
            onChanged: (v) => _set(_ema.copyWith(unlockDetection: v)),
          ),
          if (_ema.unlockDetection)
            _clockTile(
              'watch',
              'Desbloqueos que cuentan desde',
              _ema.morningWatchMinute,
              (v) => _set(_ema.copyWith(morningWatchMinute: v)),
            ),
          _clockTile(
            'last',
            'Último aviso',
            _ema.lastMinute,
            (v) => _set(_ema.copyWith(lastMinute: v)),
            subtitle: '«¿Qué estabas haciendo?» a esta hora',
          ),
          _clockTile(
            'exercise',
            'Aviso de ejercicio',
            _ema.exerciseMinute,
            (v) => _set(_ema.copyWith(exerciseMinute: v)),
          ),
          for (var i = 0; i < meals.length; i++)
            ListTile(
              key: ValueKey('ema_settings_meal_$i'),
              title: Text('Aviso de comida ${i + 1}'),
              leading: IconButton(
                tooltip: 'Quitar',
                icon: const Icon(Icons.delete_outline),
                onPressed: () =>
                    _set(_ema.copyWith(mealMinutes: [...meals]..removeAt(i), totalPerDay: _ema.totalPerDay - 1)),
              ),
              trailing: Text(EmaConfig.formatClock(meals[i]), style: const TextStyle(fontSize: 18)),
              onTap: () async {
                final value = await _pickClock(meals[i], 'Aviso de comida ${i + 1}');
                if (value != null) _set(_ema.copyWith(mealMinutes: [...meals]..[i] = value));
              },
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const ValueKey('ema_settings_add_meal'),
              icon: const Icon(Icons.add),
              label: const Text('Añadir aviso de comida'),
              onPressed: () async {
                final value = await _pickClock(14 * 60, 'Nuevo aviso de comida');
                if (value != null) {
                  _set(_ema.copyWith(mealMinutes: [...meals, value], totalPerDay: _ema.totalPerDay + 1));
                }
              },
            ),
          ),
          const Divider(),
          _numberTile('days', 'Días con avisos', _ema.days, 1, 14, (v) => _set(_ema.copyWith(days: v))),
          _numberTile(
            'gap',
            'Separación mínima (min)',
            _ema.minGapMinutes,
            15,
            120,
            (v) => _set(_ema.copyWith(minGapMinutes: v)),
            step: 5,
          ),
          _numberTile(
            'expiry',
            'Minutos para contestar (al azar y último)',
            _ema.expiryMinutes,
            15,
            240,
            (v) => _set(_ema.copyWith(expiryMinutes: v)),
            subtitle: 'La notificación sigue en la barra hasta que pasan',
            step: 15,
          ),
          _numberTile(
            'fixed_expiry',
            'Minutos para contestar (sueño, comida, ejercicio)',
            _ema.fixedExpiryMinutes,
            15,
            720,
            (v) => _set(_ema.copyWith(fixedExpiryMinutes: v)),
            step: 15,
          ),
          _numberTile(
            'recall',
            'Periodo previo propuesto (min)',
            _ema.recallMinutes,
            5,
            240,
            (v) => _set(_ema.copyWith(recallMinutes: v)),
            step: 5,
          ),
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: FilledButton.icon(
              key: const ValueKey('ema_settings_save'),
              onPressed: _saving ? null : _save,
              icon: const Icon(Icons.save),
              label: const Text('Guardar y rehacer los avisos pendientes'),
            ),
          ),
        ],
      ),
    );
  }
}
