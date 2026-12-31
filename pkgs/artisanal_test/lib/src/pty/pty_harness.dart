import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:matcher/matcher.dart';
import 'package:ultraviolet/input.dart'
    show
        EventEncoder,
        Key,
        Mouse,
        MouseButton,
        MouseClickEvent,
        MouseReleaseEvent,
        MouseWheelEvent,
        tryParseKey;

import 'pty_backend.dart';
import 'pty_event.dart';
import 'pty_screen.dart';
import 'pty_spawn_request.dart';
import 'pty_trace.dart';

/// Creates PTY sessions using an injected backend implementation.
final class PtyHarness {
  /// Creates a harness backed by [backendFactory].
  const PtyHarness({required this.backendFactory});

  /// Factory responsible for creating the real or fake PTY process.
  final PtyBackendFactory backendFactory;

  /// Spawns and immediately attaches to a PTY session.
  Future<PtySession> spawn(PtySpawnRequest request) async {
    final backend = await backendFactory(request);
    return PtySession._attach(request: request, backend: backend);
  }
}

/// A live PTY interaction with byte capture and deterministic event ordering.
///
/// In addition to raw byte capture, each session feeds captured output into an
/// internal virtual screen driver, so [screen] and [waitForScreenText] expose
/// the current emulated screen rather than ANSI history.
final class PtySession {
  PtySession._({required this.request, required this._backend})
    : _screenDriver = PtyScreenDriver(
        columns: request.columns,
        rows: request.rows,
      );

  static PtySession _attach({
    required PtySpawnRequest request,
    required PtyBackend backend,
  }) {
    final session = PtySession._(request: request, backend: backend);
    // If the backend exit future fails before any caller awaits
    // waitForExit(), an unobserved completer error would be reported as
    // an uncaught asynchronous error. Install an internal observer up
    // front; later waitForExit() awaiters still receive the failure.
    session._exitCompleter.future.ignore();
    session._outputSubscription = backend.output.listen(
      session._handleOutput,
      onError: session._handleOutputError,
      onDone: session._handleOutputDone,
    );
    unawaited(session._watchExit());
    return session;
  }

  /// Spawn request used to create this session.
  final PtySpawnRequest request;

  final PtyBackend _backend;
  final PtyScreenDriver _screenDriver;
  final Stopwatch _clock = Stopwatch()..start();
  final List<int> _output = <int>[];
  final List<PtyEvent> _capturedEvents = <PtyEvent>[];
  final StreamController<PtyEvent> _eventController =
      StreamController<PtyEvent>.broadcast(sync: true);
  final StreamController<void> _stateController =
      StreamController<void>.broadcast(sync: true);
  final Completer<int> _exitCompleter = Completer<int>();

  late final StreamSubscription<Uint8List> _outputSubscription;
  final Set<Future<void>> _pendingOperations = <Future<void>>{};
  Future<PtyTrace>? _closeFuture;
  Object? _outputError;
  StackTrace? _outputErrorStack;
  bool _outputDone = false;
  bool _closing = false;
  bool _closed = false;

  /// Broadcast stream of newly captured events.
  ///
  /// Events emitted before a listener subscribes remain available through
  /// [trace] and [outputBytes].
  Stream<PtyEvent> get events => _eventController.stream;

  /// Whether the backend output stream has closed.
  bool get isOutputDone => _outputDone;

  /// Whether [close] has completed.
  bool get isClosed => _closed;

  /// Concatenated output received so far.
  Uint8List get outputBytes => Uint8List.fromList(_output);

  /// Convenience UTF-8 view of [outputBytes].
  String get outputText => utf8.decode(outputBytes, allowMalformed: true);

  /// Immutable trace snapshot of the session's current state.
  PtyTrace get trace => PtyTrace(request: request, events: _capturedEvents);

  /// Immutable snapshot of the current emulated terminal screen.
  ///
  /// Unlike [outputText], which is cumulative ANSI history, this reflects
  /// cursor movement, erases, scrolling, styles, and resizes applied so far. Taking a snapshot never mutates or couples to later output.
  PtyScreenSnapshot get screen => _screenDriver.snapshot();

  /// Plain text of the current screen, equivalent to `screen.text`.
  ///
  /// This is the current screen view; [outputText] remains the cumulative raw
  /// output history used by [waitForText] and [waitForOutput].
  String screenText() => screen.text;

  /// Returns the immutable cell at zero-based `(x, y)` on the current screen.
  PtyScreenCell cellAt(int x, int y) => screen.cellAt(x, y);

  /// Finds all occurrences of [text] on the current screen.
  List<PtyTextMatch> findText(String text) => screen.findText(text);

  /// Writes [bytes] and records them after the backend accepts the write.
  Future<void> sendBytes(List<int> bytes) => _trackOperation(_sendBytes(bytes));

  Future<void> _sendBytes(List<int> bytes) async {
    _ensureInteractive();
    final copy = Uint8List.fromList(bytes);
    await _backend.write(copy);
    _record(PtyInputEvent(elapsed: _clock.elapsed, bytes: copy));
  }

  /// Tracks an in-flight backend operation (including its event-recording
  /// continuation) so [close] can settle it before finalizing the trace.
  Future<void> _trackOperation(Future<void> operation) {
    _pendingOperations.add(operation);
    operation.then<void>((_) {}, onError: (_, _) {}).whenComplete(() {
      _pendingOperations.remove(operation);
    });
    return operation;
  }

  /// UTF-8 encodes [text], writes it, and records the exact encoded bytes.
  Future<void> sendText(String text) => sendBytes(utf8.encode(text));

  /// Writes the terminal bytes for [key] through [sendBytes].
  ///
  /// Encoding comes from ultraviolet's [EventEncoder.encodeKey], the inverse
  /// of its input decoder. The recorded trace event is identical to one
  /// produced by [sendBytes]: input bytes are the only stored representation.
  /// The helper does not negotiate terminal modes; see [EventEncoder] for the
  /// encoding table and mode assumptions.
  Future<void> press(Key key) => sendBytes(const EventEncoder().encodeKey(key));

  /// Parses [keystroke] with ultraviolet's `tryParseKey` (the same aliases and
  /// syntax as `Key.matchString`) and writes the encoded key through [press].
  ///
  /// Throws [ArgumentError] when the string is not a valid keystroke spec.
  Future<void> pressKeystroke(String keystroke) {
    final key = tryParseKey(keystroke);
    if (key == null) {
      throw ArgumentError.value(
        keystroke,
        'keystroke',
        'Expected a keystroke such as ctrl+c, shift+tab, enter, or f5.',
      );
    }
    return press(key);
  }

  /// Sends one SGR (1006) mouse button event at zero-based cell `(x, y)`.
  ///
  /// Coordinates match [cellAt] and [PtyScreenSnapshot.cellAt]; ultraviolet's
  /// [EventEncoder.encodeMouse] adds one to each axis for the SGR wire format.
  /// With `release: false` (default) the event is a press (`M`); with
  /// `release: true` it is a release (`m`) with the same UV mouse button. To
  /// send a full click, call this twice:
  ///
  /// ```dart
  /// await session.clickAt(4, 2);
  /// await session.clickAt(4, 2, release: true);
  /// ```
  ///
  /// The session does not enable mouse reporting. A live child only receives
  /// these events if it requested a mouse mode (for example `?1000`/`?1002`)
  /// and SGR coordinates (`?1006`); the bytes are written through [sendBytes]
  /// and recorded in traces like any other input.
  Future<void> clickAt(
    int x,
    int y, {
    int button = MouseButton.left,
    bool release = false,
  }) {
    final mouse = Mouse(x: x, y: y, button: button);
    final event = release ? MouseReleaseEvent(mouse) : MouseClickEvent(mouse);
    return sendBytes(const EventEncoder().encodeMouse(event));
  }

  /// Sends SGR (1006) wheel events at zero-based cell `(x, y)`.
  ///
  /// Positive [delta] scrolls up (`MouseButton.wheelUp`), negative scrolls
  /// down (`MouseButton.wheelDown`), and `delta.abs()`
  /// [EventEncoder.encodeMouse] events are emitted in one recorded write;
  /// zero throws [ArgumentError]. Coordinates and mouse-mode assumptions match
  /// [clickAt].
  Future<void> wheelAt(int x, int y, {int delta = 1}) {
    if (delta == 0) {
      throw ArgumentError.value(delta, 'delta', 'Must not be zero.');
    }
    final button = delta > 0 ? MouseButton.wheelUp : MouseButton.wheelDown;
    final bytes = <int>[];
    for (var i = 0; i < delta.abs(); i++) {
      bytes.addAll(
        const EventEncoder().encodeMouse(
          MouseWheelEvent(Mouse(x: x, y: y, button: button)),
        ),
      );
    }
    return sendBytes(bytes);
  }

  /// Resizes the PTY and records the successful size change.
  Future<void> resize({required int columns, required int rows}) =>
      _trackOperation(_resize(columns: columns, rows: rows));

  Future<void> _resize({required int columns, required int rows}) async {
    _ensureInteractive();
    _validateTerminalSize(columns: columns, rows: rows);
    await _backend.resize(columns: columns, rows: rows);
    _screenDriver.resize(columns: columns, rows: rows);
    _record(
      PtyResizeEvent(elapsed: _clock.elapsed, columns: columns, rows: rows),
    );
    if (!_stateController.isClosed) {
      _stateController.add(null);
    }
  }

  /// Waits until [pattern] appears in cumulative output.
  ///
  /// Matching is independent of backend stream chunk boundaries. The returned
  /// snapshot contains all output available at the moment the match is found.
  Future<PtyOutputMatch> waitForOutput(
    List<int> pattern, {
    Duration timeout = const Duration(seconds: 5),
  }) {
    _ensureReadable();
    if (pattern.isEmpty) {
      throw ArgumentError.value(pattern, 'pattern', 'Must not be empty.');
    }
    if (timeout <= Duration.zero) {
      throw ArgumentError.value(timeout, 'timeout', 'Must be positive.');
    }

    final needle = Uint8List.fromList(pattern);
    final completer = Completer<PtyOutputMatch>();
    StreamSubscription<void>? subscription;
    Timer? timer;

    void completeFromCurrentOutput() {
      if (completer.isCompleted) {
        return;
      }
      final outputError = _outputError;
      if (outputError != null) {
        completer.completeError(
          outputError,
          _outputErrorStack ?? StackTrace.current,
        );
        return;
      }

      final start = _indexOfBytes(_output, needle);
      if (start >= 0) {
        completer.complete(
          PtyOutputMatch(
            start: start,
            end: start + needle.length,
            output: _output,
          ),
        );
        return;
      }

      if (_outputDone) {
        completer.completeError(
          PtyOutputClosedException(
            pattern: needle,
            output: _output,
            screen: _screenDriver.snapshot(),
          ),
        );
      }
    }

    subscription = _stateController.stream.listen(
      (_) => completeFromCurrentOutput(),
      onError: (Object error, StackTrace stackTrace) {
        if (!completer.isCompleted) {
          completer.completeError(error, stackTrace);
        }
      },
      onDone: completeFromCurrentOutput,
    );

    // Subscribe first, then inspect the cumulative buffer so output cannot be
    // lost in the gap between an initial check and listener registration.
    completeFromCurrentOutput();

    if (!completer.isCompleted) {
      timer = Timer(timeout, () {
        if (!completer.isCompleted) {
          completer.completeError(
            PtyTimeoutException(
              operation: 'waiting for PTY output',
              timeout: timeout,
              output: outputBytes,
              screen: _screenDriver.snapshot(),
            ),
          );
        }
      });
    }

    return completer.future.whenComplete(() async {
      timer?.cancel();
      await subscription?.cancel();
    });
  }

  /// UTF-8 encodes [text] and waits for it in cumulative output.
  ///
  /// This is a historical raw-output wait: text that was printed and later
  /// erased or overwritten still matches. Use [waitForScreenText] to wait for
  /// the current emulated screen.
  Future<PtyOutputMatch> waitForText(
    String text, {
    Duration timeout = const Duration(seconds: 5),
  }) => waitForOutput(utf8.encode(text), timeout: timeout);

  /// Waits until [text] appears in the current emulated screen text.
  ///
  /// Unlike [waitForText] and [waitForOutput], this checks the current screen
  /// after every output and resize event; text that has been erased,
  /// overwritten, or scrolled away does not match. Matching is independent of
  /// backend stream chunk boundaries within the screen state, and the wait is
  /// race-safe: it subscribes before checking the initial screen.
  ///
  /// Returns the first match plus the immutable screen snapshot taken at match
  /// time. Throws [PtyOutputClosedException] if output closes before the text
  /// is on screen, or [PtyTimeoutException] with the current screen if the
  /// wall-clock [timeout] expires first.
  Future<PtyScreenMatch> waitForScreenText(
    String text, {
    Duration timeout = const Duration(seconds: 5),
  }) {
    _ensureReadable();
    if (text.isEmpty) {
      throw ArgumentError.value(text, 'text', 'Must not be empty.');
    }
    if (timeout <= Duration.zero) {
      throw ArgumentError.value(timeout, 'timeout', 'Must be positive.');
    }

    final completer = Completer<PtyScreenMatch>();
    StreamSubscription<void>? subscription;
    Timer? timer;

    void completeFromCurrentScreen() {
      if (completer.isCompleted) {
        return;
      }
      final outputError = _outputError;
      if (outputError != null) {
        completer.completeError(
          outputError,
          _outputErrorStack ?? StackTrace.current,
        );
        return;
      }

      final snapshot = _screenDriver.snapshot();
      final matches = snapshot.findText(text);
      if (matches.isNotEmpty) {
        completer.complete(
          PtyScreenMatch(match: matches.first, screen: snapshot),
        );
        return;
      }

      if (_outputDone) {
        completer.completeError(
          PtyOutputClosedException(
            pattern: utf8.encode(text),
            output: _output,
            screen: snapshot,
          ),
        );
      }
    }

    subscription = _stateController.stream.listen(
      (_) => completeFromCurrentScreen(),
      onError: (Object error, StackTrace stackTrace) {
        if (!completer.isCompleted) {
          completer.completeError(error, stackTrace);
        }
      },
      onDone: completeFromCurrentScreen,
    );

    // Subscribe first, then inspect the current screen so output cannot land
    // in the gap between the initial check and listener registration.
    completeFromCurrentScreen();

    if (!completer.isCompleted) {
      timer = Timer(timeout, () {
        if (!completer.isCompleted) {
          completer.completeError(
            PtyTimeoutException(
              operation: 'waiting for PTY screen text',
              timeout: timeout,
              output: _output,
              screen: _screenDriver.snapshot(),
            ),
          );
        }
      });
    }

    return completer.future.whenComplete(() async {
      timer?.cancel();
      await subscription?.cancel();
    });
  }

  /// Waits until the cell at zero-based `(x, y)` matches [matcher].
  ///
  /// [matcher] is applied to the [PtyScreenCell] at `(x, y)`, so use matchers
  /// such as [hasCell] (which also accepts individual style fields) or
  /// [hasStyle]. The wait checks the current screen after every output and
  /// resize event and is race-safe: it subscribes before checking the initial
  /// screen, following the same pattern as [waitForScreenText].
  ///
  /// Returns a [PtyCellMatch] with the matched cell and the immutable screen
  /// snapshot taken at match time. Throws [PtyOutputClosedException] if output
  /// closes before the cell matches, or [PtyTimeoutException] with the current
  /// screen and a cell-specific detail if the wall-clock [timeout] expires.
  Future<PtyCellMatch> waitForCell(
    int x,
    int y,
    Matcher matcher, {
    Duration timeout = const Duration(seconds: 5),
  }) {
    _ensureReadable();
    if (x < 0) {
      throw RangeError.range(x, 0, null, 'x');
    }
    if (y < 0) {
      throw RangeError.range(y, 0, null, 'y');
    }
    if (timeout <= Duration.zero) {
      throw ArgumentError.value(timeout, 'timeout', 'Must be positive.');
    }

    final completer = Completer<PtyCellMatch>();
    StreamSubscription<void>? subscription;
    Timer? timer;

    void completeFromCurrentScreen() {
      if (completer.isCompleted) {
        return;
      }
      final outputError = _outputError;
      if (outputError != null) {
        completer.completeError(
          outputError,
          _outputErrorStack ?? StackTrace.current,
        );
        return;
      }

      final snapshot = _screenDriver.snapshot();
      if (x < snapshot.columns && y < snapshot.rows) {
        final cell = snapshot.cellAt(x, y);
        if (matcher.matches(cell, <dynamic, dynamic>{})) {
          completer.complete(
            PtyCellMatch(x: x, y: y, cell: cell, screen: snapshot),
          );
          return;
        }
      }

      if (_outputDone) {
        completer.completeError(
          PtyOutputClosedException(
            pattern: const <int>[],
            output: _output,
            screen: snapshot,
            waitingFor: 'cell ($x, $y) matched the expected matcher',
          ),
        );
      }
    }

    subscription = _stateController.stream.listen(
      (_) => completeFromCurrentScreen(),
      onError: (Object error, StackTrace stackTrace) {
        if (!completer.isCompleted) {
          completer.completeError(error, stackTrace);
        }
      },
      onDone: completeFromCurrentScreen,
    );

    // Subscribe first, then inspect the current screen so output cannot land
    // in the gap between the initial check and listener registration.
    completeFromCurrentScreen();

    if (!completer.isCompleted) {
      timer = Timer(timeout, () {
        if (!completer.isCompleted) {
          final snapshot = _screenDriver.snapshot();
          completer.completeError(
            PtyTimeoutException(
              operation: 'waiting for PTY cell ($x, $y)',
              timeout: timeout,
              output: _output,
              screen: snapshot,
              detail: _describeCellWaitFailure(matcher, x, y, snapshot),
            ),
          );
        }
      });
    }

    return completer.future.whenComplete(() async {
      timer?.cancel();
      await subscription?.cancel();
    });
  }

  /// Waits for the child exit code.
  Future<int> waitForExit({Duration? timeout}) {
    final future = _exitCompleter.future;
    if (timeout == null) {
      return future;
    }
    if (timeout <= Duration.zero) {
      throw ArgumentError.value(timeout, 'timeout', 'Must be positive.');
    }
    return future.timeout(
      timeout,
      onTimeout: () => throw PtyTimeoutException(
        operation: 'waiting for PTY exit',
        timeout: timeout,
        output: outputBytes,
      ),
    );
  }

  /// Requests child termination without closing the session immediately.
  Future<void> kill() => _trackOperation(_kill());

  Future<void> _kill() async {
    _ensureInteractive();
    await _backend.kill();
  }

  /// Closes the backend and returns the final trace snapshot.
  ///
  /// When [terminate] is true, a best-effort termination request is sent before
  /// resources are closed. [exitGracePeriod] allows backends a brief interval
  /// to report the exit event after close begins.
  Future<PtyTrace> close({
    bool terminate = true,
    Duration exitGracePeriod = const Duration(milliseconds: 250),
  }) {
    if (exitGracePeriod < Duration.zero) {
      throw ArgumentError.value(
        exitGracePeriod,
        'exitGracePeriod',
        'Must not be negative.',
      );
    }
    return _closeFuture ??= _close(
      terminate: terminate,
      exitGracePeriod: exitGracePeriod,
    );
  }

  Future<PtyTrace> _close({
    required bool terminate,
    required Duration exitGracePeriod,
  }) async {
    _closing = true;
    Object? firstError;
    StackTrace? firstStackTrace;

    if (terminate && !_exitCompleter.isCompleted) {
      try {
        await _backend.kill();
      } catch (error, stackTrace) {
        firstError = error;
        firstStackTrace = stackTrace;
      }
    }

    try {
      await _backend.close();
    } catch (error, stackTrace) {
      firstError ??= error;
      firstStackTrace ??= stackTrace;
    }

    if (!_exitCompleter.isCompleted && exitGracePeriod > Duration.zero) {
      try {
        await _exitCompleter.future.timeout(exitGracePeriod);
      } on TimeoutException {
        // Some backends cannot report an exit code once forcibly closed. The
        // trace remains valid without an exit event.
      } catch (error, stackTrace) {
        firstError ??= error;
        firstStackTrace ??= stackTrace;
      }
    }

    await _outputSubscription.cancel();

    // Settle operations that passed _ensureInteractive() before closing
    // began but whose backend futures complete afterwards, so a
    // successful write/resize is never missing from the final trace.
    // Failures are captured like other cleanup errors.
    if (_pendingOperations.isNotEmpty) {
      try {
        await Future.wait(_pendingOperations.toList());
      } catch (error, stackTrace) {
        firstError ??= error;
        firstStackTrace ??= stackTrace;
      }
    }

    _outputDone = true;
    if (!_stateController.isClosed) {
      _stateController.add(null);
    }
    _clock.stop();
    _closed = true;
    // Do not await these closes: a paused public events/state listener
    // would otherwise deadlock session cleanup until it resumes or
    // cancels. Owned resources (backend, subscriptions, clock) above
    // are all awaited; only consumer-paced delivery is detached.
    unawaited(_stateController.close());
    unawaited(_eventController.close());

    if (firstError != null) {
      Error.throwWithStackTrace(firstError, firstStackTrace!);
    }
    return trace;
  }

  Future<void> _watchExit() async {
    try {
      final exitCode = await _backend.exitCode;
      if (_exitCompleter.isCompleted) {
        return;
      }
      _record(PtyExitEvent(elapsed: _clock.elapsed, exitCode: exitCode));
      _exitCompleter.complete(exitCode);
    } catch (error, stackTrace) {
      if (!_exitCompleter.isCompleted) {
        _exitCompleter.completeError(error, stackTrace);
      }
      if (!_eventController.isClosed) {
        _eventController.addError(error, stackTrace);
      }
    }
  }

  void _handleOutput(Uint8List bytes) {
    if (bytes.isEmpty) {
      return;
    }
    final copy = Uint8List.fromList(bytes);
    _output.addAll(copy);
    _screenDriver.feed(copy);
    _record(PtyOutputEvent(elapsed: _clock.elapsed, bytes: copy));
    if (!_stateController.isClosed) {
      _stateController.add(null);
    }
  }

  void _handleOutputError(Object error, StackTrace stackTrace) {
    _outputError = error;
    _outputErrorStack = stackTrace;
    if (!_eventController.isClosed) {
      _eventController.addError(error, stackTrace);
    }
    if (!_stateController.isClosed) {
      _stateController.addError(error, stackTrace);
    }
  }

  void _handleOutputDone() {
    _outputDone = true;
    if (!_stateController.isClosed) {
      _stateController.add(null);
    }
  }

  void _record(PtyEvent event) {
    _capturedEvents.add(event);
    if (!_eventController.isClosed) {
      _eventController.add(event);
    }
  }

  void _ensureInteractive() {
    if (_closing || _closed) {
      throw const PtySessionClosedException();
    }
  }

  void _ensureReadable() {
    if (_closed) {
      throw const PtySessionClosedException();
    }
  }
}

/// Location and output snapshot produced by [PtySession.waitForOutput].
final class PtyOutputMatch {
  /// Creates a match result and defensively copies [output].
  PtyOutputMatch({
    required this.start,
    required this.end,
    required List<int> output,
  }) : output = Uint8List.fromList(output);

  /// Inclusive byte offset at which the pattern begins.
  final int start;

  /// Exclusive byte offset immediately after the pattern.
  final int end;

  /// Cumulative output available when the match was found.
  final Uint8List output;
}

/// Thrown when an operation is attempted after session closure begins.
final class PtySessionClosedException implements Exception {
  /// Creates the exception.
  const PtySessionClosedException();

  @override
  String toString() => 'PtySessionClosedException: PTY session is closed.';
}

/// Thrown when output closes before the requested pattern appears.
final class PtyOutputClosedException implements Exception {
  /// Creates the exception and defensively copies diagnostic bytes.
  ///
  /// [waitingFor] optionally replaces the default base64 pattern phrase used
  /// for waits that are expressed as a screen predicate rather than bytes.
  PtyOutputClosedException({
    required List<int> pattern,
    required List<int> output,
    this.screen,
    this.waitingFor,
  }) : pattern = Uint8List.fromList(pattern),
       output = Uint8List.fromList(output);

  /// Pattern that was not observed.
  final Uint8List pattern;

  /// Output captured before the stream closed.
  final Uint8List output;

  /// Current emulated screen when the wait failed, if available.
  final PtyScreenSnapshot? screen;

  /// Optional predicate description used instead of the pattern phrase.
  final String? waitingFor;

  @override
  String toString() {
    final screen = this.screen;
    final screenNote = screen == null
        ? ''
        : '; current screen ${screen.columns}x${screen.rows}: '
              '${_excerptForError(screen.text)}';
    final awaited = waitingFor ?? 'pattern ${base64Encode(pattern)} appeared';
    return 'PtyOutputClosedException: output closed before $awaited; '
        'captured ${output.length} bytes$screenNote.';
  }
}

/// Thrown when a PTY wait exceeds its deadline.
final class PtyTimeoutException implements Exception {
  /// Creates a timeout exception and defensively copies diagnostic output.
  ///
  /// [detail] optionally adds wait-specific state (for example the expected
  /// matcher and actual cell) to [toString].
  PtyTimeoutException({
    required this.operation,
    required this.timeout,
    required List<int> output,
    this.screen,
    this.detail,
  }) : output = Uint8List.fromList(output);

  /// Human-readable operation that timed out.
  final String operation;

  /// Configured timeout.
  final Duration timeout;

  /// Output captured when the timeout fired.
  final Uint8List output;

  /// Current emulated screen when the wait failed, if available.
  final PtyScreenSnapshot? screen;

  /// Optional wait-specific failure details.
  final String? detail;

  @override
  String toString() {
    final screen = this.screen;
    final screenNote = screen == null
        ? ''
        : '; current screen ${screen.columns}x${screen.rows}: '
              '${_excerptForError(screen.text)}';
    final detailNote = detail == null ? '' : '; $detail';
    return 'PtyTimeoutException: timed out after $timeout while $operation; '
        'captured ${output.length} bytes$detailNote$screenNote.';
  }
}

int _indexOfBytes(List<int> haystack, Uint8List needle) {
  if (needle.length > haystack.length) {
    return -1;
  }
  final lastStart = haystack.length - needle.length;
  for (var start = 0; start <= lastStart; start++) {
    var matches = true;
    for (var index = 0; index < needle.length; index++) {
      if (haystack[start + index] != needle[index]) {
        matches = false;
        break;
      }
    }
    if (matches) {
      return start;
    }
  }
  return -1;
}

String _excerptForError(String text, {int maxLength = 160}) {
  final singleLine = text.replaceAll('\r', r'\r').replaceAll('\n', r'\n');
  if (singleLine.length <= maxLength) return '"$singleLine"';
  return '"${singleLine.substring(0, maxLength)}…"';
}

String _describeCellWaitFailure(
  Matcher matcher,
  int x,
  int y,
  PtyScreenSnapshot snapshot,
) {
  final expected = matcher.describe(StringDescription()).toString();
  if (x < 0 || y < 0 || x >= snapshot.columns || y >= snapshot.rows) {
    return 'cell ($x, $y) is outside ${snapshot.columns}x${snapshot.rows} '
        'screen; expected $expected';
  }
  final cell = snapshot.cellAt(x, y);
  return 'expected $expected; actual cell ($x, $y): '
      'char="${_escapeDiagnosticText(cell.char)}", width=${cell.width}, '
      'style=${cell.style}';
}

String _escapeDiagnosticText(String text) {
  final buffer = StringBuffer();
  for (final rune in text.runes) {
    if (rune == 0x1b) {
      buffer.write(r'\x1b');
    } else if (rune < 0x20 || rune == 0x7f) {
      buffer.write('\\x${rune.toRadixString(16).padLeft(2, '0')}');
    } else {
      buffer.writeCharCode(rune);
    }
  }
  return buffer.toString();
}

void _validateTerminalSize({required int columns, required int rows}) {
  if (columns <= 0) {
    throw RangeError.range(columns, 1, null, 'columns');
  }
  if (rows <= 0) {
    throw RangeError.range(rows, 1, null, 'rows');
  }
}
