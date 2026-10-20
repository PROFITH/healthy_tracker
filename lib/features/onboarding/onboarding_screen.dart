// lib/features/onboarding/onboarding_screen.dart

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/constants/app_config.dart';
import '../../core/network/redcap_service.dart';
import '../ema/ema_config.dart';
import '../ema/ema_service.dart';
import '../home/home_screen.dart';

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final TextEditingController _idController = TextEditingController();
  bool _isLoading = false;

  void _connectParticipant() async {
    final participantId = _idController.text.trim();
    if (participantId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Por favor, introduce el ID asignado en el estudio.')),
      );
      return;
    }

    setState(() {
      _isLoading = true;
    });

    // 1. Fetch live configuration from REDCap REST API
    final config = await RedCapService.fetchParticipantConfig(participantId);

    if (!mounted) return;

    setState(() {
      _isLoading = false;
    });

    if (config != null) {
      // 2. Map ParticipantConfig to AppStudyConfig for HomeScreen
      final studyConfig = AppStudyConfig(
        participantId: config.recordId,
        enableEating: config.enableEating,
        enableSleeping: config.enableSleeping,
        enableNonWear: config.enableNonWear,
        enableGenericActivity: config.enableGeneric,
        nonWearDevices: config.assignedDevices,
        assignedActivities: config.assignedActivities.values.toList(),
        prefilledMeals: config.prefilledMeals,
        // Los avisos se configuran en la app; por defecto, los del estudio.
        ema: await EmaConfig.load(),
      );

      // <-- 2. Guardar la configuración de forma persistente en el dispositivo
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('saved_study_config', studyConfig.toJson());

      // Calendario de avisos
      await EmaService().ensureScheduled(studyConfig);

      if (!mounted) return;

      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (context) => HomeScreen(config: studyConfig),
        ),
      );
    } else {
      // Show explicit error notification
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error: No se pudo encontrar el registro "$participantId" en REDCap o falló la conexión.'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('HealthyTracker'),
        backgroundColor: Colors.teal,
        foregroundColor: Colors.white,
      ),
      body: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Icon(
              Icons.health_and_safety,
              size: 80,
              color: Colors.teal,
            ),
            const SizedBox(height: 24),
            const Text(
              'Bienvenido a HealthyTracker',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            const Text(
              'Proyecto de investigación sobre nutrición y actividad física',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, color: Colors.grey),
            ),
            const SizedBox(height: 32),
            TextField(
              controller: _idController,
              decoration: const InputDecoration(
                labelText: 'ID del Participante',
                hintText: 'Ejemplo: 1, 2, 3...',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.person_pin),
              ),
            ),
            const SizedBox(height: 20),
            ElevatedButton(
              onPressed: _isLoading ? null : _connectParticipant,
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.teal,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 16),
              ),
              child: _isLoading
                  ? const CircularProgressIndicator(color: Colors.white)
                  : const Text('Sincronizar e Iniciar Estudio', style: TextStyle(fontSize: 16)),
            ),
          ],
        ),
      ),
    );
  }
}