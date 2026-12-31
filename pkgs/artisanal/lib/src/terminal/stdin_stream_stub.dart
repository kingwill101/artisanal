/// Stub for `stdin_stream.dart` when `dart:io` is not available.
library;

import 'dart:async';

/// Empty shared stdin stream on web/WASM (there is no process stdin).
Stream<List<int>> get sharedStdinStream => const Stream<List<int>>.empty();

/// False on web/WASM; nothing was started.
bool get isSharedStdinStreamStarted => false;

/// No-op shutdown matching the native `Future<void>` contract.
Future<void> shutdownSharedStdinStream() async {}
