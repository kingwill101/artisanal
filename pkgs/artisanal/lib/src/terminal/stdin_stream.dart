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
/// On native platforms the underlying source subscription stays alive once
/// started, in a worker isolate owned by ultraviolet's shared stream, so
/// it does not pin main-isolate exit. Call [shutdownSharedStdinStream]
/// when a session ends; unlike the generic [SharedInputStream] wrapper,
/// the shared singleton is restartable afterwards (next access spawns a
/// fresh worker), so sequential sessions in one process work.
typedef SharedInputStream = uv.SharedInputStream;

/// Shared broadcast stream for stdin to allow multiple listeners and restarts.
Stream<List<int>> get sharedStdinStream => uv.sharedStdinStream;

/// Returns true if the shared stdin stream has started listening to stdin.
bool get isSharedStdinStreamStarted => uv.isSharedStdinStreamStarted;

/// Shuts down the shared stdin stream so the process can exit cleanly.
///
/// On POSIX this kills ultraviolet's stdin worker isolate (the main
/// isolate never listens to dart:io stdin itself, so nothing is poisoned)
/// and closes the broadcast stream. The shared singleton is restartable:
/// the next [sharedStdinStream] access spawns a fresh worker. On Windows
/// it detaches from the shared CONIN$ reader's broadcast stream.
Future<void> shutdownSharedStdinStream() => uv.shutdownSharedStdinStream();
