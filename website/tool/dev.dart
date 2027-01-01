import 'dart:async';
import 'dart:io';

import 'package:watcher/watcher.dart';

import 'src/generate_native_demos.dart' as demos;

/// Prepare the first build, then keep Jaspr's inputs in sync with external files.
Future<void> main(List<String> args) async {
  demos.generate();
  Timer? debounce;
  final subscriptions = <StreamSubscription<WatchEvent>>[];
  for (final path in ['../docs', 'scripts', '../pkgs/artisanal/example', '../pkgs/artisanal_widgets/example']) {
    subscriptions.add(
      DirectoryWatcher(path).events.listen((event) {
        if (!event.path.endsWith('.md') && !event.path.endsWith('.dart') && !event.path.endsWith('examples.json')) {
          return;
        }
        debounce?.cancel();
        debounce = Timer(const Duration(milliseconds: 250), () {
          try {
            demos.generate(clean: false);
            // A prose-only change still needs the server to reload its pages.
            File('lib/main.server.dart').setLastModifiedSync(DateTime.now());
          } catch (error) {
            stderr.writeln(error);
          }
        });
      }),
    );
  }
  try {
    final server = await Process.start('jaspr', ['serve', ...args], mode: ProcessStartMode.inheritStdio);
    exitCode = await server.exitCode;
  } finally {
    debounce?.cancel();
    for (final subscription in subscriptions) {
      await subscription.cancel();
    }
  }
}
