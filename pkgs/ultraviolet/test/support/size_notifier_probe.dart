import 'dart:io';

import 'package:ultraviolet/src/uv/winch.dart';

/// Probe: double-start must not leak the first SIGWINCH watch, which
/// would pin the event loop after stop().
Future<void> main() async {
  final notifier = SizeNotifier();
  notifier.start();
  notifier.start();
  await notifier.stop();
  stderr.writeln('SIZE_NOTIFIER_DONE');
}
