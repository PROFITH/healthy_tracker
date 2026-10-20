import 'package:flutter/material.dart';
import '../../../core/database/compendium_repository.dart';
import '../../../core/database/database_helper.dart';
import '../../compendium/compendium_picker.dart';

/// Registro manual de una actividad física desde la pantalla principal. La
/// actividad se elige en el compendio completo (el mismo buscador que los
/// avisos de ejercicio y aleatorios).
class GenericFormScreen extends StatefulWidget {
  final String participantId;
  final CompendiumRepository? compendium;

  const GenericFormScreen({super.key, required this.participantId, this.compendium});

  @override
  State<GenericFormScreen> createState() => _GenericFormScreenState();
}

class _GenericFormScreenState extends State<GenericFormScreen> {
  CompendiumActivity? _activity;

  // Marcas temporales (Inicio y Fin)
  DateTime _startDate = DateTime.now();
  TimeOfDay _startTime = TimeOfDay.now();
  DateTime _endDate = DateTime.now();
  TimeOfDay _endTime = TimeOfDay.now();

  // Escala Likert de Intensidad (0 a 10)
  double _intensityLikert = 3.0;

  final TextEditingController _notesController = TextEditingController();

  bool _isSaving = false;

  @override
  void dispose() {
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _pickActivity() async {
    final picked = await pickCompendiumActivity(
      context,
      participantId: widget.participantId,
      title: '¿Qué actividad hiciste?',
      repository: widget.compendium,
    );
    if (picked != null && mounted) setState(() => _activity = picked);
  }

  Future<void> _selectDateTime(bool isStart) async {
    final DateTime? pickedDate = await showDatePicker(
      context: context,
      initialDate: isStart ? _startDate : _endDate,
      firstDate: DateTime(2024),
      lastDate: DateTime(2030),
    );

    if (pickedDate == null || !mounted) return;

    final TimeOfDay? pickedTime = await showTimePicker(context: context, initialTime: isStart ? _startTime : _endTime);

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

  void _saveActivityLog() async {
    final activity = _activity;
    if (activity == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Por favor, selecciona una actividad.')));
      return;
    }

    final startDateTime = DateTime(
      _startDate.year,
      _startDate.month,
      _startDate.day,
      _startTime.hour,
      _startTime.minute,
    );

    final endDateTime = DateTime(_endDate.year, _endDate.month, _endDate.day, _endTime.hour, _endTime.minute);

    if (endDateTime.isBefore(startDateTime)) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('La hora de fin debe ser posterior a la de inicio.')));
      return;
    }

    setState(() {
      _isSaving = true;
    });

    final logData = {
      'participant_id': widget.participantId,
      'activity_code': activity.code,
      'activity_description': activity.description,
      'mets': activity.mets,
      'start_time': startDateTime.toIso8601String(),
      'end_time': endDateTime.toIso8601String(),
      'intensity_likert': _intensityLikert.toInt(),
      'borg_rpe': _intensityLikert.toInt(),
      'notes': _notesController.text.trim(),
      'is_synced': 0,
    };

    await DatabaseHelper.instance.insertGenericActivityLog(logData);

    if (!mounted) return;

    setState(() {
      _isSaving = false;
    });

    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Actividad registrada correctamente.'), backgroundColor: Colors.green));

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
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 1. Actividad del compendio completo
            const Text(
              '1. Selecciona la actividad realizada:',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Card(
              elevation: 0,
              shape: RoundedRectangleBorder(
                side: BorderSide(color: Colors.green.shade200),
                borderRadius: BorderRadius.circular(8),
              ),
              child: ListTile(
                key: const ValueKey('generic_pick_activity'),
                leading: const Icon(Icons.search, color: Colors.green),
                title: Text(_activity?.description ?? 'Buscar en el compendio de actividades'),
                subtitle: _activity == null ? null : Text(_activity!.heading),
                trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                onTap: _pickActivity,
              ),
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
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Colors.green),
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

            // 4. Observaciones
            const Text(
              '4. Notas / Observaciones opcionales:',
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
