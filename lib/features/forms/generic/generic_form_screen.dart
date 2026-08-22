import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../../../core/database/database_helper.dart';

class GenericFormScreen extends StatefulWidget {
  final String participantId;
  final List<String> assignedActivities;

  const GenericFormScreen({
    super.key,
    required this.participantId,
    required this.assignedActivities,
  });

  @override
  State<GenericFormScreen> createState() => _GenericFormScreenState();
}

class _GenericFormScreenState extends State<GenericFormScreen> {
  List<Map<String, dynamic>> _availableActivities = [];
  String? _selectedCode;
  bool _isLoadingActivities = true;

  // Marcas temporales (Inicio y Fin)
  DateTime _startDate = DateTime.now();
  TimeOfDay _startTime = TimeOfDay.now();
  DateTime _endDate = DateTime.now();
  TimeOfDay _endTime = TimeOfDay.now();

  // Escala Likert de Intensidad (0 a 10)
  double _intensityLikert = 3.0;

  final TextEditingController _notesController = TextEditingController();
  
  // Archivo de vídeo adjunto opcional
  File? _recordedVideo;
  final ImagePicker _picker = ImagePicker();

  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _loadAssignedActivities();
  }

  Future<void> _loadAssignedActivities() async {
    final activities = await DatabaseHelper.instance.searchGenericActivities(
      '',
      allowedCodes: widget.assignedActivities,
    );

    if (mounted) {
      setState(() {
        _availableActivities = activities;
        if (_availableActivities.isNotEmpty) {
          _selectedCode = _availableActivities.first['code'].toString();
        }
        _isLoadingActivities = false;
      });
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

  /// Grabar vídeo con la cámara o seleccionarlo desde la galería
  Future<void> _pickVideo(ImageSource source) async {
    try {
      final XFile? pickedFile = await _picker.pickVideo(
        source: source,
        maxDuration: const Duration(minutes: 5),
      );

      if (pickedFile != null) {
        setState(() {
          _recordedVideo = File(pickedFile.path);
        });
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('No se pudo acceder a la cámara/vídeo: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  void _showVideoSourceOptions() {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (BuildContext ctx) {
        return SafeArea(
          child: Wrap(
            children: [
              ListTile(
                leading: const Icon(Icons.videocam, color: Colors.green),
                title: const Text('Grabar vídeo con la cámara (máx. 60s)'),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _pickVideo(ImageSource.camera);
                },
              ),
              ListTile(
                leading: const Icon(Icons.video_library, color: Colors.teal),
                title: const Text('Seleccionar de la galería'),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _pickVideo(ImageSource.gallery);
                },
              ),
            ],
          ),
        );
      },
    );
  }

  String _getIntensityLabel(int value) {
    if (value == 0) return '0 - Reposo absoluto / Nada de esfuerzo';
    if (value <= 2) return '$value - Esfuerzo muy suave / Ligero';
    if (value <= 4) return '$value - Esfuerzo moderado';
    if (value <= 6) return '$value - Esfuerzo algo intenso';
    if (value <= 8) return '$value - Esfuerzo vigoroso / Muy intenso';
    return '$value - Esfuerzo máximo / Extenuante';
  }

  void _saveActivityLog() async {
    if (_selectedCode == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Por favor, selecciona una actividad.')),
      );
      return;
    }

    final selectedActivity = _availableActivities.firstWhere(
      (act) => act['code'].toString() == _selectedCode,
    );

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

    final logData = {
      'participant_id': widget.participantId,
      'activity_code': selectedActivity['code'].toString(),
      'activity_description': selectedActivity['description'].toString(),
      'mets': (selectedActivity['mets'] as num).toDouble(),
      'start_time': startDateTime.toIso8601String(),
      'end_time': endDateTime.toIso8601String(),
      'intensity_likert': _intensityLikert.toInt(),
      'borg_rpe': _intensityLikert.toInt(),
      'notes': _notesController.text.trim(),
      'video_path': _recordedVideo?.path, // Ruta del archivo local o null si no se grabó
      'is_synced': 0,
    };

    await DatabaseHelper.instance.insertGenericActivityLog(logData);

    if (!mounted) return;

    setState(() {
      _isSaving = false;
    });

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Actividad registrada correctamente.'),
        backgroundColor: Colors.green,
      ),
    );

    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Registrar Actividad Física'),
        backgroundColor: Colors.green,
        foregroundColor: Colors.white,
      ),
      body: _isLoadingActivities
          ? const Center(child: CircularProgressIndicator(color: Colors.green))
          : SingleChildScrollView(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 1. Selección de Actividad Asignada
                  const Text(
                    '1. Selecciona la actividad realizada:',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    initialValue: _selectedCode,
                    decoration: const InputDecoration(border: OutlineInputBorder()),
                    isExpanded: true,
                    items: _availableActivities.map((act) {
                      final String code = act['code'].toString();
                      final String description = act['description'].toString();
                      final String category = act['category'].toString();
                      return DropdownMenuItem<String>(
                        value: code,
                        child: Text(
                          '$description ($category)',
                          overflow: TextOverflow.ellipsis,
                        ),
                      );
                    }).toList(),
                    onChanged: (val) {
                      if (val != null) setState(() => _selectedCode = val);
                    },
                  ),

                  const Divider(height: 32),

                  // 2. Marcas Temporales (Inicio y Fin)
                  const Text(
                    '2. Duración de la actividad (Inicio y Fin):',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => _selectDateTime(true),
                          icon: const Icon(Icons.access_time, color: Colors.green),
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
                          icon: const Icon(Icons.access_time_filled, color: Colors.green),
                          label: Text(
                            'Fin:\n${_endDate.day}/${_endDate.month} ${_endTime.format(context)}',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),
                    ],
                  ),

                  const Divider(height: 32),

                  // 3. Escala Likert de Intensidad (0 a 10)
                  const Text(
                    '3. Intensidad percibida de la actividad (0 a 10):',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 6),
                  Card(
                    color: Colors.green.shade50,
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
                              color: Colors.green,
                            ),
                            textAlign: TextAlign.center,
                          ),
                          Slider(
                            value: _intensityLikert,
                            min: 0,
                            max: 10,
                            divisions: 10,
                            label: _intensityLikert.round().toString(),
                            activeColor: Colors.green,
                            inactiveColor: Colors.green.shade200,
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

                  // 4. Adjuntar Vídeo Opcional (Grabación o Galería)
                  const Text(
                    '4. Registro en vídeo (Opcional):',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  if (_recordedVideo == null)
                    OutlinedButton.icon(
                      onPressed: _showVideoSourceOptions,
                      icon: const Icon(Icons.videocam_outlined, color: Colors.green),
                      label: const Text('Grabar o adjuntar vídeo de la actividad'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.green,
                        side: const BorderSide(color: Colors.green),
                        minimumSize: const Size(double.infinity, 48),
                      ),
                    )
                  else
                    Card(
                      elevation: 1,
                      color: Colors.green.shade50,
                      child: Padding(
                        padding: const EdgeInsets.all(12.0),
                        child: Row(
                          children: [
                            const Icon(Icons.video_file, color: Colors.green, size: 36),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Vídeo adjuntado con éxito',
                                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                                  ),
                                  Text(
                                    _recordedVideo!.path.split(Platform.pathSeparator).last,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 12, color: Colors.black54),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.close, color: Colors.red),
                              tooltip: 'Eliminar vídeo',
                              onPressed: () {
                                setState(() {
                                  _recordedVideo = null;
                                });
                              },
                            ),
                          ],
                        ),
                      ),
                    ),

                  const Divider(height: 32),

                  // 5. Observaciones
                  const Text(
                    '5. Notas / Observaciones opcionales:',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _notesController,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      hintText: 'Ej. Terreno con pendientes pronunciadas...',
                      border: OutlineInputBorder(),
                    ),
                  ),

                  const SizedBox(height: 24),

                  // Botón Guardar
                  ElevatedButton.icon(
                    onPressed: _isSaving ? null : _saveActivityLog,
                    icon: const Icon(Icons.save),
                    label: _isSaving
                        ? const CircularProgressIndicator(color: Colors.white)
                        : const Text('GUARDAR ACTIVIDAD LOCALMENTE', style: TextStyle(fontSize: 16)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.green,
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