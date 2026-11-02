// lib/features/forms/eating/food_units.dart

/// Unidad en la que el participante dice cuánto comió de un alimento.
class FoodUnit {
  final String id;
  final String singular;
  final String plural;

  /// Se puede medir en báscula (gramos o mililitros).
  final bool scale;

  /// Gramos (o ml) aproximados de una medida casera que no depende del
  /// alimento; null si depende (una unidad, una ración...).
  final double? grams;

  /// Admite tamaño (pequeño, mediano, grande).
  final bool sized;

  const FoodUnit(this.id, this.singular, this.plural, {this.scale = false, this.grams, this.sized = false});

  String label(double amount) => amount == 1 ? singular : plural;
}

/// Unidades más habituales en los registros dietéticos: peso y volumen, y
/// las medidas caseras para quien no pesa (2 zanahorias medianas, una
/// cucharada de aceite, un vaso de leche...).
const List<FoodUnit> foodUnits = [
  FoodUnit('g', 'g', 'g', scale: true, grams: 1),
  FoodUnit('ml', 'ml', 'ml', scale: true, grams: 1),
  FoodUnit('unidad', 'unidad', 'unidades', sized: true),
  FoodUnit('racion', 'ración', 'raciones', sized: true),
  FoodUnit('plato', 'plato', 'platos', sized: true),
  FoodUnit('rebanada', 'rebanada', 'rebanadas', sized: true),
  FoodUnit('loncha', 'loncha', 'lonchas'),
  FoodUnit('cucharada', 'cucharada', 'cucharadas', grams: 15),
  FoodUnit('cucharadita', 'cucharadita', 'cucharaditas', grams: 5),
  FoodUnit('taza', 'taza', 'tazas', grams: 200),
  FoodUnit('vaso', 'vaso', 'vasos', grams: 200),
  FoodUnit('puñado', 'puñado', 'puñados', grams: 30),
  FoodUnit('chorrito', 'chorrito', 'chorritos', grams: 10),
  FoodUnit('pizca', 'pizca', 'pizcas', grams: 0.5),
];

const List<String> foodSizes = ['pequeño', 'mediano', 'grande'];

FoodUnit unitById(String? id) =>
    foodUnits.firstWhere((u) => u.id == id, orElse: () => foodUnits.first);

/// "2", "1,5" o "½".
String formatAmount(double amount) {
  if (amount == 0.5) return '½';
  if (amount == 0.25) return '¼';
  if (amount == amount.roundToDouble()) return amount.toInt().toString();
  return amount.toStringAsFixed(amount * 10 == (amount * 10).roundToDouble() ? 1 : 2).replaceAll('.', ',');
}

/// Un alimento añadido a la comida, tal como se guarda en `foods_json`.
///
/// `grams` solo se conoce para gramos, mililitros y las medidas caseras de
/// tamaño fijo (marcadas con `grams_estimated`); la energía se calcula
/// cuando se conocen los gramos y las kcal por 100 g.
class FoodItem {
  final Object? id;
  final String name;
  final String source; // bedca, off o texto
  final double amount;
  final String unit;
  final String? size;
  final bool weighed;
  final double? kcalPer100g;

  const FoodItem({
    required this.id,
    required this.name,
    required this.source,
    required this.amount,
    required this.unit,
    this.size,
    this.weighed = false,
    this.kcalPer100g,
  });

  FoodUnit get foodUnit => unitById(unit);

  double? get grams {
    final perUnit = foodUnit.grams;
    return perUnit == null ? null : amount * perUnit;
  }

  bool get gramsEstimated => !foodUnit.scale && grams != null;

  double? get energyKcal {
    final g = grams;
    final kcal = kcalPer100g;
    if (g == null || kcal == null) return null;
    return (kcal * g / 100).roundToDouble();
  }

  /// "150 g ⚖️", "2 unidades, tamaño mediano" o "1 cucharada".
  String get amountText {
    final base = '${formatAmount(amount)} ${foodUnit.label(amount)}';
    final sizeText = size == null ? '' : ', tamaño $size';
    return '$base$sizeText${weighed ? ' ⚖️' : ''}';
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'source': source,
        'amount': amount,
        'unit': unit,
        'size': size,
        'grams': grams,
        'grams_estimated': gramsEstimated,
        'is_weighed_scale': weighed,
        'kcal_100g': kcalPer100g,
        'energy_kcal': energyKcal,
      };

  /// Lee un alimento guardado, también los de versiones anteriores (solo
  /// gramos: `grams` e `is_weighed_scale`).
  static FoodItem fromJson(Map<String, dynamic> json) {
    final unit = json['unit']?.toString();
    final grams = (json['grams'] as num?)?.toDouble();
    final amount = (json['amount'] as num?)?.toDouble() ?? grams ?? 100;
    var kcal100 = (json['kcal_100g'] as num?)?.toDouble();
    final energy = (json['energy_kcal'] as num?)?.toDouble();
    if (kcal100 == null && energy != null && grams != null && grams > 0) kcal100 = energy * 100 / grams;
    return FoodItem(
      id: json['id'],
      name: json['name']?.toString() ?? '',
      source: json['source']?.toString() ?? 'bedca',
      amount: amount,
      unit: unit ?? 'g',
      size: json['size']?.toString(),
      weighed: json['is_weighed_scale'] == true,
      kcalPer100g: kcal100,
    );
  }

  FoodItem copyWith({double? amount, String? unit, String? size, bool clearSize = false, bool? weighed}) => FoodItem(
        id: id,
        name: name,
        source: source,
        amount: amount ?? this.amount,
        unit: unit ?? this.unit,
        size: clearSize ? null : (size ?? this.size),
        weighed: weighed ?? this.weighed,
        kcalPer100g: kcalPer100g,
      );

  /// Mismo alimento (para no repetirlo en los recientes).
  String get key => '$source|${id ?? ''}|${name.toLowerCase()}';
}
