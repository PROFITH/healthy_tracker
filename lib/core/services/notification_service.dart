import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

class NotificationService {
  static final NotificationService _instance = NotificationService._internal();
  factory NotificationService() => _instance;
  NotificationService._internal();

  final FlutterLocalNotificationsPlugin _notificationsPlugin =
      FlutterLocalNotificationsPlugin();

  Future<void> init() async {
    tz.initializeTimeZones();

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

    await _notificationsPlugin.initialize(initSettings);
  }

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