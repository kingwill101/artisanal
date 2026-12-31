import 'desktop_notifications.dart';

/// Stub for platforms without native process support.
Future<bool> sendDesktopNotification(
  DesktopNotifications config,
  String title, {
  required String body,
  required String subtitle,
  required String sound,
  required String icon,
  required bool silent,
}) => Future<bool>.value(false);
