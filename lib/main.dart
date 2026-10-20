import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'core/constants/app_config.dart';
import 'core/services/notification_service.dart';
import 'features/ema/ema_config.dart';
import 'features/ema/ema_router.dart';
import 'features/ema/ema_service.dart';
import 'features/ema/morning_watcher.dart';
import 'features/home/home_screen.dart';
import 'features/onboarding/onboarding_screen.dart';

/// Permite abrir un aviso aleatorio desde la notificación.
final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

void _openEmaPrompt(String payload) {
  final promptId = EmaService.promptIdFromPayload(payload);
  final navigator = navigatorKey.currentState;
  if (promptId == null || navigator == null) return;
  openEmaPrompt(navigator, promptId);
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // 1. Consultar si hay configuración previa guardada
  final prefs = await SharedPreferences.getInstance();
  final String? savedConfigJson = prefs.getString('saved_study_config');

  AppStudyConfig? initialConfig;
  if (savedConfigJson != null && savedConfigJson.isNotEmpty) {
    try {
      initialConfig = AppStudyConfig.fromJson(savedConfigJson).withEma(await EmaConfig.load());
    } catch (e) {
      initialConfig = null; // Si el JSON estuviera corrupto, pedirá login de nuevo
    }
  }

  // 2. Notificaciones y avisos aleatorios (EMA)
  String? launchPayload;
  try {
    await NotificationService().init(onPayload: _openEmaPrompt);
    // El aviso de sueño al desbloquear lo publica el código nativo (Android).
    MorningWatcher.init(onPayload: _openEmaPrompt);
    launchPayload = await NotificationService().launchPayload() ?? await MorningWatcher.launchPayload();
  } catch (e) {
    debugPrint('No se pudieron inicializar las notificaciones: $e');
  }

  runApp(HealthyTrackerApp(initialConfig: initialConfig));

  // Reprograma los avisos pendientes sin retrasar el arranque.
  if (initialConfig != null) {
    unawaited(EmaService().ensureScheduled(initialConfig));
  }

  // Si la app se abrió desde un aviso, mostrarlo tras el primer frame.
  if (launchPayload != null && initialConfig != null) {
    final payload = launchPayload;
    WidgetsBinding.instance.addPostFrameCallback((_) => _openEmaPrompt(payload));
  }
}

class HealthyTrackerApp extends StatelessWidget {
  final AppStudyConfig? initialConfig;

  const HealthyTrackerApp({super.key, this.initialConfig});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'HealthyTracker',
      navigatorKey: navigatorKey,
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