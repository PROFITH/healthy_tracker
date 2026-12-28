import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'core/constants/app_config.dart';
import 'core/database/database_helper.dart';
import 'core/export/drive_upload.dart';
import 'core/network/auto_sync.dart';
import 'core/network/redcap_settings.dart';
import 'core/services/notification_service.dart';
import 'core/storage/app_files.dart';
import 'core/theme/app_theme.dart';
import 'features/ema/ema_config.dart';
import 'features/ema/ema_router.dart';
import 'features/ema/ema_service.dart';
import 'features/ema/morning_watcher.dart';
import 'features/home/home_screen.dart';
import 'features/onboarding/onboarding_screen.dart';
import 'features/tutorial/tutorial_screen.dart';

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

  // Conexión con REDCap configurada en la app (opcional)
  await RedcapSettings.instance.load();
  // Envío a Google Drive configurado en la app (opcional)
  await DriveUploadSettings.instance.load();
  // Envío programado varias veces al día (Android)
  AutoSync.init();
  // Tema claro u oscuro elegido por el participante
  await AppTheme.load();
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

  // Tutorial al arrancar si aún no se ha visto (por ejemplo, tras actualizar
  // la app); si se abrió desde un aviso, primero el aviso.
  final showTutorial =
      initialConfig != null && launchPayload == null && !(prefs.getBool(TutorialScreen.seenKey) ?? false);

  runApp(HealthyTrackerApp(initialConfig: initialConfig, showTutorial: showTutorial));

  // Reprograma los avisos pendientes sin retrasar el arranque.
  if (initialConfig != null) {
    unawaited(EmaService().ensureScheduled(initialConfig));
  }

  // Fotos de comidas guardadas por versiones anteriores, que aún están en la
  // caché del móvil.
  unawaited(DatabaseHelper.instance.database.then(AppFiles.rescueMealPhotos).catchError((Object e) {
    debugPrint('No se pudieron revisar las fotos de las comidas: $e');
    return 0;
  }));

  // Si la app se abrió desde un aviso, mostrarlo tras el primer frame.
  if (launchPayload != null && initialConfig != null) {
    final payload = launchPayload;
    WidgetsBinding.instance.addPostFrameCallback((_) => _openEmaPrompt(payload));
  }
}

class HealthyTrackerApp extends StatelessWidget {
  final AppStudyConfig? initialConfig;
  final bool showTutorial;

  const HealthyTrackerApp({super.key, this.initialConfig, this.showTutorial = false});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: AppTheme.mode,
      builder: (context, mode, _) => MaterialApp(
        title: 'HealthyTracker',
        navigatorKey: navigatorKey,
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        themeMode: mode,
        // 2. Si ya hay configuración, arranca directo en HomeScreen; si no, en OnboardingScreen
        home: initialConfig != null
            ? HomeScreen(config: initialConfig!, showTutorial: showTutorial)
            : const OnboardingScreen(),
      ),
    );
  }
}