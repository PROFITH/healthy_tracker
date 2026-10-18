import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

/// Zona horaria del estudio. `timezone` arranca en UTC si no se fija una, y
/// el recordatorio diario se repite por hora local.
const String studyTimeZone = 'Europe/Madrid';

/// Prefijo del payload de los avisos aleatorios: `ema:<id del aviso>`.
const String emaPayloadPrefix = 'ema:';

/// Los avisos aleatorios usan ids a partir de aquí (el 0 es el recordatorio).
const int emaNotificationIdBase = 1000;

class NotificationService {
  static final NotificationService _instance = NotificationService._internal();
  factory NotificationService() => _instance;
  NotificationService._internal();

  final FlutterLocalNotificationsPlugin _notificationsPlugin =
      FlutterLocalNotificationsPlugin();

  bool _initialized = false;

  /// Inicializa el plugin. [onPayload] recibe el payload de la notificación
  /// que el participante pulse mientras la app está abierta o en segundo plano.
  Future<void> init({void Function(String payload)? onPayload}) async {
    if (_initialized) return;
    tz.initializeTimeZones();
    try {
      tz.setLocalLocation(tz.getLocation(studyTimeZone));
    } catch (_) {}

    // 1. Configuración Android
    const androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');

    // 2. Configuración iOS / macOS (Darwin)
    const darwinSettings = DarwinInitializationSettings(
      requestAlertPermission: false, // Pedimos el permiso explícitamente en schedule
      requestBadgePermission: false,
      requestSoundPermission: false,
    );

    const initSettings = InitializationSettings(
      android: androidSettings,
      iOS: darwinSettings,
    );

    await _notificationsPlugin.initialize(
      initSettings,
      onDidReceiveNotificationResponse: (response) {
        final payload = response.payload;
        if (payload != null && onPayload != null) onPayload(payload);
      },
    );
    _initialized = true;
  }

  /// Payload de la notificación que abrió la app desde cerrada, si la hubo.
  Future<String?> launchPayload() async {
    final details = await _notificationsPlugin.getNotificationAppLaunchDetails();
    if (details?.didNotificationLaunchApp != true) return null;
    return details?.notificationResponse?.payload;
  }

  /// Pide permiso de notificaciones (Android 13+ e iOS).
  Future<void> requestPermissions() async {
    if (Platform.isAndroid) {
      final androidImpl = _notificationsPlugin
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      await androidImpl?.requestNotificationsPermission();
    }

    if (Platform.isIOS) {
      final iosImpl = _notificationsPlugin
          .resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();
      await iosImpl?.requestPermissions(alert: true, badge: true, sound: true);
    }
  }

  /// Programa un aviso aleatorio para el instante [when] (hora absoluta).
  /// En Android la notificación desaparece sola al caducar ([expiry]).
  Future<void> scheduleEmaPrompt({
    required int promptId,
    required DateTime when,
    required Duration expiry,
  }) async {
    final androidDetails = AndroidNotificationDetails(
      'ema_prompt_channel',
      'Avisos aleatorios RUN4HEALTH',
      channelDescription: 'Preguntas breves sobre lo que estás haciendo',
      importance: Importance.max,
      priority: Priority.high,
      category: AndroidNotificationCategory.reminder,
      timeoutAfter: expiry.inMilliseconds,
    );
    const darwinDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentSound: true,
      interruptionLevel: InterruptionLevel.timeSensitive,
    );
    final details = NotificationDetails(android: androidDetails, iOS: darwinDetails);

    final scheduled = tz.TZDateTime.from(when.toUtc(), tz.UTC);
    Future<void> schedule(AndroidScheduleMode mode) => _notificationsPlugin.zonedSchedule(
          emaNotificationIdBase + promptId,
          '¿Qué estás haciendo ahora mismo?',
          'Toca para contestar. Solo te llevará unos segundos.',
          scheduled,
          details,
          androidScheduleMode: mode,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.absoluteTime,
          payload: '$emaPayloadPrefix$promptId',
        );

    try {
      await schedule(AndroidScheduleMode.exactAllowWhileIdle);
    } catch (e) {
      // Sin permiso de alarmas exactas el aviso puede llegar unos minutos tarde.
      debugPrint('Alarma exacta no permitida, se usa inexacta: $e');
      await schedule(AndroidScheduleMode.inexactAllowWhileIdle);
    }
  }

  Future<void> cancelEmaPrompt(int promptId) =>
      _notificationsPlugin.cancel(emaNotificationIdBase + promptId);

  /// Solicita permisos en ambas plataformas y programa el aviso diario a las 21:15
  Future<void> scheduleDailyReminder() async {
    // Permisos en Android (Android 13+)
    if (Platform.isAndroid) {
      final androidImpl = _notificationsPlugin
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      await androidImpl?.requestNotificationsPermission();
    }

    // Permisos en iOS (Diálogo nativo de autorización de Apple)
    if (Platform.isIOS) {
      final iosImpl = _notificationsPlugin
          .resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();
      await iosImpl?.requestPermissions(
        alert: true,
        badge: true,
        sound: true,
      );
    }

    // Detalles del canal en Android
    const androidDetails = AndroidNotificationDetails(
      'daily_reminder_channel',
      'Recordatorio Diario RUN4HEALTH',
      channelDescription: 'Canal para el recordatorio diario de registro de datos',
      importance: Importance.high,
      priority: Priority.high,
    );

    // Detalles en iOS
    const darwinDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
    );

    const notificationDetails = NotificationDetails(
      android: androidDetails,
      iOS: darwinDetails,
    );

    await _notificationsPlugin.zonedSchedule(
      0, // ID único
      'RUN4HEALTH · Resumen del día 📋',
      'Recuerda revisar tus comidas, actividades o momentos sin dispositivo de hoy y pulsa sincronizar.',
      _nextInstanceOfTime(21, 15),
      notificationDetails,
      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
      matchDateTimeComponents: DateTimeComponents.time, // Se repite diariamente a las 21:15
    );

    debugPrint('Recordatorio diario programado para las 21:00 h (Android / iOS).');
  }

  tz.TZDateTime _nextInstanceOfTime(int hour, int minute) {
    final tz.TZDateTime now = tz.TZDateTime.now(tz.local);
    tz.TZDateTime scheduledDate =
        tz.TZDateTime(tz.local, now.year, now.month, now.day, hour, minute);
    if (scheduledDate.isBefore(now)) {
      scheduledDate = scheduledDate.add(const Duration(days: 1));
    }
    return scheduledDate;
  }
}