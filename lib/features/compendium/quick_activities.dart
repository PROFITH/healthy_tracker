// lib/features/compendium/quick_activities.dart

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/database/compendium_repository.dart';
import '../../core/theme/app_theme.dart';
import 'compendium_picker.dart';

/// Un botón de acceso rápido: una actividad del Compendio con un rótulo corto.
class QuickActivity {
  final String label;
  final CompendiumActivity activity;

  const QuickActivity(this.label, this.activity);

  Map<String, dynamic> toJson() => {
        'label': label,
        'code': activity.code,
        'heading': activity.heading,
        'description': activity.description,
        'mets': activity.mets,
      };

  factory QuickActivity.fromJson(Map<String, dynamic> json) => QuickActivity(
        json['label'].toString(),
        CompendiumActivity(
          code: json['code'].toString(),
          heading: json['heading'].toString(),
          description: json['description'].toString(),
          mets: (json['mets'] as num).toDouble(),
        ),
      );
}

/// Los 8 botones de actividad de acceso rápido del aviso aleatorio y de
/// «Actividad». Empiezan con posturas y movimientos básicos; cada actividad
/// guardada suma un uso, y una actividad del Compendio que no tiene botón
/// ocupa el sitio del botón menos usado (sin mover los demás, para que el
/// participante los encuentre siempre en el mismo sitio).
class QuickActivities {
  static const int size = 8;
  static const String _prefsKey = 'quick_activities';

  static const defaults = [
    QuickActivity('Tumbado', CompendiumActivity(
        code: '07011', heading: 'Inactividad', mets: 1.0,
        description: 'Tumbado tranquilo sin hacer nada, despierto en la cama, escuchando música (sin hablar ni leer)')),
    QuickActivity('Sentado', CompendiumActivity(
        code: '07021', heading: 'Inactividad', mets: 1.0, description: 'Sentado tranquilo, en general')),
    QuickActivity('De pie', CompendiumActivity(
        code: '07040', heading: 'Inactividad', mets: 1.3, description: 'De pie tranquilo (haciendo cola)')),
    QuickActivity('Caminando', CompendiumActivity(
        code: '17160', heading: 'Caminar', mets: 3.5, description: 'Caminar por placer')),
    QuickActivity('Corriendo', CompendiumActivity(
        code: '12020', heading: 'Correr', mets: 7.5, description: 'Trotar, en general, ritmo propio')),
    QuickActivity('En bici', CompendiumActivity(
        code: '01010', heading: 'Ciclismo', mets: 4.0,
        description: 'Bicicleta, menos de 16,1 km/h, ocio, para ir al trabajo o por placer')),
    QuickActivity('Tareas de casa', CompendiumActivity(
        code: '05010', heading: 'Actividades domésticas', mets: 3.3,
        description: 'Limpieza: barrer alfombras o suelos, en general')),
    QuickActivity('Gimnasio (pesas)', CompendiumActivity(
        code: '02052', heading: 'Ejercicios de acondicionamiento', mets: 5.0,
        description: 'Pesas: sentadillas, peso muerto, lento o explosivo')),
  ];

  static const _icons = {
    '07011': Icons.airline_seat_flat,
    '07021': Icons.event_seat,
    '07040': Icons.accessibility_new,
    '17160': Icons.directions_walk,
    '12020': Icons.directions_run,
    '01010': Icons.directions_bike,
    '05010': Icons.cleaning_services,
    '02052': Icons.fitness_center,
  };

  static IconData iconFor(QuickActivity quick) => _icons[quick.activity.code] ?? Icons.history;

  final List<QuickActivity> slots;
  final Map<String, int> counts;

  QuickActivities(this.slots, this.counts);

  static Future<QuickActivities> load() async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString(_prefsKey);
      if (raw != null) {
        final map = jsonDecode(raw) as Map<String, dynamic>;
        final slots = [
          for (final s in map['slots'] as List) QuickActivity.fromJson(Map<String, dynamic>.from(s as Map)),
        ];
        final counts = {
          for (final e in (map['counts'] as Map).entries) e.key.toString(): (e.value as num).toInt(),
        };
        if (slots.length == size) return QuickActivities(slots, counts);
      }
    } catch (e) {
      debugPrint('Botones de actividad guardados ilegibles: $e');
    }
    return QuickActivities(List.of(defaults), {});
  }

  Future<void> save() async => (await SharedPreferences.getInstance()).setString(
        _prefsKey,
        jsonEncode({'slots': [for (final s in slots) s.toJson()], 'counts': counts}),
      );

  /// Rótulo corto de una actividad sin botón: la descripción hasta la primera
  /// coma o paréntesis.
  static String shortLabel(CompendiumActivity activity) {
    final text = activity.description.split(RegExp(r'[,(]')).first.trim();
    return text.isEmpty ? activity.description : text;
  }

  /// Suma un uso de [activity] y, si no tiene botón, le da el del menos usado
  /// cuando lo supera (el último de los empatados).
  void recordUse(CompendiumActivity activity) {
    final n = (counts[activity.code] ?? 0) + 1;
    counts[activity.code] = n;
    if (slots.any((s) => s.activity.code == activity.code)) return;
    var weakest = slots.length - 1;
    for (var i = slots.length - 1; i >= 0; i--) {
      if ((counts[slots[i].activity.code] ?? 0) < (counts[slots[weakest].activity.code] ?? 0)) weakest = i;
    }
    if (n > (counts[slots[weakest].activity.code] ?? 0)) {
      slots[weakest] = QuickActivity(shortLabel(activity), activity);
    }
  }

  /// Guarda un uso de [activity] en el teléfono.
  static Future<void> use(CompendiumActivity activity) async {
    final quick = await load();
    quick.recordUse(activity);
    await quick.save();
  }
}

/// Los 8 botones y, debajo, «Otra actividad» para buscar en el Compendio.
class QuickActivityPicker extends StatefulWidget {
  final String participantId;
  final CompendiumActivity? selected;
  final ValueChanged<CompendiumActivity> onChanged;
  final Color color;
  final String searchTitle;
  final CompendiumRepository? repository;

  const QuickActivityPicker({
    super.key,
    required this.participantId,
    required this.selected,
    required this.onChanged,
    this.color = Colors.teal,
    this.searchTitle = 'Elige la actividad',
    this.repository,
  });

  @override
  State<QuickActivityPicker> createState() => _QuickActivityPickerState();
}

class _QuickActivityPickerState extends State<QuickActivityPicker> {
  List<QuickActivity> _slots = QuickActivities.defaults;

  @override
  void initState() {
    super.initState();
    QuickActivities.load().then((q) {
      if (mounted) setState(() => _slots = q.slots);
    });
  }

  Future<void> _search() async {
    final picked = await pickCompendiumActivity(
      context,
      participantId: widget.participantId,
      title: widget.searchTitle,
      repository: widget.repository,
    );
    if (picked != null && mounted) widget.onChanged(picked);
  }

  @override
  Widget build(BuildContext context) {
    final selected = widget.selected;
    final onButton = selected != null && _slots.any((s) => s.activity.code == selected.code);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 3.2,
          children: [
            for (final quick in _slots)
              _button(quick, selected?.code == quick.activity.code),
          ],
        ),
        const SizedBox(height: 8),
        Card(
          margin: EdgeInsets.zero,
          color: selected != null && !onButton ? context.tint(widget.color) : null,
          child: ListTile(
            key: const ValueKey('quick_activity_search'),
            leading: Icon(selected != null && !onButton ? Icons.check_circle : Icons.search, color: widget.color),
            title: Text(selected != null && !onButton ? selected.description : 'Otra actividad'),
            subtitle: Text(selected != null && !onButton ? selected.heading : 'Búscala en el Compendio'),
            trailing: const Icon(Icons.arrow_forward_ios, size: 16),
            onTap: _search,
          ),
        ),
      ],
    );
  }

  Widget _button(QuickActivity quick, bool isSelected) => OutlinedButton.icon(
        key: ValueKey('quick_activity_${quick.activity.code}'),
        onPressed: () => widget.onChanged(quick.activity),
        style: OutlinedButton.styleFrom(
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          backgroundColor: isSelected ? context.tint(widget.color) : null,
          side: BorderSide(color: isSelected ? widget.color : Theme.of(context).colorScheme.outlineVariant,
              width: isSelected ? 2 : 1),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        icon: Icon(isSelected ? Icons.check_circle : QuickActivities.iconFor(quick), color: widget.color),
        label: Text(quick.label, maxLines: 2, overflow: TextOverflow.ellipsis),
      );
}
