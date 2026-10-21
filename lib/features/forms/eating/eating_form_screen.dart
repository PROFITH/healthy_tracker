// lib/features/forms/eating/eating_form_screen.dart

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../../../core/database/database_helper.dart';
import '../../../core/network/open_food_facts_service.dart';
import '../../../core/storage/app_files.dart';
import '../../ema/ema_prompt.dart';
import '../../ema/ema_repository.dart';
import '../../ema/time_range_field.dart';
import 'barcode_scanner_modal.dart';
import 'exif_time.dart';
import 'food_amount_sheet.dart';
import 'food_search.dart';
import 'food_units.dart';

/// Registro de una ingesta: foto del plato (cámara o galería), tipo, inicio
/// y fin, y alimentos con su cantidad en gramos, mililitros o medidas caseras
/// (BEDCA, Open Food Facts, código de barras o texto libre).
///
/// Es el formulario más largo, así que todo lo que se puede adivinar viene
/// puesto: el tipo por la hora, las horas por la foto, la unidad y la
/// cantidad por lo que el participante suele comer, y los alimentos
/// recientes o una comida anterior entera se añaden con un toque.
class EatingFormScreen extends StatefulWidget {
  final String participantId;

  /// Aviso de comida que abrió el formulario, si lo hubo.
  final int? emaPromptId;

  /// Para las pruebas: elige la foto sin abrir la cámara ni la galería.
  final Future<File?> Function(ImageSource source)? pickPhoto;

  const EatingFormScreen({
    super.key,
    required this.participantId,
    this.emaPromptId,
    this.pickPhoto,
  });

  /// Tipos de ingesta en el orden de los códigos de `meal_type` en REDCap (1-9).
  static const mealTypes = [
    'Desayuno',
    'Media mañana',
    'Almuerzo',
    'Merienda',
    'Cena',
    'Pre-entreno',
    'Intra-entreno',
    'Post-entreno',
    'Picoteo / Otros',
  ];

  /// Tipo de ingesta más probable a una hora del día.
  static String mealTypeForHour(int hour) {
    if (hour < 11) return 'Desayuno';
    if (hour < 13) return 'Media mañana';
    if (hour < 17) return 'Almuerzo';
    if (hour < 20) return 'Merienda';
    return 'Cena';
  }

  @override
  State<EatingFormScreen> createState() => _EatingFormScreenState();
}

class _EatingFormScreenState extends State<EatingFormScreen> {
  late String _mealType;
  bool _typeEdited = false;

  late DateTime _end;
  late DateTime _start;
  bool _timesEdited = false;
  DateTime? _photoTime;

  File? _imageFile;
  final ImagePicker _picker = ImagePicker();

  final List<FoodItem> _items = [];

  FoodSearch? _search;
  List<Map<String, dynamic>> _results = [];
  List<Map<String, dynamic>> _offResults = [];
  final TextEditingController _searchController = TextEditingController();
  bool _isLoadingOff = false;

  /// Alimentos de comidas anteriores (el último de cada uno) y las comidas.
  List<FoodItem> _recents = [];
  List<Map<String, dynamic>> _previousMeals = [];

  final TextEditingController _notesController = TextEditingController();
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _end = DateTime(now.year, now.month, now.day, now.hour, now.minute - now.minute % 5);
    _start = _end.subtract(const Duration(minutes: 30));
    _mealType = EatingFormScreen.mealTypeForHour(_start.hour);
    _load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final foods = await DatabaseHelper.instance.allFoods();
      final logs = await DatabaseHelper.instance.recentEatingLogs(widget.participantId);
      final recents = <String, FoodItem>{};
      final meals = <Map<String, dynamic>>[];
      for (final log in logs) {
        final items = _decode(log['foods_json']?.toString());
        if (items.isEmpty) continue;
        meals.add({...log, '_items': items});
        for (final item in items) {
          recents.putIfAbsent(item.key, () => item);
        }
      }
      if (!mounted) return;
      setState(() {
        _search = FoodSearch(foods);
        _results = _search!.search(_searchController.text);
        _recents = recents.values.take(12).toList();
        _previousMeals = meals.take(10).toList();
      });
    } catch (e) {
      debugPrint('Error cargando alimentos: $e');
    }
  }

  static List<FoodItem> _decode(String? json) {
    try {
      final list = jsonDecode(json ?? '[]') as List<dynamic>;
      return [for (final f in list) FoodItem.fromJson(Map<String, dynamic>.from(f as Map))];
    } catch (_) {
      return const [];
    }
  }

  // ---------------------------------------------------------------------------
  // Foto
  // ---------------------------------------------------------------------------

  Future<File?> _pick(ImageSource source) async {
    if (widget.pickPhoto != null) return widget.pickPhoto!(source);
    final photo = await _picker.pickImage(source: source, imageQuality: 80, maxWidth: 2048, maxHeight: 2048);
    return photo == null ? null : File(photo.path);
  }

  Future<void> _addPhoto(ImageSource source) async {
    final file = await _pick(source);
    if (file == null || !mounted) return;
    setState(() => _imageFile = file);
    if (source != ImageSource.gallery) return;
    // Foto hecha antes de abrir la app: su hora es el inicio de la comida.
    final taken = await photoTakenAt(file);
    final now = DateTime.now();
    if (taken == null || !mounted || taken.isAfter(now) || now.difference(taken) > const Duration(hours: 36)) return;
    setState(() {
      _photoTime = taken;
      if (!_timesEdited) {
        _start = DateTime(taken.year, taken.month, taken.day, taken.hour, taken.minute);
        final end = _start.add(const Duration(minutes: 20));
        _end = end.isAfter(now) ? DateTime(now.year, now.month, now.day, now.hour, now.minute) : end;
        if (!_end.isAfter(_start)) _end = _start.add(const Duration(minutes: 1));
      }
      if (!_typeEdited) _mealType = EatingFormScreen.mealTypeForHour(taken.hour);
    });
  }

  // ---------------------------------------------------------------------------
  // Alimentos
  // ---------------------------------------------------------------------------

  void _onSearchChanged(String query) {
    setState(() {
      _results = _search?.search(query) ?? const [];
      _offResults = [];
    });
  }

  Future<void> _searchOpenFoodFacts() async {
    final query = _searchController.text.trim();
    if (query.length < 3) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Escribe al menos 3 letras para buscar en Open Food Facts.')),
      );
      return;
    }
    setState(() => _isLoadingOff = true);
    final results = await OpenFoodFactsService.searchProducts(query);
    if (!mounted) return;
    setState(() {
      _offResults = results;
      _isLoadingOff = false;
    });
    if (results.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Sin resultados en Open Food Facts (¿hay conexión a internet?).')),
      );
    }
  }

  /// Unidad y báscula del último alimento que el participante registró: quien
  /// pesa suele pesarlo todo y quien no, usa medidas caseras.
  FoodItem? get _lastUsed => _items.isNotEmpty ? _items.last : (_recents.isNotEmpty ? _recents.first : null);

  FoodItem _newItem({required Object? id, required String name, required String source, double? kcal}) {
    final key = '$source|${id ?? ''}|${name.toLowerCase()}';
    final previous = _recents.where((r) => r.key == key).firstOrNull;
    if (previous != null) {
      return FoodItem(
        id: id,
        name: name,
        source: source,
        amount: previous.amount,
        unit: previous.unit,
        size: previous.size,
        weighed: previous.weighed,
        kcalPer100g: kcal ?? previous.kcalPer100g,
      );
    }
    final last = _lastUsed;
    final unit = last?.foodUnit ?? foodUnits.first;
    return FoodItem(
      id: id,
      name: name,
      source: source,
      amount: unit.scale ? 100 : 1,
      unit: unit.id,
      size: unit.sized ? 'mediano' : null,
      weighed: unit.scale && (last?.weighed ?? false),
      kcalPer100g: kcal,
    );
  }

  Future<void> _addFood(FoodItem item) async {
    final result = await showFoodAmountSheet(context, item);
    final saved = result?.item;
    if (saved == null || !mounted) return;
    setState(() {
      _items.add(saved);
      _searchController.clear();
      _results = _search?.search('') ?? const [];
      _offResults = [];
    });
    FocusManager.instance.primaryFocus?.unfocus();
  }

  Future<void> _editFood(int index) async {
    final result = await showFoodAmountSheet(context, _items[index], editing: true);
    if (result == null || !mounted) return;
    setState(() {
      if (result.removed) {
        _items.removeAt(index);
      } else {
        _items[index] = result.item!;
      }
    });
  }

  void _addFromSearch(Map<String, dynamic> food) {
    final raw = food['energy_kcal'] ?? food['energy'];
    final kcal = raw == null ? null : double.tryParse(raw.toString().replaceAll(',', '.'));
    _addFood(_newItem(
      id: food['id'],
      name: food['name']?.toString() ?? 'Alimento',
      source: food['source']?.toString() ?? 'bedca',
      kcal: kcal,
    ));
  }

  void _addFreeText() {
    final text = _searchController.text.trim();
    if (text.isEmpty) return;
    final name = text[0].toUpperCase() + text.substring(1);
    _addFood(_newItem(id: null, name: name, source: 'texto'));
  }

  Future<void> _scanBarcode() async {
    final barcode = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (context) => const BarcodeScannerModal()),
    );
    if (barcode == null || barcode.isEmpty || !mounted) return;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => const Center(child: CircularProgressIndicator(color: Colors.orange)),
    );
    final product = await OpenFoodFactsService.fetchProductByBarcode(barcode);
    if (!mounted) return;
    Navigator.of(context).pop();

    if (product != null) {
      _addFromSearch(product);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Código "$barcode" no encontrado. Escribe el nombre del producto y añádelo tal cual.'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Future<void> _repeatMeal() async {
    final meal = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text('Copiar los alimentos de una comida anterior',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            ),
            for (final m in _previousMeals)
              ListTile(
                leading: const Icon(Icons.history, color: Colors.orange),
                title: Text(_mealTitle(m)),
                subtitle: Text(_mealSummary(m['_items'] as List<FoodItem>), maxLines: 2, overflow: TextOverflow.ellipsis),
                onTap: () => Navigator.of(ctx).pop(m),
              ),
          ],
        ),
      ),
    );
    if (meal == null || !mounted) return;
    final items = meal['_items'] as List<FoodItem>;
    setState(() => _items.addAll(items));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Copiados ${items.length} alimentos. Toca cada uno si la cantidad cambió.')),
    );
  }

  static String _mealTitle(Map<String, dynamic> meal) {
    final start = DateTime.tryParse(meal['start_time']?.toString() ?? '');
    final type = meal['meal_type']?.toString() ?? '';
    if (start == null) return type;
    return '${TimeRangeField.dayLabel(start)} ${TimeRangeField.clock(start)} · $type';
  }

  static String _mealSummary(List<FoodItem> items) => items.map((i) => i.name).join(', ');

  // ---------------------------------------------------------------------------
  // Guardar
  // ---------------------------------------------------------------------------

  void _saveEatingLog() async {
    String? problem;
    if (_imageFile == null) {
      problem = 'Falta la foto del plato (hazla o elígela de la galería).';
    } else if (_items.isEmpty) {
      problem = 'Añade al menos un alimento (si no lo encuentras, escríbelo y añádelo tal cual).';
    } else if (!_end.isAfter(_start)) {
      problem = 'La hora de fin debe ser posterior a la de inicio.';
    }
    if (problem != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(problem)));
      return;
    }

    setState(() => _isSaving = true);

    // La foto se queda en la carpeta de la app: en la caché el sistema
    // puede borrarla antes de que llegue a REDCap.
    final photo = await AppFiles.keepMealPhoto(_imageFile!);

    final logData = {
      'participant_id': widget.participantId,
      // Ya no se replica una comida de referencia del Día 0.
      'replicated_meal': '',
      'meal_type': _mealType,
      'start_time': _start.toIso8601String(),
      'end_time': _end.toIso8601String(),
      'foods_json': jsonEncode([for (final i in _items) i.toJson()]),
      'image_path': photo.path,
      'notes': _notesController.text.trim(),
      'is_synced': 0,
    };

    try {
      await DatabaseHelper.instance.insertEatingLog(logData);
      await EmaRepository().completeForForm(
        widget.participantId,
        EmaKind.meal,
        DateTime.now(),
        promptId: widget.emaPromptId,
      );
    } catch (e) {
      if (mounted) {
        setState(() => _isSaving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error al guardar: $e'), backgroundColor: Colors.red),
        );
      }
      return;
    }

    if (!mounted) return;
    setState(() => _isSaving = false);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Comida guardada.'), backgroundColor: Colors.orange),
    );
    Navigator.of(context).pop();
  }

  // ---------------------------------------------------------------------------
  // Pantalla
  // ---------------------------------------------------------------------------

  Widget _title(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(text, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
      );

  Widget _photoSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _title('1. Foto del plato'),
        Row(
          children: [
            if (_imageFile != null)
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.file(_imageFile!, width: 72, height: 72, fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => const SizedBox(width: 72, height: 72, child: Icon(Icons.image))),
                ),
              ),
            Expanded(
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  ElevatedButton.icon(
                    key: const ValueKey('photo_camera'),
                    onPressed: () => _addPhoto(ImageSource.camera),
                    icon: const Icon(Icons.camera_alt),
                    label: Text(_imageFile == null ? 'Hacer foto' : 'Repetir foto'),
                    style: ElevatedButton.styleFrom(backgroundColor: Colors.orange, foregroundColor: Colors.white),
                  ),
                  OutlinedButton.icon(
                    key: const ValueKey('photo_gallery'),
                    onPressed: () => _addPhoto(ImageSource.gallery),
                    icon: const Icon(Icons.photo_library, color: Colors.orange),
                    label: const Text('Galería'),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          _photoTime != null
              ? 'Foto hecha a las ${TimeRangeField.clock(_photoTime!)}: se usa como hora de inicio.'
              : 'Si hiciste la foto antes de abrir la app, elígela de la galería: su hora se usa como inicio.',
          key: const ValueKey('photo_hint'),
          style: TextStyle(color: Colors.grey.shade700, fontSize: 13),
        ),
      ],
    );
  }

  Widget _whenSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _title('2. ¿Qué comida y cuándo?'),
        Wrap(
          spacing: 6,
          runSpacing: 2,
          children: [
            for (final type in EatingFormScreen.mealTypes)
              ChoiceChip(
                key: ValueKey('meal_type_$type'),
                label: Text(type),
                selected: _mealType == type,
                onSelected: (_) => setState(() {
                  _mealType = type;
                  _typeEdited = true;
                }),
              ),
          ],
        ),
        const SizedBox(height: 12),
        TimeRangeField(
          start: _start,
          end: _end,
          color: Colors.orange,
          startLabel: 'Empecé',
          endLabel: 'Terminé',
          startIcon: Icons.restaurant,
          endIcon: Icons.check,
          allowDayChange: true,
          onChanged: (start, end) => setState(() {
            _start = start;
            _end = end;
            _timesEdited = true;
          }),
        ),
      ],
    );
  }

  Widget _foodsSection() {
    final query = _searchController.text.trim();
    final results = [..._offResults, ..._results];
    final added = _items.map((i) => i.key).toSet();
    final recents = _recents.where((r) => !added.contains(r.key)).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _title('3. ¿Qué has comido y cuánto?'),
        if (_items.isNotEmpty) ...[
          for (var i = 0; i < _items.length; i++)
            Card(
              margin: const EdgeInsets.only(bottom: 6),
              child: ListTile(
                key: ValueKey('added_$i'),
                dense: true,
                leading: Icon(_items[i].weighed ? Icons.scale : Icons.restaurant, color: Colors.orange),
                title: Text(_items[i].name, style: const TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text(_items[i].amountText),
                trailing: const Icon(Icons.edit, size: 20),
                onTap: () => _editFood(i),
              ),
            ),
          const SizedBox(height: 8),
        ],
        if (recents.isNotEmpty || _previousMeals.isNotEmpty) ...[
          Text('Recientes', style: TextStyle(color: Colors.grey.shade700, fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            runSpacing: 2,
            children: [
              if (_previousMeals.isNotEmpty)
                ActionChip(
                  key: const ValueKey('repeat_meal'),
                  avatar: const Icon(Icons.history, size: 18),
                  label: const Text('Repetir una comida'),
                  onPressed: _repeatMeal,
                ),
              for (final r in recents)
                ActionChip(
                  label: Text(r.name, overflow: TextOverflow.ellipsis),
                  onPressed: () => _addFood(r),
                ),
            ],
          ),
          const SizedBox(height: 8),
        ],
        TextField(
          key: const ValueKey('food_search'),
          controller: _searchController,
          decoration: InputDecoration(
            hintText: 'Busca un alimento (arroz, plátano, aceite...)',
            prefixIcon: const Icon(Icons.search, color: Colors.orange),
            suffixIcon: query.isNotEmpty
                ? IconButton(
                    icon: const Icon(Icons.clear),
                    onPressed: () {
                      _searchController.clear();
                      _onSearchChanged('');
                    },
                  )
                : null,
            border: const OutlineInputBorder(),
          ),
          onChanged: _onSearchChanged,
        ),
        Wrap(
          children: [
            TextButton.icon(
              onPressed: _scanBarcode,
              icon: const Icon(Icons.qr_code_scanner, color: Colors.orange),
              label: const Text('Escanear código de barras', style: TextStyle(color: Colors.orange)),
            ),
            TextButton.icon(
              onPressed: _isLoadingOff ? null : _searchOpenFoodFacts,
              icon: _isLoadingOff
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.public, color: Colors.orange),
              label: const Text('Buscar productos de marca', style: TextStyle(color: Colors.orange)),
            ),
          ],
        ),
        Container(
          height: 240,
          decoration: BoxDecoration(
            border: Border.all(color: Colors.grey.shade300),
            borderRadius: BorderRadius.circular(8),
          ),
          child: _search == null
              ? const Center(child: CircularProgressIndicator(color: Colors.orange))
              : ListView(
                  children: [
                    if (query.isNotEmpty)
                      ListTile(
                        key: const ValueKey('food_free_text'),
                        dense: true,
                        leading: const Icon(Icons.edit_note, color: Colors.orange),
                        title: Text('Añadir «$query» tal cual'),
                        subtitle: const Text('Si no está en la lista (un plato casero, por ejemplo)'),
                        onTap: _addFreeText,
                      ),
                    for (final food in results) _foodTile(food),
                    if (results.isEmpty && query.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(12),
                        child: Text('Escribe para buscar.', style: TextStyle(color: Colors.grey)),
                      ),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _foodTile(Map<String, dynamic> food) {
    final name = food['name']?.toString() ?? '';
    final energy = food['energy_kcal'] ?? food['energy'];
    final fromOff = food['source'] == 'off';
    final kcal = energy == null ? '' : '${(double.tryParse(energy.toString()) ?? 0).round()} kcal/100 g · ';
    return ListTile(
      key: ValueKey('food_${food['source'] ?? 'bedca'}_${food['id']}'),
      dense: true,
      title: Text(name, style: const TextStyle(fontWeight: FontWeight.w500)),
      subtitle: Text('$kcal${fromOff ? 'Open Food Facts' : 'BEDCA'}'),
      trailing: const Icon(Icons.add_circle, color: Colors.orange),
      onTap: () => _addFromSearch(food),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Registro de comida'),
        backgroundColor: Colors.orange,
        foregroundColor: Colors.white,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _photoSection(),
            const Divider(height: 32),
            _whenSection(),
            const Divider(height: 32),
            _foodsSection(),
            const Divider(height: 32),
            _title('4. Algo más (opcional)'),
            TextField(
              controller: _notesController,
              maxLines: 2,
              decoration: const InputDecoration(
                hintText: 'Ej. con aceite de oliva, sin pan, comí la mitad...',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 24),
            ElevatedButton.icon(
              key: const ValueKey('meal_save'),
              onPressed: _isSaving ? null : _saveEatingLog,
              icon: const Icon(Icons.save),
              label: _isSaving
                  ? const CircularProgressIndicator(color: Colors.white)
                  : const Text('GUARDAR COMIDA', style: TextStyle(fontSize: 16)),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.orange,
                foregroundColor: Colors.white,
                minimumSize: const Size(double.infinity, 50),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
