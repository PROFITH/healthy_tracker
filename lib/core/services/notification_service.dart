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

/// Payload de los recordatorios de los días de banda.
const String strapPayload = 'strap';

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

  /// Último error al programar un aviso, para mostrarlo en «Comprobar avisos».
  String? lastScheduleError;

  static const _emaChannelId = 'ema_prompt_channel';

  AndroidNotificationDetails _emaAndroidDetails(Duration? expiry) => AndroidNotificationDetails(
        _emaChannelId,
        'Avisos RUN4HEALTH',
        channelDescription: 'Preguntas breves sobre tu sueño, comidas y actividad',
        importance: Importance.max,
        priority: Priority.high,
        category: AndroidNotificationCategory.reminder,
        visibility: NotificationVisibility.public,
        // Sigue en la barra al tocarla, hasta contestar o caducar.
        autoCancel: false,
        timeoutAfter: expiry?.inMilliseconds,
      );

  static const _emaDarwinDetails = DarwinNotificationDetails(
    presentAlert: true,
    presentSound: true,
    interruptionLevel: InterruptionLevel.timeSensitive,
  );

  /// Programa un aviso para el instante [when] (hora absoluta).
  /// En Android la notificación se queda en la barra, también al tocarla,
  /// hasta que el aviso se contesta ([cancelEmaPrompt]) o caduca ([expiry]).
  Future<void> scheduleEmaPrompt({
    required int promptId,
    required DateTime when,
    required Duration expiry,
    required String title,
    required String body,
  }) async {
    final details = NotificationDetails(
      android: _emaAndroidDetails(expiry),
      iOS: _emaDarwinDetails,
    );

    final scheduled = tz.TZDateTime.from(when.toUtc(), tz.UTC);
    Future<void> schedule(AndroidScheduleMode mode) => _notificationsPlugin.zonedSchedule(
          emaNotificationIdBase + promptId,
          title,
          body,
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
      try {
        await schedule(AndroidScheduleMode.inexactAllowWhileIdle);
      } catch (e2) {
        lastScheduleError = '$e2';
        rethrow;
      }
    }
  }

  /// Muestra ahora una notificación de prueba (no necesita alarmas).
  Future<void> showTestNotification() => _notificationsPlugin.show(
        emaNotificationIdBase - 1,
        'Prueba de avisos RUN4HEALTH',
        'Si ves esto fuera de la app, las notificaciones funcionan.',
        NotificationDetails(android: _emaAndroidDetails(null), iOS: _emaDarwinDetails),
      );

  /// Id de la notificación que avisa del final de una fase de la prueba de
  /// la cama (solo hay una a la vez).
  static const bedStepNotificationId = emaNotificationIdBase - 2;

  /// Avisa en [when] de que termina una fase de la prueba de la cama, por si
  /// el móvil tiene la pantalla apagada o la app está en segundo plano.
  Future<void> scheduleBedStepEnd({required DateTime when, required String title, required String body}) async {
    final details = NotificationDetails(android: _emaAndroidDetails(null), iOS: _emaDarwinDetails);
    final scheduled = tz.TZDateTime.from(when.toUtc(), tz.UTC);
    Future<void> schedule(AndroidScheduleMode mode) => _notificationsPlugin.zonedSchedule(
          bedStepNotificationId,
          title,
          body,
          scheduled,
          details,
          androidScheduleMode: mode,
          uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime,
        );
    try {
      await schedule(AndroidScheduleMode.exactAllowWhileIdle);
    } catch (_) {
      await schedule(AndroidScheduleMode.inexactAllowWhileIdle);
    }
  }

  Future<void> cancelBedStepEnd() => _notificationsPlugin.cancel(bedStepNotificationId);

  /// Id de la notificación que avisa del final de la prueba de Cooper.
  static const cooperEndNotificationId = emaNotificationIdBase - 3;

  /// Avisa en [when] de que terminan los 12 min de la prueba de Cooper, con
  /// sonido y vibración aunque la pantalla se apague.
  Future<void> scheduleCooperEnd(DateTime when) async {
    final details = NotificationDetails(android: _emaAndroidDetails(null), iOS: _emaDarwinDetails);
    final scheduled = tz.TZDateTime.from(when.toUtc(), tz.UTC);
    Future<void> schedule(AndroidScheduleMode mode) => _notificationsPlugin.zonedSchedule(
          cooperEndNotificationId,
          'Prueba de Cooper',
          '¡Tiempo! Para y quédate donde estás.',
          scheduled,
          details,
          androidScheduleMode: mode,
          uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime,
        );
    try {
      await schedule(AndroidScheduleMode.exactAllowWhileIdle);
    } catch (_) {
      await schedule(AndroidScheduleMode.inexactAllowWhileIdle);
    }
  }

  Future<void> cancelCooperEnd() => _notificationsPlugin.cancel(cooperEndNotificationId);

  /// Ids de los recordatorios de los días de banda (víspera y mañana de cada
  /// día): de aquí hacia abajo, uno por [slot].
  static const strapReminderIdBase = emaNotificationIdBase - 10;

  /// Programa el recordatorio [slot] de los días de banda para [when].
  Future<void> scheduleStrapReminder({
    required int slot,
    required DateTime when,
    required String title,
    required String body,
  }) async {
    final details = NotificationDetails(android: _emaAndroidDetails(null), iOS: _emaDarwinDetails);
    final scheduled = tz.TZDateTime.from(when.toUtc(), tz.UTC);
    Future<void> schedule(AndroidScheduleMode mode) => _notificationsPlugin.zonedSchedule(
          strapReminderIdBase - slot,
          title,
          body,
          scheduled,
          details,
          androidScheduleMode: mode,
          uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime,
          payload: strapPayload,
        );
    try {
      await schedule(AndroidScheduleMode.exactAllowWhileIdle);
    } catch (_) {
      await schedule(AndroidScheduleMode.inexactAllowWhileIdle);
    }
  }

  Future<void> cancelStrapReminder(int slot) => _notificationsPlugin.cancel(strapReminderIdBase - slot);

  /// Estado de los permisos y avisos programados, para «Comprobar avisos».
  Future<NotificationDiagnostics> diagnostics() async {
    bool? enabled;
    bool? exact;
    if (Platform.isAndroid) {
      final androidImpl = _notificationsPlugin
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      enabled = await androidImpl?.areNotificationsEnabled();
      exact = await androidImpl?.canScheduleExactNotifications();
    }
    final pending = await _notificationsPlugin.pendingNotificationRequests();
    return NotificationDiagnostics(
      notificationsEnabled: enabled,
      exactAlarmsAllowed: exact,
      pendingCount: pending.length,
      lastError: lastScheduleError,
    );
  }

  /// Abre el ajuste de alarmas exactas (Android 12+), si hace falta.
  Future<void> requestExactAlarms() async {
    if (!Platform.isAndroid) return;
    final androidImpl = _notificationsPlugin
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    await androidImpl?.requestExactAlarmsPermission();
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

    debugPrint('Recordatorio diario programado para las 21:15 h (Android / iOS).');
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

class NotificationDiagnostics {
  /// null cuando la plataforma no lo dice (iOS).
  final bool? notificationsEnabled;
  final bool? exactAlarmsAllowed;
  final int pendingCount;
  final String? lastError;

  const NotificationDiagnostics({
    required this.notificationsEnabled,
    required this.exactAlarmsAllowed,
    required this.pendingCount,
    required this.lastError,
  });
}
