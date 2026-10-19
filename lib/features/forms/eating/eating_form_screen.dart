// lib/features/forms/eating/eating_form_screen.dart

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../../../core/database/database_helper.dart';
import '../../../core/network/open_food_facts_service.dart';
import '../../ema/ema_prompt.dart';
import '../../ema/ema_repository.dart';
import 'barcode_scanner_modal.dart';

/// Registro de una ingesta: tipo, inicio y fin, foto del plato y alimentos
/// con sus cantidades (BEDCA, búsqueda o código de barras en Open Food Facts).
class EatingFormScreen extends StatefulWidget {
  final String participantId;

  /// Aviso de comida que abrió el formulario, si lo hubo.
  final int? emaPromptId;

  const EatingFormScreen({
    super.key,
    required this.participantId,
    this.emaPromptId,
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
  late String _selectedMealType = EatingFormScreen.mealTypeForHour(DateTime.now().hour);

  DateTime _startDate = DateTime.now();
  TimeOfDay _startTime = TimeOfDay.fromDateTime(DateTime.now().subtract(const Duration(minutes: 30)));
  DateTime _endDate = DateTime.now();
  TimeOfDay _endTime = TimeOfDay.now();

  // Lista de alimentos añadidos a la ingesta
  final List<Map<String, dynamic>> _selectedFoods = [];

  // Resultados del buscador (BEDCA local y, si se pide, Open Food Facts)
  List<Map<String, dynamic>> _bedcaSearchResults = [];
  List<Map<String, dynamic>> _offSearchResults = [];
  final TextEditingController _searchController = TextEditingController();
  bool _isLoadingSearch = false;
  bool _isLoadingOff = false;
  Timer? _offDebounce;

  File? _imageFile;
  final ImagePicker _picker = ImagePicker();

  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _searchBedcaFoods('');
  }

  @override
  void dispose() {
    _offDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged(String query) {
    _searchBedcaFoods(query);
    _offDebounce?.cancel();
    setState(() => _offSearchResults = []);
  }

  void _searchBedcaFoods(String query) async {
    setState(() {
      _isLoadingSearch = true;
    });

    try {
      final results = await DatabaseHelper.instance.searchFoods(query);
      if (mounted) {
        setState(() {
          _bedcaSearchResults = results;
        });
      }
    } catch (e) {
      debugPrint('Error cargando BEDCA: $e');
      if (mounted) {
        setState(() {
          _bedcaSearchResults = [];
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _isLoadingSearch = false; // Se asegura de apagar la carga siempre
        });
      }
    }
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
      _offSearchResults = results;
      _isLoadingOff = false;
    });
    if (results.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Sin resultados en Open Food Facts (¿hay conexión a internet?).')),
      );
    }
  }

  Future<void> _selectDateTime(bool isStart) async {
    final DateTime? pickedDate = await showDatePicker(
      context: context,
      initialDate: isStart ? _startDate : _endDate,
      firstDate: DateTime(2024),
      lastDate: DateTime(2030),
    );

    if (pickedDate == null || !mounted) return;

    final TimeOfDay? pickedTime = await showTimePicker(
      context: context,
      initialTime: isStart ? _startTime : _endTime,
    );

    if (pickedTime != null && mounted) {
      setState(() {
        if (isStart) {
          _startDate = pickedDate;
          _startTime = pickedTime;
        } else {
          _endDate = pickedDate;
          _endTime = pickedTime;
        }
      });
    }
  }

  Future<void> _takePhoto() async {
    final XFile? photo = await _picker.pickImage(
      source: ImageSource.camera,
      imageQuality: 80,
    );

    if (photo != null) {
      setState(() {
        _imageFile = File(photo.path);
      });
    }
  }

  void _addFoodQuantityDialog(Map<String, dynamic> food) {
    final TextEditingController gramsController = TextEditingController(text: '100');
    bool isWeighedInScale = true;

    // Obtener valor energético compatible con ambos esquemas
    final rawEnergy = food['energy_kcal'] ?? food['energy'] ?? 0;
    final double energyVal = double.tryParse(rawEnergy.toString().replaceAll(',', '.')) ?? 0.0;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(food['name']?.toString() ?? 'Alimento'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Aporte: ${energyVal.toStringAsFixed(1)} kcal / 100g',
                style: const TextStyle(color: Colors.grey, fontSize: 13),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: gramsController,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Cantidad (gramos / ml)',
                  border: OutlineInputBorder(),
                  suffixText: 'g/ml',
                ),
              ),
              const SizedBox(height: 14),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('¿Pesado con báscula?'),
                subtitle: Text(isWeighedInScale ? 'Sí (Balanza de cocina)' : 'No (Medida casera/estimada)'),
                value: isWeighedInScale,
                activeThumbColor: Colors.orange,
                onChanged: (val) {
                  setDialogState(() {
                    isWeighedInScale = val;
                  });
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancelar'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.orange,
                foregroundColor: Colors.white,
              ),
              onPressed: () {
                final grams = double.tryParse(gramsController.text.replaceAll(',', '.')) ?? 100.0;
                final totalKcal = (energyVal * grams / 100).roundToDouble();

                setState(() {
                  _selectedFoods.add({
                    'id': food['id'],
                    'name': food['name'],
                    'source': food['source'] ?? 'bedca',
                    'grams': grams,
                    'is_weighed_scale': isWeighedInScale,
                    'energy_kcal': totalKcal,
                  });
                  _offSearchResults = [];
                });
                Navigator.of(ctx).pop();
                _searchController.clear();
                _searchBedcaFoods('');
              },
              child: const Text('Añadir al Plato'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _scanBarcode() async {
    final barcode = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (context) => const BarcodeScannerModal(),
      ),
    );

    if (barcode == null || barcode.isEmpty || !mounted) return;

    // Mostrar spinner mientras consulta Open Food Facts
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => const Center(
        child: CircularProgressIndicator(color: Colors.orange),
      ),
    );

    final product = await OpenFoodFactsService.fetchProductByBarcode(barcode);

    if (!mounted) return;
    Navigator.of(context).pop(); // Cerrar spinner

    if (product != null) {
      // Abre directamente el modal para ingresar la cantidad pesada
      _addFoodQuantityDialog(product);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Código "$barcode" no encontrado en Open Food Facts.'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  void _saveEatingLog() async {
    final startDateTime = DateTime(
      _startDate.year,
      _startDate.month,
      _startDate.day,
      _startTime.hour,
      _startTime.minute,
    );

    final endDateTime = DateTime(
      _endDate.year,
      _endDate.month,
      _endDate.day,
      _endTime.hour,
      _endTime.minute,
    );

    if (endDateTime.isBefore(startDateTime)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('La hora de fin debe ser posterior a la de inicio.')),
      );
      return;
    }

    if (_imageFile == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('La fotografía del plato es obligatoria.')),
      );
      return;
    }

    if (_selectedFoods.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Añade al menos un alimento al registro.')),
      );
      return;
    }

    setState(() {
      _isSaving = true;
    });

    final logData = {
      'participant_id': widget.participantId,
      // Ya no se replica una comida de referencia del Día 0.
      'replicated_meal': '',
      'meal_type': _selectedMealType,
      'start_time': startDateTime.toIso8601String(),
      'end_time': endDateTime.toIso8601String(),
      'foods_json': jsonEncode(_selectedFoods),
      'image_path': _imageFile!.path,
      'notes': '',
      'is_synced': 0,
    };

    await DatabaseHelper.instance.insertEatingLog(logData);
    await EmaRepository().completeForForm(
      widget.participantId,
      EmaKind.meal,
      DateTime.now(),
      promptId: widget.emaPromptId,
    );

    if (!mounted) return;

    setState(() {
      _isSaving = false;
    });

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Registro de ingesta guardado correctamente.'),
        backgroundColor: Colors.orange,
      ),
    );

    Navigator.of(context).pop();
  }

  Widget _title(String text) => Text(
        text,
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
      );

  Widget _foodTile(Map<String, dynamic> food) {
    final name = food['name']?.toString() ?? '';
    final energy = food['energy'] ?? food['energy_kcal'] ?? '-';
    final fromOff = food['source'] == 'off';
    return ListTile(
      dense: true,
      title: Text(name, style: const TextStyle(fontWeight: FontWeight.w500)),
      subtitle: Text('$energy kcal / 100g · ${fromOff ? 'Open Food Facts' : 'BEDCA'}'),
      trailing: const Icon(Icons.add_circle, color: Colors.orange),
      onTap: () => _addFoodQuantityDialog(food),
    );
  }

  @override
  Widget build(BuildContext context) {
    final results = [..._offSearchResults, ..._bedcaSearchResults];
    return Scaffold(
      appBar: AppBar(
        title: const Text('Registro de comida'),
        backgroundColor: Colors.orange,
        foregroundColor: Colors.white,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 1. Tipo de Ingesta
            _title('1. Tipo de ingesta:'),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              key: const ValueKey('meal_type'),
              initialValue: _selectedMealType,
              decoration: const InputDecoration(border: OutlineInputBorder()),
              items: EatingFormScreen.mealTypes.map((type) {
                return DropdownMenuItem(value: type, child: Text(type));
              }).toList(),
              onChanged: (val) {
                if (val != null) setState(() => _selectedMealType = val);
              },
            ),

            const Divider(height: 32),

            // 2. Duración de la comida
            _title('2. Duración de la comida (inicio y fin):'),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _selectDateTime(true),
                    icon: const Icon(Icons.access_time, color: Colors.orange),
                    label: Text(
                      'Inicio:\n${_startDate.day}/${_startDate.month} ${_startTime.format(context)}',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _selectDateTime(false),
                    icon: const Icon(Icons.access_time_filled, color: Colors.orange),
                    label: Text(
                      'Fin:\n${_endDate.day}/${_endDate.month} ${_endTime.format(context)}',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              ],
            ),

            const Divider(height: 32),

            // 3. Fotografía del Plato
            _title('3. Fotografía del plato (obligatoria):'),
            const SizedBox(height: 8),
            Row(
              children: [
                ElevatedButton.icon(
                  onPressed: _takePhoto,
                  icon: const Icon(Icons.camera_alt),
                  label: const Text('Tomar Foto del Plato'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.orange,
                    foregroundColor: Colors.white,
                  ),
                ),
                const SizedBox(width: 16),
                if (_imageFile != null)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.file(
                      _imageFile!,
                      width: 65,
                      height: 65,
                      fit: BoxFit.cover,
                    ),
                  )
                else
                  const Text('Sin foto', style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
              ],
            ),

            const Divider(height: 32),

            // 4. Alimentos Consumidos (BEDCA y Open Food Facts)
            _title('4. Alimentos consumidos y cantidades:'),
            const SizedBox(height: 8),
            TextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText: 'Escribe para buscar (ej. Arroz, Atún, Pollo, Aceite...)',
                prefixIcon: const Icon(Icons.search, color: Colors.orange),
                suffixIcon: _searchController.text.isNotEmpty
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
                  onPressed: _isLoadingOff ? null : _searchOpenFoodFacts,
                  icon: _isLoadingOff
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.public, color: Colors.orange),
                  label: const Text(
                    'Buscar en Open Food Facts',
                    style: TextStyle(color: Colors.orange, fontWeight: FontWeight.bold),
                  ),
                ),
                TextButton.icon(
                  onPressed: _scanBarcode,
                  icon: const Icon(Icons.qr_code_scanner, color: Colors.orange),
                  label: const Text(
                    'Escanear código de barras',
                    style: TextStyle(color: Colors.orange, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),

            // Lista dinámica de autocompletado/resultados
            Container(
              height: 220,
              decoration: BoxDecoration(
                border: Border.all(color: Colors.grey.shade300),
                borderRadius: BorderRadius.circular(8),
              ),
              child: _isLoadingSearch
                  ? const Center(child: CircularProgressIndicator(color: Colors.orange))
                  : results.isEmpty
                      ? const Center(
                          child: Padding(
                            padding: EdgeInsets.all(12),
                            child: Text(
                              'No está en BEDCA. Prueba «Buscar en Open Food Facts» o escanea el código de barras.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: Colors.grey),
                            ),
                          ),
                        )
                      : ListView.separated(
                          itemCount: results.length,
                          separatorBuilder: (_, _) => const Divider(height: 1),
                          itemBuilder: (context, index) => _foodTile(results[index]),
                        ),
            ),

            // Alimentos ya añadidos
            if (_selectedFoods.isNotEmpty) ...[
              const SizedBox(height: 16),
              const Text(
                'Alimentos añadidos a la ingesta:',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
              ),
              const SizedBox(height: 6),
              ..._selectedFoods.map((item) => Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: ListTile(
                      dense: true,
                      leading: Icon(
                        item['is_weighed_scale'] ? Icons.scale : Icons.restaurant,
                        color: Colors.orange,
                      ),
                      title: Text(item['name'], style: const TextStyle(fontWeight: FontWeight.bold)),
                      subtitle: Text(
                        '${item['grams']} g/ml  |  ${item['energy_kcal']} kcal  |  ${item['is_weighed_scale'] ? "Pesado en Báscula ⚖️" : "Medida Casera 🥄"}',
                      ),
                      trailing: IconButton(
                        icon: const Icon(Icons.delete_outline, color: Colors.red),
                        onPressed: () {
                          setState(() {
                            _selectedFoods.remove(item);
                          });
                        },
                      ),
                    ),
                  )),
            ],

            const SizedBox(height: 24),

            // Botón Guardar
            ElevatedButton.icon(
              onPressed: _isSaving ? null : _saveEatingLog,
              icon: const Icon(Icons.save),
              label: _isSaving
                  ? const CircularProgressIndicator(color: Colors.white)
                  : const Text('GUARDAR REGISTRO', style: TextStyle(fontSize: 16)),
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
