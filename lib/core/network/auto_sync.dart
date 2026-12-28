// lib/core/network/auto_sync.dart

import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/app_config.dart';
import '../export/drive_upload.dart';
import 'redcap_service.dart';
import 'redcap_settings.dart';

/// Envío sin que el participante pulse ⟳: al abrir la app o volver a ella, al
/// cerrar un formulario o un aviso y, en Android, cada pocas horas aunque la
/// app esté cerrada (`BackgroundSync.kt`).
///
/// Va por la misma conexión que ⟳: Google Drive si está configurado; si no,
/// REDCap. Sin ninguna, no hace nada. Si falla no avisa: los registros siguen
/// en el móvil para el siguiente envío.
class AutoSync {
  static const _channel = MethodChannel('healthy_tracker/sync');

  /// Al abrir la app o volver a ella, como mucho cada 5 minutos.
  static const interval = DriveUpload.autoInterval;

  /// Tras un formulario o un aviso.
  static const afterFormInterval = Duration(seconds: 30);

  static DateTime? _lastAttempt;

  /// Las pruebas de otras pantallas lo apagan.
  @visibleForTesting
  static bool enabled = true;

  @visibleForTesting
  static void reset() => _lastAttempt = null;

  static Future<void> maybeSend(String participantId, {Duration minInterval = interval}) async {
    if (!enabled) return;
    if (DriveUploadSettings.instance.isConfigured) {
      await DriveUpload.maybeUpload(participantId, minInterval: minInterval);
      return;
    }
    if (!RedcapSettings.instance.hasToken) return;
    final last = _lastAttempt;
    if (last != null && DateTime.now().difference(last) < minInterval) return;
    _lastAttempt = DateTime.now();
    try {
      await RedcapSettings.instance.reloadLastSent();
      await RedCapService.syncAllData(participantId);
    } catch (e) {
      debugPrint('Envío automático a REDCap: $e');
    }
  }

  /// El envío que pide el sistema. False si algo falló y conviene repetirlo
  /// dentro de un rato.
  static Future<bool> runScheduled() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString('saved_study_config');
    if (saved == null || saved.isEmpty) return true;
    try {
      final participantId = AppStudyConfig.fromJson(saved).participantId;
      if (participantId.isEmpty || participantId == 'DESCONOCIDO') return true;
      if (DriveUploadSettings.instance.isConfigured) {
        await DriveUpload.uploadNew(participantId);
        return true;
      }
      if (!RedcapSettings.instance.hasToken) return true;
      _lastAttempt = DateTime.now();
      await RedCapService.syncAllData(participantId);
      return RedCapService.lastError == null;
    } catch (e) {
      debugPrint('Envío en segundo plano: $e');
      return false;
    }
  }

  /// Con la app viva, el envío programado lo hace ella.
  static void init() {
    if (kIsWeb || !Platform.isAndroid) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'run') return runScheduled();
      throw MissingPluginException();
    });
  }
}

/// Entrada del motor sin pantalla que arranca `BackgroundSync.kt` con la app
/// cerrada. Solo tiene los plugins de preferencias y de base de datos.
@pragma('vm:entry-point')
Future<void> backgroundSyncMain() async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  var ok = false;
  try {
    await RedcapSettings.instance.load();
    await DriveUploadSettings.instance.load();
    ok = await AutoSync.runScheduled();
  } catch (e) {
    debugPrint('Envío en segundo plano: $e');
  }
  await AutoSync._channel.invokeMethod<void>('done', ok);
}
