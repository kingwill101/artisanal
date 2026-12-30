import 'dart:async';
import 'dart:convert';

import 'package:artisanal_editor/src/debug/editor_debug_service.dart';
import 'package:test/test.dart';

/// Encodes one framed DAP message.
List<int> frame(Map<String, Object?> message) {
  final body = utf8.encode(jsonEncode(message));
  return [...ascii.encode('Content-Length: ${body.length}\r\n\r\n'), ...body];
}

/// Minimal fake debug adapter speaking framed JSON over the given
/// stream/sink pair.
final class _FakeAdapter {
  _FakeAdapter(Stream<List<int>> input, StreamSink<List<int>> output)
    : _output = output {
    _subscription = input.listen(_onBytes);
  }

  final StreamSink<List<int>> _output;
  StreamSubscription<List<int>>? _subscription;
  List<int> _buffer = [];
  final requests = <Map<String, Object?>>[];

  Future<void> close() async {
    await _subscription?.cancel();
  }

  void _onBytes(List<int> chunk) {
    _buffer.addAll(chunk);
    while (true) {
      var headerEnd = -1;
      for (var i = 0; i + 3 < _buffer.length; i++) {
        if (_buffer[i] == 13 &&
            _buffer[i + 1] == 10 &&
            _buffer[i + 2] == 13 &&
            _buffer[i + 3] == 10) {
          headerEnd = i;
          break;
        }
      }
      if (headerEnd < 0) return;
      final header = ascii.decode(_buffer.sublist(0, headerEnd));
      final length = int.parse(
        header.split(':').last.trim(),
      );
      final bodyStart = headerEnd + 4;
      if (_buffer.length < bodyStart + length) return;
      final body = _buffer.sublist(bodyStart, bodyStart + length);
      _buffer = _buffer.sublist(bodyStart + length);
      final message = jsonDecode(utf8.decode(body)) as Map<String, Object?>;
      requests.add(message);
      _respond(message);
    }
  }

  void _respond(Map<String, Object?> request) {
    final seq = request['seq'] as int;
    final command = request['command'] as String;
    final Map<String, Object?> body = switch (command) {
      'initialize' => {
        'supportsRestartRequest': true,
        'exceptionBreakpointFilters': [
          {'filter': 'All', 'label': 'All Exceptions'},
          {'filter': 'Unhandled', 'label': 'Uncaught Exceptions'},
        ],
      },
      'threads' => {
        'threads': [
          {'id': 7, 'name': 'main'},
        ],
      },
      'stackTrace' => {
        'stackFrames': [
          {
            'id': 11,
            'name': 'main',
            'source': {'path': '/tmp/main.dart'},
            'line': 4,
            'column': 3,
          },
        ],
      },
      'scopes' => {
        'scopes': [
          {'name': 'Locals', 'variablesReference': 5},
        ],
      },
      'variables' => {
        'variables': [
          {'name': 'x', 'value': '41', 'variablesReference': 0},
        ],
      },
      'evaluate' => {'result': '42', 'variablesReference': 0},
      'setBreakpoints' => {
        'breakpoints': [
          {'verified': true, 'line': 4},
        ],
      },
      _ => {},
    };
    if (command == 'restart') {
      _output.add(
        frame({
          'seq': 901,
          'type': 'event',
          'event': 'initialized',
          'body': {},
        }),
      );
    }
    if (command == 'launch') {
      // Like the Dart adapter, do not answer launch promptly;
      // emit initialized instead.
      _output.add(
        frame({
          'seq': 900,
          'type': 'event',
          'event': 'initialized',
          'body': {},
        }),
      );
      return;
    }
    _output.add(
      frame({
        'seq': seq + 100,
        'type': 'response',
        'request_seq': seq,
        'command': command,
        'success': true,
        'body': body,
      }),
    );
  }

  void sendEvent(String name, Map<String, Object?> body) {
    _output.add(
      frame({'seq': 950, 'type': 'event', 'event': name, 'body': body}),
    );
  }
}

void main() {
  group('EditorDebugService', () {
    late _FakeAdapter adapter;
    late EditorDebugService service;

    setUp(() {
      final toAdapter = StreamController<List<int>>();
      final fromAdapter = StreamController<List<int>>();
      adapter = _FakeAdapter(toAdapter.stream, fromAdapter.sink);
      service = EditorDebugService.fromChannel(
        fromAdapter.stream,
        toAdapter.sink,
        () async {
          await toAdapter.close();
          await fromAdapter.close();
        },
      );
    });

    tearDown(() async {
      await service.dispose();
      await adapter.close();
    });

    test('initialize, launch, breakpoints and stopped flow', () async {
      await service.initialize();
      final initialized = service.waitForInitialized();
      service.launch(program: '/tmp/main.dart', cwd: '/tmp').ignore();
      await initialized;

      final launch = adapter.requests.firstWhere(
        (r) => r['command'] == 'launch',
      );
      final launchArgs = launch['arguments'] as Map<String, Object?>;
      expect(launchArgs['program'], '/tmp/main.dart');
      expect(launchArgs['stopOnEntry'], isFalse);

      await service.setBreakpoints('/tmp/main.dart', [4]);
      final bpRequest = adapter.requests.firstWhere(
        (r) => r['command'] == 'setBreakpoints',
      );
      final bpArgs = bpRequest['arguments'] as Map<String, Object?>;
      expect((bpArgs['source'] as Map)['path'], '/tmp/main.dart');
      expect(bpArgs['lines'], [4]);

      await service.configurationDone();

      final stoppedFuture = service.events.firstWhere(
        (e) => e.kind == DebugEventKind.stopped,
      );
      adapter.sendEvent('stopped', {
        'reason': 'breakpoint',
        'threadId': 7,
        'allThreadsStopped': true,
      });
      final stopped = await stoppedFuture;
      expect(stopped.threadId, 7);
      expect(stopped.reason, 'breakpoint');
    });

    test('threads, stack trace, scopes and variables parse', () async {
      final threads = await service.threads();
      expect(threads.single.id, 7);
      expect(threads.single.name, 'main');

      final frames = await service.stackTrace(7);
      expect(frames.single.name, 'main');
      expect(frames.single.sourcePath, '/tmp/main.dart');
      expect(frames.single.line, 4);
      expect(frames.single.column, 3);

      final scopes = await service.scopes(frames.single.id);
      expect(scopes.single.name, 'Locals');
      expect(scopes.single.variablesReference, 5);

      final variables = await service.variables(5);
      expect(variables.single.name, 'x');
      expect(variables.single.value, '41');
    });

    test('conditional breakpoints and evaluate are sent', () async {
      await service.setBreakpoints(
        '/tmp/main.dart',
        [4],
        conditions: {4: 'x > 10'},
        logMessages: {4: 'x is {x}'},
      );
      final bpRequest = adapter.requests.firstWhere(
        (r) => r['command'] == 'setBreakpoints',
      );
      final bpArgs = bpRequest['arguments'] as Map<String, Object?>;
      final bp = (bpArgs['breakpoints'] as List).single as Map;
      expect(bp['line'], 4);
      expect(bp['condition'], 'x > 10');
      expect(bp['logMessage'], 'x is {x}');

      expect(await service.evaluate('x + 1', 11), '42');
      final evalRequest = adapter.requests.firstWhere(
        (r) => r['command'] == 'evaluate',
      );
      final evalArgs = evalRequest['arguments'] as Map<String, Object?>;
      expect(evalArgs['expression'], 'x + 1');
      expect(evalArgs['frameId'], 11);
      expect(evalArgs['context'], 'watch');
    });

    test('variables paging sends start and count', () async {
      await service.variables(5, start: 25, count: 25);
      final request = adapter.requests.lastWhere(
        (r) => r['command'] == 'variables',
      );
      final args = request['arguments'] as Map<String, Object?>;
      expect(args['variablesReference'], 5);
      expect(args['start'], 25);
      expect(args['count'], 25);
    });

    test('exception breakpoint filters parse and send', () async {
      await service.initialize();
      expect(service.exceptionBreakpointFilters, ['All', 'Unhandled']);

      await service.setExceptionBreakpoints(['All']);
      final request = adapter.requests.lastWhere(
        (r) => r['command'] == 'setExceptionBreakpoints',
      );
      final args = request['arguments'] as Map<String, Object?>;
      expect(args['filters'], ['All']);
    });

    test('restart sends stored launch arguments and re-initializes', () async {
      await service.initialize();
      expect(service.supportsRestartRequest, isTrue);

      service.launch(program: '/tmp/main.dart', cwd: '/tmp').ignore();
      await service.waitForInitialized();

      await service.restart();
      await service.waitForInitialized();

      final restartRequest = adapter.requests.lastWhere(
        (r) => r['command'] == 'restart',
      );
      // DAP RestartArguments wraps the launch configuration.
      final wrapper = restartRequest['arguments'] as Map<String, Object?>;
      final args = wrapper['arguments'] as Map<String, Object?>;
      expect(args['program'], '/tmp/main.dart');
      expect(args['cwd'], '/tmp');
    });

    test('filterOptions serialize filterId and data', () async {
      await service.setExceptionBreakpoints(
        ['All'],
        filterOptions: const [
          DebugExceptionFilterOption(
            filterId: 'Unhandled',
            data: {'negate': true},
          ),
          DebugExceptionFilterOption(filterId: 'All'),
        ],
      );
      final request = adapter.requests.lastWhere(
        (r) => r['command'] == 'setExceptionBreakpoints',
      );
      final args = request['arguments'] as Map<String, Object?>;
      expect(args['filters'], ['All']);
      final options = args['filterOptions'] as List;
      expect(options, hasLength(2));
      expect((options[0] as Map)['filterId'], 'Unhandled');
      expect((options[0] as Map)['data'], {'negate': true});
      expect((options[1] as Map).containsKey('data'), isFalse);
    });

    test('failed responses complete with an error', () async {
      final future = service.threads();
      // Dispose while the request is in flight: pending requests
      // must fail rather than hang.
      final assertion = expectLater(future, throwsStateError);
      await service.dispose();
      await assertion;
    });
  });
}
