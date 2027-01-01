import 'browser_notification_stub.dart'
    if (dart.library.js_interop) 'browser_notification_web.dart' as impl;

/// Sends one browser notification through the Web Notifications API.
///
/// On non-web platforms (or in non-browser JavaScript environments) this
/// reports `false` without side effects.
Future<bool> sendBrowserNotification(
  String title, {
  String body = '',
  String icon = '',
  bool silent = false,
  Duration timeout = const Duration(seconds: 10),
}) => impl.sendBrowserNotification(
  title,
  body: body,
  icon: icon,
  silent: silent,
  timeout: timeout,
);
