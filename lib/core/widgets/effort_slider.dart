// lib/core/widgets/effort_slider.dart

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Esfuerzo percibido de 0 (reposo) a 10 (máximo), con el rótulo de cada
/// valor. Lo usan el registro de actividad, el de retirada del dispositivo y
/// las sesiones del aviso de ejercicio.
class EffortSlider extends StatelessWidget {
  /// null: aún sin elegir (la barra sale en gris y hay que tocarla).
  final double? value;
  final Color color;
  final ValueChanged<double>? onChanged;

  const EffortSlider({super.key, required this.value, required this.color, required this.onChanged});

  /// «6 · Algo intenso».
  static String label(int value) => '$value · ${describe(value)}';

  static String describe(int value) {
    if (value == 0) return 'Reposo, nada de esfuerzo';
    if (value <= 2) return 'Muy suave';
    if (value <= 4) return 'Moderado';
    if (value <= 6) return 'Algo intenso';
    if (value <= 8) return 'Muy intenso';
    return 'Máximo';
  }

  @override
  Widget build(BuildContext context) {
    final accent = context.accent(color);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      decoration: BoxDecoration(color: context.tint(color), borderRadius: BorderRadius.circular(12)),
      child: Column(
        children: [
          Text(
            value == null ? 'Toca la barra para elegir' : label(value!.round()),
            key: const ValueKey('effort_label'),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: accent),
          ),
          Slider(
            value: value ?? 5,
            min: 0,
            max: 10,
            divisions: 10,
            label: (value ?? 5).round().toString(),
            activeColor: value == null ? Theme.of(context).disabledColor : accent,
            inactiveColor: value == null ? Theme.of(context).disabledColor.withValues(alpha: 0.2) : null,
            onChanged: onChanged,
            // Sin elegir, la barra está en el 5: tocar ahí no cambia el valor y
            // el Slider no avisaría, así que el primer toque cuenta.
            onChangeStart: value == null && onChanged != null ? onChanged : null,
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('0 reposo', style: context.hintStyle),
              Text('5 moderado', style: context.hintStyle),
              Text('10 máximo', style: context.hintStyle),
            ],
          ),
        ],
      ),
    );
  }
}
