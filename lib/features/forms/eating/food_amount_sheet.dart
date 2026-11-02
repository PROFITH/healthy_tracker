// lib/features/forms/eating/food_amount_sheet.dart

import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import 'food_units.dart';

/// Lo que devuelve la hoja de cantidad: el alimento guardado, o que se quitó.
class FoodAmountResult {
  final FoodItem? item;
  const FoodAmountResult.save(FoodItem this.item);
  const FoodAmountResult.remove() : item = null;
  bool get removed => item == null;
}

/// Hoja para decir cuánto se comió de un alimento: la cantidad, la unidad
/// (gramos, mililitros o una medida casera), el tamaño si la unidad lo
/// admite y, solo para gramos y mililitros, si se pesó en báscula.
Future<FoodAmountResult?> showFoodAmountSheet(BuildContext context, FoodItem initial, {bool editing = false}) {
  return showModalBottomSheet<FoodAmountResult>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
      child: _FoodAmountSheet(initial: initial, editing: editing),
    ),
  );
}

class _FoodAmountSheet extends StatefulWidget {
  final FoodItem initial;
  final bool editing;
  const _FoodAmountSheet({required this.initial, required this.editing});

  @override
  State<_FoodAmountSheet> createState() => _FoodAmountSheetState();
}

class _FoodAmountSheetState extends State<_FoodAmountSheet> {
  late FoodItem _item = widget.initial;
  late final TextEditingController _amount = TextEditingController(text: formatAmount(widget.initial.amount));

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  static double? _parse(String text) {
    final t = text.trim().replaceAll(',', '.');
    if (t == '½') return 0.5;
    if (t == '¼') return 0.25;
    final v = double.tryParse(t);
    return v != null && v > 0 ? v : null;
  }

  void _setAmount(double value) {
    setState(() => _item = _item.copyWith(amount: value));
    _amount.text = formatAmount(value);
    _amount.selection = TextSelection.collapsed(offset: _amount.text.length);
  }

  void _setUnit(FoodUnit unit) {
    final wasScale = _item.foodUnit.scale;
    var amount = _item.amount;
    // Al pasar de gramos a una medida casera (o al revés), una cantidad que
    // ya no tiene sentido vuelve a un valor típico.
    if (unit.scale && !wasScale) amount = 100;
    if (!unit.scale && wasScale) amount = 1;
    setState(() {
      _item = _item.copyWith(
        unit: unit.id,
        amount: amount,
        size: unit.sized ? (_item.size ?? 'mediano') : null,
        clearSize: !unit.sized,
        weighed: unit.scale ? _item.weighed : false,
      );
    });
    _amount.text = formatAmount(amount);
  }

  @override
  Widget build(BuildContext context) {
    final unit = _item.foodUnit;
    final energy = _item.energyKcal;
    final quick = unit.scale ? const [50.0, 100.0, 150.0, 200.0, 250.0] : const [0.5, 1.0, 2.0, 3.0];
    final step = unit.scale ? 10.0 : 0.5;
    final source = switch (_item.source) {
      'off' => 'Open Food Facts',
      'texto' => 'Escrito por ti',
      _ => 'BEDCA',
    };
    final kcal = _item.kcalPer100g;

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(_item.name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            Text(
              kcal == null ? source : '$source · ${kcal.round()} kcal / 100 g',
              style: context.hintStyle,
            ),
            const SizedBox(height: 16),
            const Text('¿Cuánto?', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.remove_circle_outline, size: 32),
                  onPressed: _item.amount > step ? () => _setAmount(_item.amount - step) : null,
                ),
                Expanded(
                  child: TextField(
                    key: const ValueKey('amount_field'),
                    controller: _amount,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      border: const OutlineInputBorder(),
                      suffixText: unit.label(_item.amount),
                    ),
                    onChanged: (text) {
                      final v = _parse(text);
                      if (v != null) setState(() => _item = _item.copyWith(amount: v));
                    },
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.add_circle_outline, size: 32),
                  onPressed: () => _setAmount(_item.amount + step),
                ),
              ],
            ),
            Wrap(
              spacing: 6,
              children: [
                for (final q in quick)
                  ActionChip(label: Text('${formatAmount(q)} ${unit.label(q)}'), onPressed: () => _setAmount(q)),
              ],
            ),
            const SizedBox(height: 12),
            const Text('Unidad', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 2,
              children: [
                for (final u in foodUnits)
                  ChoiceChip(
                    key: ValueKey('unit_${u.id}'),
                    label: Text(u.singular),
                    selected: u.id == unit.id,
                    onSelected: (_) => _setUnit(u),
                  ),
              ],
            ),
            if (unit.sized) ...[
              const SizedBox(height: 12),
              const Text('Tamaño', style: TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 6),
              SegmentedButton<String>(
                segments: [for (final s in foodSizes) ButtonSegment(value: s, label: Text(s))],
                selected: {_item.size ?? 'mediano'},
                onSelectionChanged: (s) => setState(() => _item = _item.copyWith(size: s.first)),
              ),
            ],
            if (unit.scale)
              SwitchListTile(
                key: const ValueKey('weighed_switch'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Lo he pesado en báscula'),
                subtitle: Text(_item.weighed ? 'Sí, con báscula' : 'No, lo he calculado a ojo'),
                value: _item.weighed,
                activeThumbColor: Colors.orange,
                onChanged: (v) => setState(() => _item = _item.copyWith(weighed: v)),
              ),
            if (energy != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  '≈ ${energy.round()} kcal${_item.gramsEstimated ? ' (estimado)' : ''}',
                  textAlign: TextAlign.end,
                  style: context.hintStyle,
                ),
              ),
            const SizedBox(height: 16),
            Row(
              children: [
                if (widget.editing)
                  TextButton.icon(
                    key: const ValueKey('amount_remove'),
                    onPressed: () => Navigator.of(context).pop(const FoodAmountResult.remove()),
                    icon: const Icon(Icons.delete_outline, color: Colors.red),
                    label: const Text('Quitar', style: TextStyle(color: Colors.red)),
                  ),
                const Spacer(),
                TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancelar')),
                const SizedBox(width: 8),
                ElevatedButton(
                  key: const ValueKey('amount_save'),
                  style: ElevatedButton.styleFrom(backgroundColor: Colors.orange, foregroundColor: Colors.white),
                  onPressed: _parse(_amount.text) == null
                      ? null
                      : () => Navigator.of(context).pop(FoodAmountResult.save(_item)),
                  child: Text(widget.editing ? 'Guardar' : 'Añadir'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
