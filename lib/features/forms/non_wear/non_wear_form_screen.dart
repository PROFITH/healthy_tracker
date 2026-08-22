import 'package:flutter/material.dart';
import '../../../core/database/database_helper.dart';

class NonWearFormScreen extends StatefulWidget {
  final String participantId;
  final List<String> availableDevices;

  const NonWearFormScreen({
    super.key,
    required this.participantId,
    required this.availableDevices,
  });

  @override
  State<NonWearFormScreen> createState() => _NonWearFormScreenState();
}

class _NonWearFormScreenState extends State<NonWearFormScreen> {
  final _formKey = GlobalKey<FormState>();

  // 1. Dispositivos
  final Map<String, bool> _selectedDevices = {};

  // 2. Tiempos
  DateTime _startDate = DateTime.now();
  TimeOfDay _startTime = TimeOfDay.now();
  DateTime _endDate = DateTime.now();
  TimeOfDay _endTime = TimeOfDay.now();

  // 3. Tipo de Actividad y Descripción Opcional
  String _selectedActivityType = 'Sentado / Tumbado';
  final List<String> _activityTypes = [
    'Sentado / Tumbado',
    'Caminar',
    'Correr',
    'Deporte',
    'Otros',
  ];
  final TextEditingController _activityNotesController = TextEditingController();

  // 4. Intensidad percibida (0 - 10)
  double _intensityLikert = 0.0;

  // 5. Motivo de retirada
  String _removalReason = 'Obligado por la actividad';
  final List<String> _reasons = [
    'Obligado por la actividad',
    'Molestia',
    'Olvido al volver a colocarlo',
    'Otro motivo',
  ];

  final TextEditingController _generalNotesController = TextEditingController();
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    for (var device in widget.availableDevices) {
      _selectedDevices[device] = false;
    }
  }

  @override
  void dispose() {
    _activityNotesController.dispose();
    _generalNotesController.dispose();
    super.dispose();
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

  String _getIntensityLabel(int value) {
    if (value == 0) return '0 - Reposo absoluto / Nada de esfuerzo';
    if (value <= 2) return '$value - Esfuerzo muy suave / Ligero';
    if (value <= 4) return '$value - Esfuerzo moderado';
    if (value <= 6) return '$value - Esfuerzo algo intenso';
    if (value <= 8) return '$value - Esfuerzo vigoroso / Muy intenso';
    return '$value - Esfuerzo máximo / Extenuante';
  }

  void _saveNonWearLog() async {
    final selectedDevicesList = _selectedDevices.entries
        .where((entry) => entry.value)
        .map((entry) => entry.key)
        .toList();

    if (selectedDevicesList.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Por favor, selecciona al menos un dispositivo.')),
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

    setState(() {
      _isSaving = true;
    });

    final int intensityToSave = _intensityLikert.round();
    debugPrint('Guardando en SQLite Non-Wear -> Intensidad seleccionada: $intensityToSave');

    try {
      final logData = {
        'participant_id': widget.participantId,
        'devices': selectedDevicesList.join(', '),
        'start_time': startDateTime.toIso8601String(),
        'end_time': endDateTime.toIso8601String(),
        'activity_category': _selectedActivityType,
        'activity_type': _selectedActivityType,
        'other_activity_desc': _activityNotesController.text.trim(),
        'intensity_likert': intensityToSave,
        'removal_reason': _removalReason,
        'notes': _generalNotesController.text.trim(),
        'is_synced': 0,
      };

      await DatabaseHelper.instance.insertNonWearLog(logData);

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Registro de retirada guardado correctamente.'),
          backgroundColor: Colors.green,
        ),
      );

      Navigator.of(context).pop();
    } catch (e) {
      debugPrint('Error al guardar non-wear: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error al guardar localmente: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isSaving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Tiempo Sin Dispositivo (${widget.participantId})'),
        backgroundColor: Colors.red,
        foregroundColor: Colors.white,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 1. Dispositivos
              const Text(
                '1. Dispositivo(s) retirado(s):',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              if (widget.availableDevices.isEmpty)
                const Text(
                  'No hay dispositivos configurados en REDCap para este participante.',
                  style: TextStyle(color: Colors.grey, fontStyle: FontStyle.italic),
                )
              else
                ...widget.availableDevices.map((device) {
                  return CheckboxListTile(
                    title: Text(device),
                    value: _selectedDevices[device] ?? false,
                    activeColor: Colors.red,
                    onChanged: (bool? value) {
                      setState(() {
                        _selectedDevices[device] = value ?? false;
                      });
                    },
                  );
                }),

              const Divider(height: 32),

              // 2. Marcas Temporales
              const Text(
                '2. Periodo de retirada (Inicio y Fin):',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _selectDateTime(true),
                      icon: const Icon(Icons.access_time, color: Colors.red),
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
                      icon: const Icon(Icons.access_time_filled, color: Colors.red),
                      label: Text(
                        'Fin:\n${_endDate.day}/${_endDate.month} ${_endTime.format(context)}',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                ],
              ),

              const Divider(height: 32),

              // 3. Tipo de Actividad y Campo de Texto Opcional Permanente
              const Text(
                '3. Tipo de actividad realizada sin el sensor:',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: _selectedActivityType,
                decoration: const InputDecoration(border: OutlineInputBorder()),
                items: _activityTypes.map((type) {
                  return DropdownMenuItem(value: type, child: Text(type));
                }).toList(),
                onChanged: (val) {
                  if (val != null) {
                    setState(() {
                      _selectedActivityType = val;
                    });
                  }
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _activityNotesController,
                decoration: const InputDecoration(
                  labelText: 'Detalles de la actividad (Opcional)',
                  hintText: 'Ej. Nadar en piscina, fútbol, tareas domésticas, ver TV...',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.edit_note, color: Colors.red),
                ),
              ),

              const Divider(height: 32),

              // 4. Escala Likert de Intensidad (0 a 10)
              const Text(
                '4. Intensidad percibida de la actividad (0 a 10):',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 6),
              Card(
                color: Colors.red.shade50,
                elevation: 0,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12.0, horizontal: 16.0),
                  child: Column(
                    children: [
                      Text(
                        _getIntensityLabel(_intensityLikert.round()),
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: Colors.red,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      Slider(
                        value: _intensityLikert,
                        min: 0,
                        max: 10,
                        divisions: 10,
                        label: _intensityLikert.round().toString(),
                        activeColor: Colors.red,
                        inactiveColor: Colors.red.shade200,
                        onChanged: (val) {
                          setState(() => _intensityLikert = val);
                        },
                      ),
                      const Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text('0 (Reposo)', style: TextStyle(fontSize: 12, color: Colors.grey)),
                          Text('5 (Moderada)', style: TextStyle(fontSize: 12, color: Colors.grey)),
                          Text('10 (Máxima)', style: TextStyle(fontSize: 12, color: Colors.grey)),
                        ],
                      ),
                    ],
                  ),
                ),
              ),

              const Divider(height: 32),

              // 5. Motivo de Retirada
              const Text(
                '5. Motivo principal de retirada:',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              RadioGroup<String>(
                groupValue: _removalReason,
                onChanged: (val) {
                  if (val != null) setState(() => _removalReason = val);
                },
                child: Column(
                  children: _reasons.map((reason) {
                    return RadioListTile<String>(
                      title: Text(reason),
                      value: reason,
                      activeColor: Colors.red,
                    );
                  }).toList(),
                ),
              ),

              const Divider(height: 32),

              // 6. Observaciones Generales
              const Text(
                '6. Observaciones adicionales (Opcional):',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _generalNotesController,
                maxLines: 2,
                decoration: const InputDecoration(
                  hintText: 'Ej. Me lo quité para ducharme después del entrenamiento...',
                  border: OutlineInputBorder(),
                ),
              ),

              const SizedBox(height: 24),

              ElevatedButton.icon(
                onPressed: _isSaving ? null : _saveNonWearLog,
                icon: const Icon(Icons.save),
                label: _isSaving
                    ? const CircularProgressIndicator(color: Colors.white)
                    : const Text('GUARDAR REGISTRO LOCALMENTE', style: TextStyle(fontSize: 16)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.red,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(double.infinity, 50),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}