import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'core/constants/app_config.dart';
import 'features/home/home_screen.dart';
import 'features/onboarding/onboarding_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // 1. Consultar si hay configuración previa guardada
  final prefs = await SharedPreferences.getInstance();
  final String? savedConfigJson = prefs.getString('saved_study_config');

  AppStudyConfig? initialConfig;
  if (savedConfigJson != null && savedConfigJson.isNotEmpty) {
    try {
      initialConfig = AppStudyConfig.fromJson(savedConfigJson);
    } catch (e) {
      initialConfig = null; // Si el JSON estuviera corrupto, pedirá login de nuevo
    }
  }

  runApp(HealthyTrackerApp(initialConfig: initialConfig));
}

class HealthyTrackerApp extends StatelessWidget {
  final AppStudyConfig? initialConfig;

  const HealthyTrackerApp({super.key, this.initialConfig});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'HealthyTracker',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
        useMaterial3: true,
      ),
      // 2. Si ya hay configuración, arranca directo en HomeScreen; si no, en OnboardingScreen
      home: initialConfig != null
          ? HomeScreen(config: initialConfig!)
          : const OnboardingScreen(),
    );
  }
}