import 'package:ultraviolet/terminal.dart' as uv;

/// Shared broadcast input stream wrapper.
///
/// The single implementation lives in ultraviolet
/// (`SharedInputStream` there); this library re-exports it so artisanal's
/// public names keep working while both packages share one process-wide
/// stdin subscription. Dart's `stdin` is a single-subscription stream,
/// so two wrappers over it cannot both listen: delegating is what lets a
/// UV `Terminal` and an artisanal session coexist in one process.
///
/// Important: By design, the underlying source subscription stays alive once
/// started. This enables re-listening within the same process, but it can also
/// keep the Dart event loop alive on real TTYs. Call [shutdownSharedStdinStream]
/// when the process should be allowed to exit cleanly.
typedef SharedInputStream = uv.SharedInputStream;

/// Shared broadcast stream for stdin to allow multiple listeners and restarts.
Stream<List<int>> get sharedStdinStream => uv.sharedStdinStream;

/// Returns true if the shared stdin stream has started listening to stdin.
bool get isSharedStdinStreamStarted => uv.isSharedStdinStreamStarted;

/// Shuts down the shared stdin stream so the process can exit cleanly.
///
/// This cancels the underlying subscription to stdin. After this is called,
/// [sharedStdinStream] should not be used again within the same process:
/// dart:io stdin cannot be re-listened to, and a paused subscription
/// still pins the event loop.
Future<void> shutdownSharedStdinStream() => uv.shutdownSharedStdinStream();
