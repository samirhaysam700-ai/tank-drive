import 'dart:io';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Android Foreground Service & persistent progress notification manager for background transfers.
/// All calls are best-effort so OS notification/battery restrictions never crash or stall transfers.
class ForegroundTransferService {
  static const _channelId = 'tank_drive_transfers';
  static const _channelName = 'Tank Drive Transfers';
  static const _notificationId = 4101;

  static final FlutterLocalNotificationsPlugin _notifications =
      FlutterLocalNotificationsPlugin();
  static bool _initialized = false;

  static Future<void> initialize() async {
    if (!Platform.isAndroid || _initialized) return;
    try {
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
      _initialized = true;
    } catch (_) {
      // Non-fatal: continue without foreground notification wrapper
    }
  }

  static Future<void> startIfNeeded({required String title, required String body}) async {
    if (!Platform.isAndroid) return;
    try {
      final perm = await FlutterForegroundTask.checkNotificationPermission();
      if (perm != NotificationPermission.granted) {
        // Show standard notification fallback only when permission is granted; don't block upload.
        return;
      }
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
    } catch (_) {
      // Never block or abort uploads due to Android 14+ / OEM foreground service limits
    }
  }

  static Future<void> updateProgress({
    required String title,
    required String body,
    required int progressPercent,
  }) async {
    if (!Platform.isAndroid) return;
    try {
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
    } catch (_) {
      // Non-fatal notification update failure
    }
  }

  static Future<void> stop() async {
    if (!Platform.isAndroid) return;
    try {
      await _notifications.cancel(_notificationId);
      if (await FlutterForegroundTask.isRunningService) {
        await FlutterForegroundTask.stopService();
      }
    } catch (_) {
      // Non-fatal cleanup failure
    }
  }
}
