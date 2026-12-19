import 'dart:io';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Android Foreground Service & persistent progress notification manager for background transfers.
class ForegroundTransferService {
  static const _channelId = 'tank_drive_transfers';
  static const _channelName = 'Tank Drive Transfers';
  static const _notificationId = 4101;

  static final FlutterLocalNotificationsPlugin _notifications =
      FlutterLocalNotificationsPlugin();

  static Future<void> initialize() async {
    if (!Platform.isAndroid) return;

    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: _channelId,
        channelName: _channelName,
        channelDescription: 'Background upload and download progress for Tank Drive',
        channelImportance: NotificationChannelImportance.LOW,
        priority: NotificationPriority.LOW,
      ),
      iosNotificationOptions: const IOSNotificationOptions(),
      foregroundTaskOptions: ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.nothing(),
        autoRunOnBoot: false,
        allowWakeLock: true,
        allowWifiLock: true,
      ),
    );

    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    await _notifications.initialize(
      const InitializationSettings(android: androidInit),
    );
  }

  static Future<void> startIfNeeded({required String title, required String body}) async {
    if (!Platform.isAndroid) return;
    if (await FlutterForegroundTask.isRunningService) {
      await FlutterForegroundTask.updateService(
        notificationTitle: title,
        notificationText: body,
      );
      return;
    }
    await FlutterForegroundTask.startService(
      serviceId: _notificationId,
      notificationTitle: title,
      notificationText: body,
    );
  }

  static Future<void> updateProgress({
    required String title,
    required String body,
    required int progressPercent,
  }) async {
    if (!Platform.isAndroid) return;
    final androidDetails = AndroidNotificationDetails(
      _channelId,
      _channelName,
      channelDescription: 'Background upload and download progress',
      importance: Importance.low,
      priority: Priority.low,
      onlyAlertOnce: true,
      ongoing: progressPercent < 100,
      showProgress: true,
      maxProgress: 100,
      progress: progressPercent.clamp(0, 100),
    );

    await _notifications.show(
      _notificationId,
      title,
      body,
      NotificationDetails(android: androidDetails),
    );
  }

  static Future<void> stop() async {
    if (!Platform.isAndroid) return;
    await _notifications.cancel(_notificationId);
    if (await FlutterForegroundTask.isRunningService) {
      await FlutterForegroundTask.stopService();
    }
  }
}
