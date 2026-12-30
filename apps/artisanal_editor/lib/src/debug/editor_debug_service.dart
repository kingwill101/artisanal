import 'dart:async';
import 'dart:convert';
import 'dart:io';


/// Kinds of DAP session events surfaced to the editor.
enum DebugEventKind {
  initialized,
  stopped,
  continued,
  terminated,
  exited,
  output,
  thread,
  breakpoint,
}

/// One event from the debug adapter, with its raw DAP body retained
/// for fields the typed accessors don't cover.
final class DebugSessionEvent {
  const DebugSessionEvent({
    required this.kind,
    this.threadId,
    this.reason,
    this.output,
    this.exitCode,
    this.body = const {},
  });

  final DebugEventKind kind;
  final int? threadId;
  final String? reason;
  final String? output;
  final int? exitCode;
  final Map<String, Object?> body;
}

final class DebugThread {
  const DebugThread({required this.id, required this.name});

  final int id;
  final String name;
}

final class DebugStackFrame {
  const DebugStackFrame({
    required this.id,
    required this.name,
    this.sourcePath,
    this.line,
    this.column,
  });

  final int id;
  final String name;
  final String? sourcePath;
  final int? line;
  final int? column;
}

final class DebugScope {
  const DebugScope({required this.name, required this.variablesReference});

  final String name;
  final int variablesReference;
}

/// One `setExceptionBreakpoints` filter option
/// (`ExceptionFilterOptions` in DAP).
final class DebugExceptionFilterOption {
  const DebugExceptionFilterOption({required this.filterId, this.data});

  final String filterId;
  final Object? data;
}

final class DebugVariable {
  const DebugVariable({
    required this.name,
    required this.value,
    this.variablesReference = 0,
  });

  final String name;
  final String value;
  final int variablesReference;
}

/// Minimal Debug Adapter Protocol client over a framed stdio channel
/// (the default transport spawns `dart debug_adapter`).
///
/// Requests are correlated by sequence number; events are broadcast
/// on [events]. Parsing tolerates malformed frames by skipping them.
final class EditorDebugService {
  EditorDebugService.fromChannel(
    Stream<List<int>> input,
    StreamSink<List<int>> output,
    Future<void> Function() close, {
    this._exitCode,
  }) : _output = output,
       _close = close {
    _subscription = input.listen(_onBytes, onError: (Object _) {});
  }

  /// Spawns [command] with [args] (default: the Dart SDK's bundled
  /// debug adapter) and connects a client to its stdio.
  static Future<EditorDebugService> start({
    String command = 'dart',
    List<String> args = const ['debug_adapter'],
    DebugProcessStarter? startProcess,
  }) async {
    final process =
        await (startProcess?.call() ?? Process.start(command, args));
    return EditorDebugService.fromChannel(
      process.stdout,
      process.stdin,
      () async {
        try {
          await process.stdin.close();
        } catch (_) {
          // Already closed.
        }
        process.kill();
      },
      exitCode: () => process.exitCode,
    );
  }

  final StreamSink<List<int>> _output;
  final Future<void> Function() _close;
  final Future<int> Function()? _exitCode;
  final _events = StreamController<DebugSessionEvent>.broadcast();
  final Map<int, Completer<Map<String, Object?>>> _pending = {};
  StreamSubscription<List<int>>? _subscription;
  List<int> _buffer = [];
  int _nextSeq = 0;
  bool _disposed = false;

  /// Session events (stopped, continued, output, …).
  Stream<DebugSessionEvent> get events => _events.stream;

  Future<int>? get processExitCode => _exitCode?.call();

  final List<String> _exceptionBreakpointFilters = [];

  /// Exception breakpoint filter ids advertised by the adapter
  /// during `initialize` (e.g. `All`, `Unhandled` for Dart).
  List<String> get exceptionBreakpointFilters =>
      List.unmodifiable(_exceptionBreakpointFilters);

  Future<Map<String, Object?>> initialize({String adapterId = 'dart'}) async {
    final body = await _request('initialize', {
      'adapterID': adapterId,
      'pathFormat': 'path',
      'linesStartAt1': true,
      'columnsStartAt1': true,
      'supportsVariableType': false,
      'supportTerminateDebuggee': true,
    });
    _exceptionBreakpointFilters
      ..clear()
      ..addAll([
        for (final filter in _listOfMaps(body['exceptionBreakpointFilters']))
          if (filter['filter'] is String) filter['filter'] as String,
      ]);
    _supportsRestartRequest = body['supportsRestartRequest'] == true;
    return body;
  }

  bool _supportsRestartRequest = false;

  /// Whether the adapter advertised `supportsRestartRequest`
  /// during `initialize`.
  bool get supportsRestartRequest => _supportsRestartRequest;

  /// Enables the given exception breakpoint filters (empty = none).
  Future<void> setExceptionBreakpoints(
    List<String> filters, {
    List<DebugExceptionFilterOption> filterOptions = const [],
  }) => _request('setExceptionBreakpoints', {
    'filters': filters,
    'filterOptions': [
      for (final option in filterOptions)
        {
          'filterId': option.filterId,
          if (option.data != null) 'data': option.data,
        },
    ],
  });

  /// Restarts the debuggee with the original launch arguments.
  /// Per the DAP spec the restart arguments wrap the launch
  /// configuration: `{'arguments': {...launch args...}}`.
  ///
  /// Resets the initialized-event tracker first, then waits up to
  /// [initializedGrace] for the adapter to re-emit `initialized`.
  /// Some adapters (e.g. CodeLLDB) relaunch without re-emitting
  /// it; after the grace period the tracker is settled anyway so
  /// [waitForInitialized] returns instead of hanging. Callers
  /// should re-send breakpoints and `configurationDone` after
  /// this completes, as for a fresh launch.
  Future<void> restart({
    Duration initializedGrace = const Duration(seconds: 2),
  }) async {
    _initializedCompleter = Completer<void>();
    await _request('restart', {
      'arguments': _launchArguments ?? const <String, Object?>{},
    });
    try {
      await _initializedCompleter.future.timeout(initializedGrace);
    } on TimeoutException {
      if (!_initializedCompleter.isCompleted) {
        _initializedCompleter.complete();
      }
    }
  }

  /// Sends `launch`. The Dart adapter answers the launch request
  /// lazily, so callers should not await its response before
  /// sending breakpoints/`configurationDone` — they await the
  /// `initialized` event instead (see [waitForInitialized]).
  Map<String, Object?>? _launchArguments;

  Future<void> launch({
    required String program,
    required String cwd,
    bool stopOnEntry = false,
    Map<String, Object?> extraArguments = const {},
  }) {
    final arguments = <String, Object?>{
      'name': 'Artisanal Debug',
      'type': 'dart',
      'request': 'launch',
      'program': program,
      'cwd': cwd,
      'console': 'debugConsole',
      'stopOnEntry': stopOnEntry,
      'debugSdkLibraries': false,
      'external': false,
      // Adapter-specific overrides (e.g. `type`/`console` for
      // non-Dart adapters) win over the Dart-oriented defaults.
      ...extraArguments,
    };
    _launchArguments = arguments;
    return _request('launch', arguments);
  }

  Completer<void> _initializedCompleter = Completer<void>();

  /// Waits for the adapter's `initialized` event. The Dart adapter
  /// emits it immediately after `initialize` (before `launch`), so
  /// a late broadcast subscription would miss it forever — the
  /// service tracks it with a completer (reset by [restart]).
  Future<void> waitForInitialized({
    Duration timeout = const Duration(seconds: 30),
  }) async {
    await _initializedCompleter.future.timeout(timeout);
  }

  Future<void> setBreakpoints(
    String path,
    Iterable<int> lines, {
    Map<int, String> conditions = const {},
    Map<int, String> logMessages = const {},
  }) async {
    final sorted = lines.toList()..sort();
    await _request('setBreakpoints', {
      'source': {'name': path.split('/').last, 'path': path},
      'breakpoints': [
        for (final line in sorted)
          {
            'line': line,
            if (conditions[line] != null) 'condition': conditions[line],
            if (logMessages[line] != null) 'logMessage': logMessages[line],
          },
      ],
      'lines': sorted,
    });
  }

  /// Evaluates [expression] in [frameId]'s context (`watch` by
  /// default) and returns the result string.
  Future<String> evaluate(String expression, int? frameId) async {
    final body = await _request('evaluate', {
      'expression': expression,
      'frameId': ?frameId,
      'context': 'watch',
    });
    return _stringOf(body['result']);
  }

  Future<void> configurationDone() async {
    await _request('configurationDone');
  }

  Future<List<DebugThread>> threads() async {
    final body = await _request('threads');
    final threads = _listOfMaps(body['threads']);
    return [
      for (final thread in threads)
        DebugThread(
          id: _intOf(thread['id']),
          name: _stringOf(thread['name']),
        ),
    ];
  }

  Future<List<DebugStackFrame>> stackTrace(int threadId) async {
    final body = await _request('stackTrace', {
      'threadId': threadId,
      'startFrame': 0,
      'levels': 20,
    });
    return [
      for (final frame in _listOfMaps(body['stackFrames']))
        DebugStackFrame(
          id: _intOf(frame['id']),
          name: _stringOf(frame['name']),
          sourcePath: (_mapOf(frame['source']))['path'] as String?,
          line: (_intOrNull(frame['line'])),
          column: (_intOrNull(frame['column'])),
        ),
    ];
  }

  Future<List<DebugScope>> scopes(int frameId) async {
    final body = await _request('scopes', {'frameId': frameId});
    return [
      for (final scope in _listOfMaps(body['scopes']))
        DebugScope(
          name: _stringOf(scope['name']),
          variablesReference: _intOf(scope['variablesReference']),
        ),
    ];
  }

  Future<List<DebugVariable>> variables(
    int variablesReference, {
    int start = 0,
    int? count,
  }) async {
    final body = await _request('variables', {
      'variablesReference': variablesReference,
      'start': start,
      'count': ?count,
    });
    return [
      for (final variable in _listOfMaps(body['variables']))
        DebugVariable(
          name: _stringOf(variable['name']),
          value: _stringOf(variable['value']),
          variablesReference: _intOf(variable['variablesReference']),
        ),
    ];
  }

  Future<void> continueThread(int threadId) =>
      _request('continue', {'threadId': threadId});

  Future<void> stepOver(int threadId) =>
      _request('next', {'threadId': threadId, 'granularity': 'step'});

  Future<void> stepIn(int threadId) =>
      _request('stepIn', {'threadId': threadId, 'granularity': 'step'});

  Future<void> stepOut(int threadId) =>
      _request('stepOut', {'threadId': threadId});

  Future<void> pause(int threadId) =>
      _request('pause', {'threadId': threadId});

  Future<void> disconnect() async {
    try {
      await _request('disconnect', {'terminateDebuggee': true});
    } catch (_) {
      // Adapter may already be gone; disposal continues regardless.
    }
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _subscription?.cancel();
    for (final completer in _pending.values) {
      if (!completer.isCompleted) {
        completer.completeError(StateError('Debug adapter disposed.'));
      }
    }
    _pending.clear();
    await _close();
    if (!_events.isClosed) await _events.close();
  }

  Future<Map<String, Object?>> _request(
    String command, [
    Map<String, Object?>? arguments,
  ]) {
    final seq = ++_nextSeq;
    final completer = Completer<Map<String, Object?>>();
    _pending[seq] = completer;
    final message = <String, Object?>{
      'seq': seq,
      'type': 'request',
      'command': command,
      'arguments': ?arguments,
    };
    final bytes = utf8.encode(jsonEncode(message));
    _output.add([
      ...ascii.encode('Content-Length: ${bytes.length}\r\n\r\n'),
      ...bytes,
    ]);
    return completer.future;
  }

  void _onBytes(List<int> chunk) {
    _buffer.addAll(chunk);
    while (true) {
      final headerEnd = _findHeaderEnd(_buffer);
      if (headerEnd < 0) return;
      final header = ascii.decode(
        _buffer.sublist(0, headerEnd),
        allowInvalid: true,
      );
      var length = 0;
      for (final line in header.split('\r\n')) {
        final colon = line.indexOf(':');
        if (colon > 0 &&
            line.substring(0, colon).trim().toLowerCase() ==
                'content-length') {
          length = int.tryParse(line.substring(colon + 1).trim()) ?? 0;
        }
      }
      final bodyStart = headerEnd + 4;
      if (_buffer.length < bodyStart + length) return;
      final body = _buffer.sublist(bodyStart, bodyStart + length);
      _buffer = _buffer.sublist(bodyStart + length);
      _handleMessage(body);
    }
  }

  static int _findHeaderEnd(List<int> bytes) {
    for (var i = 0; i + 3 < bytes.length; i++) {
      if (bytes[i] == 13 &&
          bytes[i + 1] == 10 &&
          bytes[i + 2] == 13 &&
          bytes[i + 3] == 10) {
        return i;
      }
    }
    return -1;
  }

  void _handleMessage(List<int> body) {
    Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(body));
    } catch (_) {
      return;
    }
    if (decoded is! Map<String, Object?>) return;
    final type = decoded['type'];
    if (type == 'response') {
      final seq = decoded['request_seq'];
      final completer = seq is int ? _pending.remove(seq) : null;
      if (completer == null || completer.isCompleted) return;
      if (decoded['success'] == true) {
        completer.complete(_mapOf(decoded['body']));
      } else {
        completer.completeError(
          StateError(
            'DAP ${decoded['command']} failed: ${decoded['message'] ?? 'unknown error'}',
          ),
        );
      }
      return;
    }
    if (type == 'event') {
      final event = _eventFromBody(decoded);
      if (event?.kind == DebugEventKind.initialized &&
          !_initializedCompleter.isCompleted) {
        _initializedCompleter.complete();
      }
      if (event != null && !_events.isClosed) _events.add(event);
    }
  }

  static DebugSessionEvent? _eventFromBody(Map<String, Object?> message) {
    final body = _mapOf(message['body']);
    final threadId = _intOrNull(body['threadId']);
    return switch (message['event']) {
      'initialized' => DebugSessionEvent(
        kind: DebugEventKind.initialized,
        body: body,
      ),
      'stopped' => DebugSessionEvent(
        kind: DebugEventKind.stopped,
        threadId: threadId,
        reason: _stringOrNull(body['reason']),
        body: body,
      ),
      'continued' => DebugSessionEvent(
        kind: DebugEventKind.continued,
        threadId: threadId,
        body: body,
      ),
      'terminated' => DebugSessionEvent(
        kind: DebugEventKind.terminated,
        body: body,
      ),
      'exited' => DebugSessionEvent(
        kind: DebugEventKind.exited,
        threadId: threadId,
        exitCode: _intOrNull(body['exitCode']),
        body: body,
      ),
      'output' => DebugSessionEvent(
        kind: DebugEventKind.output,
        output: _stringOrNull(body['output']),
        body: body,
      ),
      'thread' => DebugSessionEvent(
        kind: DebugEventKind.thread,
        threadId: threadId,
        reason: _stringOrNull(body['reason']),
        body: body,
      ),
      'breakpoint' => DebugSessionEvent(
        kind: DebugEventKind.breakpoint,
        body: body,
      ),
      _ => null,
    };
  }

  static Map<String, Object?> _mapOf(Object? value) =>
      value is Map<String, Object?>
      ? value
      : value is Map
      ? value.map((key, element) => MapEntry('$key', element))
      : {};

  static List<Map<String, Object?>> _listOfMaps(Object? value) => [
    if (value is List)
      for (final item in value)
        if (item is Map) _mapOf(item),
  ];

  static int _intOf(Object? value) => value is int ? value : 0;

  static int? _intOrNull(Object? value) => value is int ? value : null;

  static String _stringOf(Object? value) => value is String ? value : '';

  static String? _stringOrNull(Object? value) =>
      value is String ? value : null;
}

/// Starts the debug adapter process: `command` with `args`.
typedef DebugProcessStarter = Future<Process> Function();
