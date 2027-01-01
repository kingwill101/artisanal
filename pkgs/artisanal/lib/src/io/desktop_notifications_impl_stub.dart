import 'browser_notification.dart';
import 'desktop_notifications.dart';

/// Browser implementation of [DesktopNotifications.send].
Future<bool> sendDesktopNotification(
  DesktopNotifications config,
  String title, {
  required String body,
  required String subtitle,
  required String sound,
  required String icon,
  required bool silent,
}) => sendBrowserNotification(
  title,
  body: body,
  icon: icon,
  silent: silent,
  timeout: config.timeout,
);
