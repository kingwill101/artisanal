import 'desktop_notifications_impl_io.dart'
    if (dart.library.js_interop) 'desktop_notifications_impl_stub.dart'
    as impl;

/// Native notification command family, including an explicitly unsupported host.
enum DesktopNotificationPlatform { linux, macOS, unsupported }

/// Platform integration for best-effort desktop notifications.
///
/// Native platforms use their command-line notifier. Browser/WebAssembly builds
/// use the Web Notifications API and report `false` when permission is denied,
/// the API is unavailable, or the permission request times out.
final class DesktopNotifications {
  const DesktopNotifications({
    this.timeout = const Duration(seconds: 10),
    this.searchPath,
    this.platform,
  });

  /// Maximum time for a spawned notification command to exit.
  final Duration timeout;

  /// Explicit executable search path; relative entries are never searched.
  final String? searchPath;

  /// Host override for isolated native-command tests; defaults to this process.
  final DesktopNotificationPlatform? platform;

  /// Sends a notification through the current platform integration.
  ///
  /// On native platforms returns `false` when native commands are unavailable
  /// or the command cannot be started or exits non-zero. In browsers returns
  /// `true` once a notification is shown and `false` when permission is denied,
  /// the API is unavailable, or the permission request times out.
  Future<bool> send(
    String title, {
    String body = '',
    String subtitle = '',
    String sound = '',
    String icon = '',
    bool silent = false,
  }) {
    if (timeout <= Duration.zero) return Future<bool>.value(false);
    return impl.sendDesktopNotification(
      this,
      title,
      body: body,
      subtitle: subtitle,
      sound: sound,
      icon: icon,
      silent: silent,
    );
  }
}

