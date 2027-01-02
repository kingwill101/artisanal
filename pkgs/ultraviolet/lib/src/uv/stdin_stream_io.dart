import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'terminal_windows_native.dart' show sharedWindowsInputStream;

/// Process-wide shared stdin stream.
///
/// On POSIX the actual `dart:io` stdin subscription lives in a worker
/// isolate spawned by this stream: the main isolate never listens to
/// `stdin` itself. That matters because a `stdin` subscription pins the
/// event loop even while paused, and a cancelled `stdin` subscription
/// poisons the stream ('Stream has already been listened to'), so the
/// old in-isolate wrapper could never restart after shutdown. A worker
/// isolate holding stdin does not pin main-isolate exit, and killing it
/// on shutdown leaves the fd free for a fresh worker, so
/// [shutdownSharedStdinStream] is fully restartable: the next
/// [sharedStdinStream] access spawns a new worker reading the same fd.
///
/// On Windows no second stdin isolate is spawned: the byte source is the
/// shared native CONIN$ reader ([sharedWindowsInputStream]), whose own
/// worker isolate already keeps the main isolate off the console input
/// handle. (That reader bypasses Dart's stdin so Ctrl+Z does not latch
/// the stream into EOF when ENABLE_VIRTUAL_TERMINAL_INPUT is active.)
/// Shutdown there only detaches this wrapper from the reader's broadcast
/// stream; closing the reader itself stays with
/// `shutdownInput` in terminal_io.dart, which Terminal.stop() calls.
final _SharedStdinStream _sharedStdin = _SharedStdinStream();

Stream<List<int>> get sharedStdinStream => _sharedStdin.stream;

bool get isSharedStdinStreamStarted => _sharedStdin.isStarted;

Future<void> shutdownSharedStdinStream() => _sharedStdin.shutdown();

/// Worker-isolate entry point. Must stay top-level: [Isolate.spawn]
/// requires a top-level (or static) entry function. Listens to `stdin`
/// in the worker and forwards each chunk to the main isolate; EOF is
/// reported as [_StdinDone] and errors as [_StdinError]. The worker
/// holds no ReceivePort, so it exits on its own once stdin is done.
void _stdinWorkerEntry(SendPort port) {
  stdin.listen(
    (chunk) => port.send(chunk),
    onError: (Object error, StackTrace stackTrace) {
      port.send(_StdinError('$error\n$stackTrace'));
    },
    onDone: () => port.send(const _StdinDone()),
    cancelOnError: false,
  );
}

final class _StdinDone {
  const _StdinDone();
}

final class _StdinError {
  const _StdinError(this.message);

  final String message;
}

/// Broadcast stdin fan-out that owns its byte source and can restart
/// after [shutdown]: shutting down kills the source (worker isolate on
/// POSIX, subscription on Windows), closes the broadcast controller,
/// and resets all state, so the next [stream] access starts fresh.
final class _SharedStdinStream {
  StreamController<List<int>>? _controller;
  Isolate? _isolate;
  ReceivePort? _receivePort;
  ReceivePort? _errorPort;
  StreamSubscription<dynamic>? _portSubscription;
  StreamSubscription<dynamic>? _errorSubscription;
  StreamSubscription<List<int>>? _windowsSubscription;
  bool _started = false;

  /// Bumped on every start/stop so messages (or a late spawn) from a
  /// previous generation are ignored instead of leaking into the new
  /// controller.
  int _generation = 0;

  bool get isStarted => _started;

  Stream<List<int>> get stream {
    _controller ??= StreamController<List<int>>.broadcast(
      onListen: _ensureStarted,
    );
    return _controller!.stream;
  }

  void _ensureStarted() {
    if (_started) return;
    final controller = _controller;
    if (controller == null || controller.isClosed) return;
    _started = true;
    final generation = ++_generation;
    if (Platform.isWindows) {
      _startWindows(generation, controller);
    } else {
      _startWorker(generation, controller);
    }
  }

  void _startWindows(int generation, StreamController<List<int>> controller) {
    try {
      _windowsSubscription = sharedWindowsInputStream.start().listen(
        controller.add,
        onError: controller.addError,
        onDone: () => _handleDone(generation),
        cancelOnError: false,
      );
    } catch (error, stackTrace) {
      _resetWorkerState(generation);
      controller.addError(error, stackTrace);
    }
  }

  void _startWorker(int generation, StreamController<List<int>> controller) {
    final port = ReceivePort();
    _receivePort = port;
    // Listen before spawning: the port queues chunks the worker sends
    // before the spawn future completes, and stdin bytes arriving
    // meanwhile stay buffered OS-side until the worker reads them.
    _portSubscription = port.listen((message) {
      if (generation != _generation) return;
      if (message is List<int>) {
        controller.add(message);
      } else if (message is _StdinError) {
        controller.addError(StateError(message.message));
      } else if (message is _StdinDone) {
        _handleDone(generation);
      }
    });
    unawaited(_spawnWorker(generation, controller, port.sendPort));
  }

  Future<void> _spawnWorker(
    int generation,
    StreamController<List<int>> controller,
    SendPort sendPort,
  ) async {
    final Isolate isolate;
    try {
      isolate = await Isolate.spawn<SendPort>(
        _stdinWorkerEntry,
        sendPort,
        errorsAreFatal: false,
      );
    } catch (error, stackTrace) {
      if (generation != _generation) return;
      // Reset so a later listen can retry spawning.
      _resetWorkerState(generation);
      controller.addError(error, stackTrace);
      return;
    }
    if (generation != _generation) {
      // Shutdown (or a restart) raced the spawn; kill the late worker
      // so it cannot keep reading stdin behind the new generation's back.
      isolate.kill(priority: Isolate.immediate);
      return;
    }
    _isolate = isolate;
    final errorPort = ReceivePort();
    _errorPort = errorPort;
    isolate.addErrorListener(errorPort.sendPort);
    _errorSubscription = errorPort.listen((message) {
      if (generation != _generation) return;
      if (message is List<dynamic> && message.isNotEmpty) {
        controller.addError(
          message[0],
          message.length > 1 && message[1] is StackTrace
              ? message[1] as StackTrace
              : null,
        );
      }
    });
  }

  /// EOF on the source: tear the worker down and close the broadcast
  /// controller so listeners see done. The next [stream] access creates
  /// a fresh controller (which will spawn a fresh worker that promptly
  /// reports EOF again if the fd is still at end).
  void _handleDone(int generation) {
    if (generation != _generation) return;
    _generation++;
    _started = false;
    _tearDownWorker();
    final controller = _controller;
    _controller = null;
    if (controller != null && !controller.isClosed) {
      unawaited(controller.close());
    }
  }

  /// Clears worker/port state without closing the broadcast controller
  /// (used after a start failure, where listeners stay attached and may
  /// retry).
  void _resetWorkerState(int generation) {
    if (generation != _generation) return;
    _generation++;
    _started = false;
    _tearDownWorker();
  }

  void _tearDownWorker() {
    _isolate = null;
    unawaited(_portSubscription?.cancel() ?? Future<void>.value());
    _portSubscription = null;
    _receivePort?.close();
    _receivePort = null;
    unawaited(_errorSubscription?.cancel() ?? Future<void>.value());
    _errorSubscription = null;
    _errorPort?.close();
    _errorPort = null;
    _windowsSubscription = null;
  }

  /// Kills the source and closes the broadcast stream. Fully
  /// restartable: the next [stream] access recreates the controller and
  /// spawns a fresh worker.
  Future<void> shutdown() async {
    // Capture this generation's resources up front: a restart during
    // the awaits below installs new ones, which must not be torn down
    // by this (now stale) shutdown.
    _generation++;
    _started = false;
    final isolate = _isolate;
    _isolate = null;
    isolate?.kill(priority: Isolate.immediate);
    final portSubscription = _portSubscription;
    _portSubscription = null;
    final receivePort = _receivePort;
    _receivePort = null;
    final errorSubscription = _errorSubscription;
    _errorSubscription = null;
    final errorPort = _errorPort;
    _errorPort = null;
    final windowsSubscription = _windowsSubscription;
    _windowsSubscription = null;
    final controller = _controller;
    _controller = null;
    await portSubscription?.cancel();
    receivePort?.close();
    await errorSubscription?.cancel();
    errorPort?.close();
    try {
      await windowsSubscription?.cancel();
    } catch (_) {}
    if (controller != null && !controller.isClosed) {
      try {
        await controller.close();
      } catch (_) {}
    }
  }
}
