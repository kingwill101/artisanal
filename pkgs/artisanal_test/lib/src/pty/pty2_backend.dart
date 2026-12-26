import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:pty2/pty2.dart' as pty2;

import 'pty_backend.dart';
import 'pty_spawn_request.dart';

/// [PtyBackend] adapter backed by `package:pty2`, the same native PTY
/// stack `artisanal_pty` uses for embedded terminals.
///
/// `Pty2Backend.spawn` can be passed directly to `PtyHarness` as its
/// backend factory:
///
/// ```dart
/// final harness = PtyHarness(backendFactory: Pty2Backend.spawn);
/// final session = await harness.spawn(
///   PtySpawnRequest(executable: 'dart', arguments: ['run', 'main.dart']),
/// );
/// ```
///
/// Fidelity notes: pty2 exposes decoded `String` output rather than raw
/// master-side bytes, so chunks are re-encoded as UTF-8 here. Byte-exact
/// protocols (invalid UTF-8, arbitrary binary) are preserved only up to
/// that decode/re-encode round trip; ordinary terminal text and ANSI
/// sequences pass through unchanged. Writes are decoded from UTF-8 the
/// same way. Terminal modes are left to the child application, matching
/// how interactive programs configure the PTY themselves.
///
/// Exit codes follow pty2: when the host process already reaped the
/// child (waitpid `ECHILD`, observed under `dart test` on Unix), pty2
/// reports -1 instead of the child's real exit code.
final class Pty2Backend implements PtyBackend {
  Pty2Backend._(this._pty);

  final pty2.PseudoTerminal _pty;
  final StreamController<Uint8List> _outputController =
      StreamController<Uint8List>();
  StreamSubscription<String>? _outputSubscription;
  bool _closed = false;

  /// Spawns [request] under a native PTY.
  ///
  /// The initial size is applied immediately after spawn because pty2
  /// has no size parameters at start time; a child that queries its
  /// size in its first instant may observe pty2's default size first.
  static Future<Pty2Backend> spawn(PtySpawnRequest request) async {
    final pty = pty2.PseudoTerminal.start(
      request.executable,
      request.arguments,
      workingDirectory: request.workingDirectory,
      environment: request.environment,
    );
    final backend = Pty2Backend._(pty).._listen();
    pty.resize(request.columns, request.rows);
    return backend;
  }

  void _listen() {
    _outputSubscription = _pty.out.listen(
      (chunk) {
        if (!_outputController.isClosed) {
          _outputController.add(Uint8List.fromList(utf8.encode(chunk)));
        }
      },
      onDone: () {
        if (!_outputController.isClosed) {
          unawaited(_outputController.close());
        }
      },
      onError: (Object error, StackTrace stackTrace) {
        if (!_outputController.isClosed) {
          _outputController.addError(error, stackTrace);
        }
      },
    );
  }

  @override
  Stream<Uint8List> get output => _outputController.stream;

  @override
  Future<int> get exitCode => _pty.exitCode;

  @override
  Future<void> write(Uint8List bytes) async {
    _pty.write(utf8.decode(bytes, allowMalformed: true));
  }

  @override
  Future<void> resize({required int columns, required int rows}) async {
    _pty.resize(columns, rows);
  }

  @override
  Future<void> kill() async {
    _pty.kill();
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _outputSubscription?.cancel();
    _outputSubscription = null;
    _pty.kill();
    if (!_outputController.isClosed) {
      await _outputController.close();
    }
  }
}
