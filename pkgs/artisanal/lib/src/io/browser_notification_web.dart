import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

/// Browser implementation of [sendBrowserNotification] using the Web
/// Notifications API.
///
/// Requests permission when it is still `default`, returns `false` when
/// permission is denied or the API is unavailable, and returns `true` after
/// constructing the notification when permission is granted.
Future<bool> sendBrowserNotification(
  String title, {
  String body = '',
  String icon = '',
  bool silent = false,
  Duration timeout = const Duration(seconds: 10),
}) async {
  if (timeout <= Duration.zero) return false;
  try {
    var permission = web.Notification.permission;
    if (permission == 'default') {
      final requested = await web.Notification.requestPermission()
          .toDart
          .timeout(timeout);
      permission = requested.toDart;
    }
    if (permission != 'granted') return false;
    final options = web.NotificationOptions(body: body, silent: silent);
    if (icon.isNotEmpty) options.icon = icon;
    web.Notification(title, options);
    return true;
  } catch (_) {
    // Permission prompts, insecure contexts, and unsupported hosts must not
    // disrupt CLI output; report the notification as not shown.
    return false;
  }
}
