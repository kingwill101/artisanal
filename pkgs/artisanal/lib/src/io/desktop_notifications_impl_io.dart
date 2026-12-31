import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as path;

import 'desktop_notifications.dart';

/// Native implementation of [DesktopNotifications.send].
Future<bool> sendDesktopNotification(
  DesktopNotifications config,
  String title, {
  required String body,
  required String subtitle,
  required String sound,
  required String icon,
  required bool silent,
}) {
  final host =
      config.platform ??
      (Platform.isMacOS
          ? DesktopNotificationPlatform.macOS
          : Platform.isLinux
          ? DesktopNotificationPlatform.linux
          : DesktopNotificationPlatform.unsupported);
  if (host == DesktopNotificationPlatform.macOS) {
    return _sendMacOS(
      config,
      title,
      body: body,
      subtitle: subtitle,
      sound: silent ? '' : sound,
    );
  }
  if (host == DesktopNotificationPlatform.linux) {
    return _sendLinux(
      config,
      title,
      body: body,
      icon: icon,
      silent: silent,
    );
  }
  return Future<bool>.value(false);
}

Future<bool> _sendMacOS(
  DesktopNotifications config,
  String title, {
  required String body,
  required String subtitle,
  required String sound,
}) async {
  final executable = await _findExecutable(config, 'osascript');
  if (executable == null) return false;
  final script = StringBuffer('on run argv\n')
    ..write(
      'display notification (item 2 of argv) with title (item 1 of argv)',
    );
  if (subtitle.isNotEmpty) {
    script.write(' subtitle (item 3 of argv)');
  }
  if (sound.isNotEmpty) {
    script.write(' sound name (item 4 of argv)');
  }
  script.write('\nend run');
  return _run(config, executable, [
    '-e',
    script.toString(),
    '--',
    title,
    body,
    subtitle,
    sound,
  ]);
}

Future<bool> _sendLinux(
  DesktopNotifications config,
  String title, {
  required String body,
  required String icon,
  required bool silent,
}) async {
  final notifySend = await _findExecutable(config, 'notify-send');
  if (notifySend != null) {
    final arguments = <String>[];
    if (icon.isNotEmpty) arguments.addAll(['--icon', icon]);
    if (silent) arguments.add('--hint=boolean:suppress-sound:true');
    arguments.add('--');
    arguments.add(title);
    if (body.isNotEmpty) arguments.add(body);
    return _run(config, notifySend, arguments);
  }

  if (silent) return false;
  final kdialog = await _findExecutable(config, 'kdialog');
  if (kdialog != null) {
    final message = body.isNotEmpty ? '$title: $body' : title;
    return _run(config, kdialog, [
      '--passivepopup=$message',
      '5',
      '--title=$title',
    ]);
  }

  return false;
}

Future<String?> _findExecutable(
  DesktopNotifications config,
  String executable,
) async {
  try {
    for (final directory
        in (config.searchPath ?? Platform.environment['PATH'] ?? '').split(
          ':',
        )) {
      if (!path.isAbsolute(directory)) continue;
      final candidate = path.join(directory, executable);
      final stat = await File(candidate).stat();
      if (stat.type == FileSystemEntityType.file && stat.mode & 0x49 != 0) {
        return candidate;
      }
    }
  } catch (_) {
    // Notifications are optional and must not disrupt the CLI.
  }
  return null;
}

Future<bool> _run(
  DesktopNotifications config,
  String executable,
  List<String> arguments,
) async {
  Process? process;
  StreamSubscription<List<int>>? output;
  StreamSubscription<List<int>>? errors;
  var exited = false;
  try {
    process = await Process.start(executable, arguments);
    output = process.stdout.listen((_) {}, onError: (Object _) {});
    errors = process.stderr.listen((_) {}, onError: (Object _) {});
    final code = await process.exitCode.timeout(config.timeout);
    exited = true;
    return code == 0;
  } catch (_) {
    return false;
  } finally {
    if (!exited) process?.kill(ProcessSignal.sigkill);
    await output?.cancel();
    await errors?.cancel();
  }
}
