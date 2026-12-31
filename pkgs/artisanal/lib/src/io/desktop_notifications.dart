import 'desktop_notifications_impl_io.dart'
    if (dart.library.js_interop) 'desktop_notifications_impl_stub.dart'
    as impl;

/// Native notification command family, including an explicitly unsupported host.
enum DesktopNotificationPlatform { linux, macOS, unsupported }

/// Platform integration for best-effort desktop notifications.
///
/// On platforms without native process support (browser/WebAssembly) every
/// send returns `false` immediately.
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

  /// Sends a notification through the current platform's native command.
  ///
  /// Returns `false` on platforms where native commands are unavailable and
  /// whenever the command cannot be started or exits non-zero.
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

