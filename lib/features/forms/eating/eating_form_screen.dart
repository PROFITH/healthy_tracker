// lib/features/forms/eating/eating_form_screen.dart

import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../../../core/database/database_helper.dart';
import 'barcode_scanner_modal.dart';
import '../../../core/network/open_food_facts_service.dart';

class EatingFormScreen extends StatefulWidget {
  final String participantId;
  final List<String> prefilledMeals;

  const EatingFormScreen({
    super.key,
    required this.participantId,
    required this.prefilledMeals,
  });

  @override
  State<EatingFormScreen> createState() => _EatingFormScreenState();
}

class _EatingFormScreenState extends State<EatingFormScreen> {
  String? _selectedReplicatedMeal;
  String _selectedMealType = 'Almuerzo';
  final List<String> _mealTypes = [
    'Desayuno',
    'Media Mañana',
    'Almuerzo',
    'Merienda',
    'Cena',
    'Pre-entreno',
    'Intra-entreno',
    'Post-entreno',
    'Picoteo/Otros'
  ];

  DateTime _startDate = DateTime.now();
  TimeOfDay _startTime = TimeOfDay.now();
  DateTime _endDate = DateTime.now();
  TimeOfDay _endTime = TimeOfDay.now();

  // Lista de alimentos añadidos a la ingesta
  final List<Map<String, dynamic>> _selectedFoods = [];

  // Resultados del buscador BEDCA
  List<Map<String, dynamic>> _bedcaSearchResults = [];
  final TextEditingController _searchController = TextEditingController();
  bool _isLoadingSearch = false;

  File? _imageFile;
  final ImagePicker _picker = ImagePicker();

  final TextEditingController _notesController = TextEditingController();
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    if (widget.prefilledMeals.isNotEmpty) {
      _selectedReplicatedMeal = widget.prefilledMeals.first;
    }
    _searchBedcaFoods('');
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
                    'grams': grams,
                    'is_weighed_scale': isWeighedInScale,
                    'energy_kcal': totalKcal,
                  });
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
    if (_selectedReplicatedMeal == null && widget.prefilledMeals.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Selecciona la comida de referencia que estás repitiendo.')),
      );
      return;
    }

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
        const SnackBar(content: Text('Añade al menos un alimento de BEDCA al registro.')),
      );
      return;
    }

    setState(() {
      _isSaving = true;
    });

    final logData = {
      'participant_id': widget.participantId,
      'replicated_meal': _selectedReplicatedMeal ?? _selectedMealType,
      'start_time': startDateTime.toIso8601String(),
      'end_time': endDateTime.toIso8601String(),
      'foods_json': jsonEncode(_selectedFoods),
      'image_path': _imageFile!.path,
      'notes': _notesController.text.trim(),
      'is_synced': 0,
    };

    await DatabaseHelper.instance.insertEatingLog(logData);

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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Validación de Ingesta (${widget.participantId})'),
        backgroundColor: Colors.orange,
        foregroundColor: Colors.white,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 1. Comida de Referencia asignada en el Día 0
            if (widget.prefilledMeals.isNotEmpty) ...[
              const Text(
                '1. Comida de Referencia (Día 0):',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: _selectedReplicatedMeal,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  helperText: 'Selecciona el plato del Día 0 que has replicado',
                ),
                items: widget.prefilledMeals.map((meal) {
                  return DropdownMenuItem(
                    value: meal,
                    child: Text(meal, overflow: TextOverflow.ellipsis),
                  );
                }).toList(),
                onChanged: (val) {
                  if (val != null) setState(() => _selectedReplicatedMeal = val);
                },
              ),
              const Divider(height: 32),
            ],

            // 2. Tipo de Ingesta
            const Text(
              '2. Tipo de Ingesta:',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              initialValue: _selectedMealType,
              decoration: const InputDecoration(border: OutlineInputBorder()),
              items: _mealTypes.map((type) {
                return DropdownMenuItem(value: type, child: Text(type));
              }).toList(),
              onChanged: (val) {
                if (val != null) setState(() => _selectedMealType = val);
              },
            ),

            const Divider(height: 32),

            // 3. Duración de la comida
            const Text(
              '3. Duración de la comida (Inicio y Fin):',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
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

            // 4. Fotografía del Plato
            const Text(
              '4. Fotografía del plato (Obligatoria):',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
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

            // 5. Alimentos Consumidos (BEDCA)
            const Text(
              '5. Alimentos consumidos y cantidades (BEDCA):',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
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
                          _searchBedcaFoods('');
                        },
                      )
                    : null,
                border: const OutlineInputBorder(),
              ),
              onChanged: _searchBedcaFoods,
            ),
            TextButton.icon(
              onPressed: _scanBarcode,
              icon: const Icon(Icons.qr_code_scanner, color: Colors.orange),
              label: const Text(
                'Escanear Código de Barras (Open Food Facts)',
                style: TextStyle(color: Colors.orange, fontWeight: FontWeight.bold),
              ),
            ),
            const SizedBox(height: 8),

            // Lista dinámica de autocompletado/resultados
            Container(
              height: 180,
              decoration: BoxDecoration(
                border: Border.all(color: Colors.grey.shade300),
                borderRadius: BorderRadius.circular(8),
              ),
              child: _isLoadingSearch
                  ? const Center(child: CircularProgressIndicator(color: Colors.orange))
                  : _bedcaSearchResults.isEmpty
                      ? const Center(
                          child: Text(
                            'No se encontraron alimentos con ese término.',
                            style: TextStyle(color: Colors.grey),
                          ),
                        )
                      : ListView.separated(
                          itemCount: _bedcaSearchResults.length,
                          separatorBuilder: (_, _) => const Divider(height: 1),
                          itemBuilder: (context, index) {
                            final food = _bedcaSearchResults[index];
                            final name = food['name']?.toString() ?? '';
                            final energy = food['energy'] ?? food['energy_kcal'] ?? '-';

                            return ListTile(
                              dense: true,
                              title: Text(name, style: const TextStyle(fontWeight: FontWeight.w500)),
                              subtitle: Text('$energy kcal / 100g'),
                              trailing: const Icon(Icons.add_circle, color: Colors.orange),
                              onTap: () => _addFoodQuantityDialog(food),
                            );
                          },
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

            const Divider(height: 32),

            // 6. Observaciones
            const Text(
              '6. Observaciones opcionales:',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _notesController,
              maxLines: 2,
              decoration: const InputDecoration(
                hintText: 'Ej. Plato replicado con ligera variación en el pan...',
                border: OutlineInputBorder(),
              ),
            ),

            const SizedBox(height: 24),

            // Botón Guardar
            ElevatedButton.icon(
              onPressed: _isSaving ? null : _saveEatingLog,
              icon: const Icon(Icons.save),
              label: _isSaving
                  ? const CircularProgressIndicator(color: Colors.white)
                  : const Text('GUARDAR REGISTRO LOCALMENTE', style: TextStyle(fontSize: 16)),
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