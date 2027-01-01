/// Non-web implementation: no browser Notifications API is available.
Future<bool> sendBrowserNotification(
  String title, {
  String body = '',
  String icon = '',
  bool silent = false,
  Duration timeout = const Duration(seconds: 10),
}) async => false;
