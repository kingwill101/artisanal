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
/// master-side bytes, so chunks are re-encoded as UTF-8 here; ordinary
/// terminal text and ANSI sequences pass through unchanged. Writes go
/// through an incremental UTF-8 decoder, so a multibyte character split
/// across writes still arrives intact. Genuinely invalid UTF-8 (in
/// either direction) cannot be preserved through pty2's `String` API
/// and is replaced; byte-exact binary protocols need a byte-level
/// [PtyBackend] instead. Terminal modes are left to the child
/// application, matching how interactive programs configure the PTY
/// themselves.
///
/// Exit codes follow pty2: when the host process already reaped the
/// child (waitpid `ECHILD`, observed under `dart test` on Unix), pty2
/// reports -1 instead of the child's real exit code.
final class Pty2Backend implements PtyBackend {
  Pty2Backend._(this._pty);

  final pty2.PseudoTerminal _pty;
  final StreamController<Uint8List> _outputController =
      StreamController<Uint8List>();
  final StreamController<List<int>> _writeController =
      StreamController<List<int>>();
  StreamSubscription<String>? _outputSubscription;
  StreamSubscription<String>? _writeSubscription;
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
    // Incremental decoding buffers incomplete multibyte sequences
    // across writes instead of replacing them per chunk.
    _writeSubscription = _writeController.stream
        .transform(const Utf8Decoder(allowMalformed: true))
        .listen(_pty.write);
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
    if (_closed) throw StateError('Pty2Backend is closed.');
    _writeController.add(bytes);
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
    await _writeController.close();
    await _writeSubscription?.cancel();
    _writeSubscription = null;
    await _outputSubscription?.cancel();
    _outputSubscription = null;
    _pty.kill();
    // Do not await: this controller is single-subscription, so its
    // close future never completes when nobody subscribed to output
    // (a public spawn() caller may close without ever listening).
    if (!_outputController.isClosed) {
      unawaited(_outputController.close());
    }
  }
}
