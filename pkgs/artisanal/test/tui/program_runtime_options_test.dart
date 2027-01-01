// Stage 3A runtime routing tests: filter/interceptor chains, input modes,
// cancellation lifecycle, frame-tick demand gating and final-model return.

import 'dart:async';

import 'package:artisanal/runtime.dart'
    show
        BackendTerminal,
        Cmd,
        DegradationLevel,
        EmbeddedTerminalBackend,
        FrameTickModel,
        FrameTickMsg,
        KeyMsg,
        KeyType,
        Model,
        Msg,
        Program,
        ProgramCancelledError,
        ProgramConfig,
        ProgramHost,
        ProgramHostBinding,
        ProgramInterceptor,
        ProgramOption,
        ProgramOptions,
        createModel,
        runProgram,
        runProgramDebug,
        runProgramWithResult;
import 'package:artisanal/src/terminal/ansi.dart' show Ansi;
import 'package:artisanal/src/tui/renderer.dart' show TuiRenderer;
import 'package:artisanal/src/tui/terminal_native_frame.dart'
    show
        TerminalNativeCellDeltaFrame,
        TerminalNativeDeltaFrame,
        TerminalNativeFrame,
        TerminalNativeSpanDelta;
import 'package:test/test.dart';
import 'package:ultraviolet/rendering.dart' show RenderMetrics;

/// Baseline resolver options that keep tests fast and quiet: inline screen,
/// no startup probes, no signals/hot-reload and panic catching off so errors
/// surface from `run`.
List<ProgramOption> _baseOptions({bool catchPanics = false}) => [
  .inline(height: 3),

  .startupProbes(false),
  .signalHandlers(false),
  .hotReload(false),
  .catchPanics(catchPanics),
];

ProgramOptions _inlineLegacy() => const ProgramOptions(
  altScreen: false,

  startupProbes: false,
  signalHandlers: false,
  hotReload: false,
);

EmbeddedTerminalBackend _backend([StringBuffer? output]) =>
    EmbeddedTerminalBackend(
      output: output == null ? (_) {} : (String data) => output.write(data),
    );

final class _TagMsg extends Msg {
  const _TagMsg(this.tag);
  final String tag;
}

final class _DoneMsg extends Msg {
  const _DoneMsg();
}

final class _ReplaceTrigger extends Msg {
  const _ReplaceTrigger();
}

class _QuitModel implements Model {
  @override
  Cmd? init() => Cmd.quit();

  @override
  (Model, Cmd?) update(Msg msg) => (this, null);

  @override
  String view() => 'quit';
}

class _InitPanicModel implements Model {
  @override
  Cmd? init() => throw StateError('init panic');

  @override
  (Model, Cmd?) update(Msg msg) => (this, null);

  @override
  String view() => 'panic';
}

class _InitFlagModel implements Model {
  _InitFlagModel({required this.onInit});

  final void Function() onInit;

  @override
  Cmd? init() {
    onInit();
    return null;
  }

  @override
  (Model, Cmd?) update(Msg msg) => (this, null);

  @override
  String view() => 'flag';
}

class _HoldModel implements Model {
  _HoldModel({this.onFirstView, this.quitAfter});

  final void Function()? onFirstView;
  final Duration? quitAfter;
  final List<Msg> messages = [];
  int updates = 0;
  bool _notifiedView = false;

  @override
  Cmd? init() {
    final delay = quitAfter;
    if (delay == null) return null;
    return Cmd.perform<void>(
      () => Future<void>.delayed(delay),
      onSuccess: (_) => const _DoneMsg(),
    );
  }

  @override
  (Model, Cmd?) update(Msg msg) {
    updates++;
    messages.add(msg);
    if (msg is _DoneMsg) return (this, Cmd.quit());
    return (this, null);
  }

  @override
  String view() {
    if (!_notifiedView) {
      _notifiedView = true;
      onFirstView?.call();
    }
    return 'hold';
  }
}

class _KeyRecordingModel implements Model {
  _KeyRecordingModel({this.onFirstView, required this.quitOnKeyRune});

  final void Function()? onFirstView;
  final int quitOnKeyRune;
  final List<int> keyRunes = [];
  bool _notifiedView = false;

  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) {
    if (msg is KeyMsg) {
      keyRunes.addAll(msg.key.runes);
      if (msg.key.type == KeyType.runes &&
          msg.key.runes.contains(quitOnKeyRune)) {
        return (this, Cmd.quit());
      }
    }
    return (this, null);
  }

  @override
  String view() {
    if (!_notifiedView) {
      _notifiedView = true;
      onFirstView?.call();
    }
    return 'keys';
  }
}

class _TagRecordingModel implements Model {
  _TagRecordingModel({required this.initialMessages, required this.quitOnTag});

  final List<Msg> initialMessages;
  final String quitOnTag;
  final List<String> tags = [];
  final List<Msg> updates = [];

  @override
  Cmd? init() {
    if (initialMessages.isEmpty) return null;
    return Cmd.sequence([
      for (final msg in initialMessages)
        Cmd.perform<void>(
          () => Future<void>.delayed(const Duration(milliseconds: 8)),
          onSuccess: (_) => msg,
        ),
    ]);
  }

  @override
  (Model, Cmd?) update(Msg msg) {
    updates.add(msg);
    if (msg is _TagMsg) {
      tags.add(msg.tag);
      if (msg.tag == quitOnTag) return (this, Cmd.quit());
    }
    return (this, null);
  }

  @override
  String view() => 'tags=${tags.length}';
}

class _DemandTickModel implements Model, FrameTickModel {
  _DemandTickModel({
    required this.wantsFrameTicks,
    required this.quitOnFirstTick,
    this.quitAfter,
  });

  @override
  final bool wantsFrameTicks;
  final bool quitOnFirstTick;
  final Duration? quitAfter;
  int ticks = 0;

  @override
  Cmd? init() {
    final delay = quitAfter;
    if (delay == null) return null;
    return Cmd.perform<void>(
      () => Future<void>.delayed(delay),
      onSuccess: (_) => const _DoneMsg(),
    );
  }

  @override
  (Model, Cmd?) update(Msg msg) {
    if (msg is FrameTickMsg) {
      ticks++;
      if (quitOnFirstTick) return (this, Cmd.quit());
    } else if (msg is _DoneMsg) {
      return (this, Cmd.quit());
    }
    return (this, null);
  }

  @override
  String view() => 'ticks=$ticks';
}

class _PlainTickModel implements Model {
  _PlainTickModel({required this.quitOnFirstTick, this.quitAfter});

  final bool quitOnFirstTick;
  final Duration? quitAfter;
  int ticks = 0;

  @override
  Cmd? init() {
    final delay = quitAfter;
    if (delay == null) return null;
    return Cmd.perform<void>(
      () => Future<void>.delayed(delay),
      onSuccess: (_) => const _DoneMsg(),
    );
  }

  @override
  (Model, Cmd?) update(Msg msg) {
    if (msg is FrameTickMsg) {
      ticks++;
      if (quitOnFirstTick) return (this, Cmd.quit());
    } else if (msg is _DoneMsg) {
      return (this, Cmd.quit());
    }
    return (this, null);
  }

  @override
  String view() => 'plain ticks=$ticks';
}

class _ReplaceModel implements Model {
  const _ReplaceModel(this.stage);

  final int stage;

  @override
  Cmd? init() {
    if (stage != 0) return null;
    return Cmd.perform<void>(
      () => Future<void>.delayed(const Duration(milliseconds: 8)),
      onSuccess: (_) => const _ReplaceTrigger(),
    );
  }

  @override
  (Model, Cmd?) update(Msg msg) {
    if (msg is _ReplaceTrigger && stage == 0) {
      return (const _ReplaceModel(1), Cmd.quit());
    }
    return (this, null);
  }

  @override
  String view() => 'stage=$stage';
}

class _LoggingInterceptor extends ProgramInterceptor {
  _LoggingInterceptor(this.name, this.events, {this.transform, this.drop});

  final String name;
  final List<String> events;
  final Msg Function(Msg msg)? transform;
  final bool Function(Msg msg)? drop;
  bool _renderedLogged = false;

  @override
  void onStart(void Function(Msg msg) send) {
    events.add('$name:start');
  }

  @override
  Msg? onSend(Msg msg) {
    if (msg is _TagMsg) events.add('$name:send:${msg.tag}');
    if (drop?.call(msg) ?? false) {
      if (msg is _TagMsg) events.add('$name:drop:${msg.tag}');
      return null;
    }
    final transformed = transform?.call(msg) ?? msg;
    if (transformed is _TagMsg &&
        transformed.tag != (msg is _TagMsg ? msg.tag : null)) {
      events.add('$name:transform:${transformed.tag}');
    }
    return transformed;
  }

  @override
  void onProcessed(Msg msg, Duration elapsed) {
    if (msg is _TagMsg) events.add('$name:processed:${msg.tag}');
  }

  @override
  void onRendered({
    required int renderGeneration,
    required Object view,
    required DegradationLevel degradationLevel,
    required Duration renderDuration,
    int? width,
    int? height,
    TerminalNativeFrame? nativeFrame,
    TerminalNativeDeltaFrame? nativeDelta,
    TerminalNativeCellDeltaFrame? nativeCellDelta,
    List<TerminalNativeSpanDelta>? nativeSpanDelta,
  }) {
    if (!_renderedLogged) {
      _renderedLogged = true;
      events.add('$name:rendered');
    }
  }

  @override
  void onStop() {
    events.add('$name:stop');
  }
}

final class _RecordingRenderer implements TuiRenderer {
  int renders = 0;
  int disposals = 0;

  @override
  void render(Object view) => renders++;

  @override
  void clear() {}

  @override
  void dispose() => disposals++;

  @override
  Future<void> flush() async {}

  @override
  void initialize() {}

  @override
  void invalidate() {}

  @override
  RenderMetrics? get metrics => null;
}

void main() {
  group('launch options routing', () {
    test(
      'passing non-empty options and legacyOptions throws ArgumentError',
      () async {
        final model = _QuitModel();
        final legacy = _inlineLegacy();
        expect(
          () => Program<_QuitModel>(
            model,
            options: [.inline()],
            legacyOptions: legacy,
          ),
          throwsA(isA<ArgumentError>()),
        );
        await expectLater(
          runProgram<_QuitModel>(
            model,
            options: [.inline()],
            legacyOptions: legacy,
          ),
          throwsA(isA<ArgumentError>()),
        );
        await expectLater(
          runProgramWithResult<_QuitModel>(
            model,
            options: [.inline()],
            legacyOptions: legacy,
          ),
          throwsA(isA<ArgumentError>()),
        );
        await expectLater(
          runProgramDebug<_QuitModel>(
            model,
            options: [.inline()],
            legacyOptions: legacy,
          ),
          throwsA(isA<ArgumentError>()),
        );
      },
    );

    test('pre-resolved config launches and rejects options together', () async {
      final config = ProgramConfig.resolve(options: _baseOptions());
      final model = _QuitModel();
      final result = await runProgram<_QuitModel>(
        model,
        config: config,
        host: ProgramHost.backend(_backend()),
      ).timeout(const Duration(seconds: 5));
      expect(identical(result, model), isTrue);

      expect(
        () => Program<_QuitModel>(
          _QuitModel(),
          options: [.inline()],
          config: config,
        ),
        throwsA(isA<ArgumentError>()),
      );
    });

    test(
      'empty options list with legacyOptions launches legacy path',
      () async {
        final backend = _backend();
        final model = _QuitModel();
        final result = await runProgram<_QuitModel>(
          model,
          options: const [],
          legacyOptions: _inlineLegacy(),
          host: ProgramHost.backend(backend),
        ).timeout(const Duration(seconds: 5));
        expect(identical(result, model), isTrue);
      },
    );

    test('host defaults apply to resolver list launches', () async {
      final output = StringBuffer();
      final backend = _backend(output);
      ProgramConfig? seen;
      final host = ProgramHost.custom((options) {
        seen = options;
        return ProgramHostBinding(terminal: BackendTerminal(backend));
      }, defaults: [.title('from-host'), .fps(24)]);
      await runProgram<_QuitModel>(
        _QuitModel(),
        options: [..._baseOptions(), .fps(45)],
        host: host,
      ).timeout(const Duration(seconds: 5));
      expect(seen, isNotNull);
      expect(seen!.fps, 45);
      expect(output.toString(), contains(Ansi.setTitle('from-host')));
    });

    test(
      'runProgramDebug forces catchPanics: false after list resolution',
      () async {
        await expectLater(
          runProgramDebug<_InitPanicModel>(
            _InitPanicModel(),
            options: [..._baseOptions(), .catchPanics(true)],
            host: ProgramHost.backend(_backend()),
          ),
          throwsA(isA<StateError>()),
        );
      },
    );

    test('binding is lazy, sees the same snapshot and closes once after failed startup', () async {
      final renderer = _RecordingRenderer();
      final config = ProgramConfig.resolve(options: _baseOptions());
      var binds = 0;
      var closes = 0;
      ProgramConfig? seen;
      final program = Program(
        _InitPanicModel(),
        config: config,
        host: ProgramHost.custom((resolved) {
          binds++;
          seen = resolved;
          return ProgramHostBinding(
            terminal: BackendTerminal(_backend()),
            renderer: renderer,
            onClose: () async {
              await Future<void>.delayed(Duration.zero);
              closes++;
            },
          );
        }),
      );
      expect(binds, 0);
      await expectLater(program.run(), throwsStateError);
      expect(seen, same(config));
      expect(binds, 1);
      expect(renderer.disposals, 1);
      expect(closes, 1);
    });

    test('borrowed terminal and renderer survive two runs', () async {
      final renderer = _RecordingRenderer();
      final terminal = BackendTerminal(_backend());
      addTearDown(terminal.dispose);
      final host = ProgramHost.terminal(
        terminal,
        renderer: renderer,
        ownsTerminal: false,
        ownsRenderer: false,
      );
      for (var i = 0; i < 2; i++) {
        await runProgram(_QuitModel(), options: _baseOptions(), host: host);
        expect(terminal.isRawMode, isFalse);
        expect(renderer.disposals, 0);
      }
      expect(renderer.renders, greaterThanOrEqualTo(2));
    });

    test('runProgramDebug accepts a custom renderer', () async {
      final renderer = _RecordingRenderer();
      await runProgramDebug<_QuitModel>(
        _QuitModel(),
        options: _baseOptions(),
        host: ProgramHost.backend(_backend()),
        renderer: renderer,
      ).timeout(const Duration(seconds: 5));
      expect(renderer.renders, greaterThan(0));
    });
  });

  group('filter chains', () {
    test('two filters transform messages in declaration order', () async {
      Msg? appendA(Model model, Msg msg) =>
          msg is _TagMsg ? _TagMsg('${msg.tag}-a') : msg;
      Msg? appendB(Model model, Msg msg) =>
          msg is _TagMsg ? _TagMsg('${msg.tag}-b') : msg;
      final model = _TagRecordingModel(
        initialMessages: const [_TagMsg('x')],
        quitOnTag: 'x-a-b',
      );
      await runProgram<_TagRecordingModel>(
        model,
        options: [..._baseOptions(), .filter(appendA), .filter(appendB)],
        host: ProgramHost.backend(_backend()),
      ).timeout(const Duration(seconds: 5));
      expect(model.tags, ['x-a-b']);
    });

    test(
      'null-dropping filter stops the chain and never reaches update',
      () async {
        final filterCalls = <String>[];
        Msg? appendA(Model model, Msg msg) {
          if (msg is! _TagMsg) return msg;
          filterCalls.add('a:${msg.tag}');
          return _TagMsg('${msg.tag}-a');
        }

        Msg? dropDropA(Model model, Msg msg) {
          if (msg is! _TagMsg) return msg;
          filterCalls.add('b:${msg.tag}');
          if (msg.tag == 'drop-a') return null;
          return _TagMsg('${msg.tag}-b');
        }

        Msg? observeC(Model model, Msg msg) {
          if (msg is _TagMsg) filterCalls.add('c:${msg.tag}');
          return msg;
        }

        final model = _TagRecordingModel(
          initialMessages: const [_TagMsg('drop'), _TagMsg('keep')],
          quitOnTag: 'keep-a-b',
        );
        await runProgram<_TagRecordingModel>(
          model,
          options: [
            ..._baseOptions(),
            .filter(appendA),
            .filter(dropDropA),
            .filter(observeC),
          ],
          host: ProgramHost.backend(_backend()),
        ).timeout(const Duration(seconds: 5));
        expect(model.tags, ['keep-a-b']);
        expect(model.updates.whereType<_TagMsg>().map((msg) => msg.tag), [
          'keep-a-b',
        ]);
        expect(filterCalls, [
          'a:drop',
          'b:drop-a',
          'a:keep',
          'b:keep-a',
          'c:keep-a-b',
        ]);
      },
    );
  });

  group('interceptor chains', () {
    test('onSend chains in declaration order and stops on null', () async {
      final events = <String>[];
      final a = _LoggingInterceptor(
        'a',
        events,
        transform: (msg) =>
            msg is _TagMsg && msg.tag == 'x' ? const _TagMsg('x-a') : msg,
      );
      final b = _LoggingInterceptor(
        'b',
        events,
        drop: (msg) => msg is _TagMsg && msg.tag == 'x-a',
      );
      final c = _LoggingInterceptor('c', events);
      final model = _TagRecordingModel(
        initialMessages: const [_TagMsg('x'), _TagMsg('keep')],
        quitOnTag: 'keep',
      );
      await runProgram<_TagRecordingModel>(
        model,
        options: [
          ..._baseOptions(),
          .intercept(a),
          .intercept(b),
          .intercept(c),
        ],
        host: ProgramHost.backend(_backend()),
      ).timeout(const Duration(seconds: 5));
      expect(model.tags, ['keep']);
      expect(events, isNot(contains('c:send:x-a')));
      expect(events, isNot(contains('a:processed:x')));
      expect(events, isNot(contains('b:processed:x-a')));
      expect(
        events.indexOf('a:send:x'),
        lessThan(events.indexOf('b:send:x-a')),
      );
      expect(
        events.indexOf('b:send:x-a'),
        lessThan(events.indexOf('b:drop:x-a')),
      );
      expect(
        events.indexOf('b:drop:x-a'),
        lessThan(events.indexOf('a:send:keep')),
      );
      expect(
        events.indexOf('a:send:keep'),
        lessThan(events.indexOf('b:send:keep')),
      );
      expect(
        events.indexOf('b:send:keep'),
        lessThan(events.indexOf('c:send:keep')),
      );
    });

    test('lifecycle observers are notified in declaration order', () async {
      final events = <String>[];
      final a = _LoggingInterceptor('a', events);
      final b = _LoggingInterceptor('b', events);
      final model = _TagRecordingModel(
        initialMessages: const [_TagMsg('m')],
        quitOnTag: 'm',
      );
      await runProgram<_TagRecordingModel>(
        model,
        options: [..._baseOptions(), .intercept(a), .intercept(b)],
        host: ProgramHost.backend(_backend()),
      ).timeout(const Duration(seconds: 5));
      expect(events.where((e) => e.endsWith(':start')).toList(), [
        'a:start',
        'b:start',
      ]);
      expect(events.where((e) => e.endsWith(':rendered')).toList(), [
        'a:rendered',
        'b:rendered',
      ]);
      expect(events.where((e) => e == 'a:send:m' || e == 'b:send:m').toList(), [
        'a:send:m',
        'b:send:m',
      ]);
      expect(events.where((e) => e.endsWith(':processed:m')).toList(), [
        'a:processed:m',
        'b:processed:m',
      ]);
      expect(events.where((e) => e.endsWith(':stop')).toList(), [
        'a:stop',
        'b:stop',
      ]);
    });
  });

  group('cancellation lifecycle', () {
    test(
      'cancelOn factory is invoked once per run and cancels the run',
      () async {
        final firstView = Completer<void>();
        final cancel = Completer<void>();
        var calls = 0;
        Future<void> factory() {
          calls++;
          return cancel.future;
        }

        final model = _HoldModel(
          onFirstView: () {
            if (!firstView.isCompleted) firstView.complete();
          },
        );
        final program = Program<_HoldModel>(
          model,
          options: [..._baseOptions(catchPanics: true), .cancelOn(factory)],
          host: ProgramHost.backend(_backend()),
        );
        expect(calls, 0);
        final run = program.run();
        await firstView.future.timeout(const Duration(seconds: 5));
        expect(calls, 1);
        cancel.complete();
        await expectLater(run, throwsA(isA<ProgramCancelledError>()));
        expect(calls, 1);
      },
    );

    test('timeout cancels the run with ProgramCancelledError', () async {
      final run = runProgram<_HoldModel>(
        _HoldModel(),
        options: [
          ..._baseOptions(),
          .timeout(const Duration(milliseconds: 30)),
        ],
        host: ProgramHost.backend(_backend()),
      );
      await expectLater(run, throwsA(isA<ProgramCancelledError>()));
    });

    test(
      'each cancellation factory runs once and first completion wins',
      () async {
        final firstView = Completer<void>();
        final first = Completer<void>();
        final second = Completer<void>();
        var firstCalls = 0;
        var secondCalls = 0;
        Future<void> firstFactory() {
          firstCalls++;
          return first.future;
        }

        Future<void> secondFactory() {
          secondCalls++;
          return second.future;
        }

        final model = _HoldModel(
          onFirstView: () {
            if (!firstView.isCompleted) firstView.complete();
          },
        );
        final run = runProgram<_HoldModel>(
          model,
          options: [
            ..._baseOptions(),
            .cancelOn(firstFactory),
            .cancelOn(secondFactory),
          ],
          host: ProgramHost.backend(_backend()),
        );
        await firstView.future.timeout(const Duration(seconds: 5));
        expect(firstCalls, 1);
        expect(secondCalls, 1);
        first.complete();
        await expectLater(run, throwsA(isA<ProgramCancelledError>()));
        // A late completion after shutdown is detached and ignored.
        second.complete();
        await Future<void>.delayed(Duration.zero);
        expect(firstCalls, 1);
        expect(secondCalls, 1);
      },
    );

    test('sync-throwing cancellation factory follows catchPanics', () async {
      var initCalled = false;
      await runProgram<_InitFlagModel>(
        _InitFlagModel(
          onInit: () {
            initCalled = true;
          },
        ),
        options: [
          ..._baseOptions(catchPanics: true),
          .cancelOn(() => throw StateError('factory boom')),
        ],
        host: ProgramHost.backend(_backend()),
      ).timeout(const Duration(seconds: 5));
      expect(initCalled, isFalse);

      await expectLater(
        runProgram<_InitFlagModel>(
          _InitFlagModel(onInit: () {}),
          options: [
            ..._baseOptions(catchPanics: false),
            .cancelOn(() => throw StateError('factory boom')),
          ],
          host: ProgramHost.backend(_backend()),
        ),
        throwsA(isA<StateError>()),
      );
    });

    test('async cancellation factory error follows catchPanics', () async {
      Future<void> failing() async => throw StateError('async boom');
      await expectLater(
        runProgram<_HoldModel>(
          _HoldModel(),
          options: [..._baseOptions(catchPanics: false), .cancelOn(failing)],
          host: ProgramHost.backend(_backend()),
        ),
        throwsA(isA<StateError>()),
      );

      await runProgram<_InitFlagModel>(
        _InitFlagModel(onInit: () {}),
        options: [..._baseOptions(catchPanics: true), .cancelOn(failing)],
        host: ProgramHost.backend(_backend()),
      ).timeout(const Duration(seconds: 5));
    });
  });

  group('input modes', () {
    test('noInput never subscribes to input or runs startup probes', () async {
      final output = StringBuffer();
      final backend = _backend(output);
      final controller = StreamController<List<int>>();
      addTearDown(() {
        unawaited(controller.close());
      });
      final firstView = Completer<void>();
      final model = _HoldModel(
        onFirstView: () {
          if (!firstView.isCompleted) firstView.complete();
        },
        quitAfter: const Duration(milliseconds: 120),
      );
      final run = runProgram<_HoldModel>(
        model,
        options: [
          .inline(height: 3),

          .startupProbes(true),
          .signalHandlers(false),
          .hotReload(false),
          .catchPanics(false),
          .input(controller.stream),
          .noInput(),
        ],
        host: ProgramHost.backend(backend),
      );
      await firstView.future.timeout(const Duration(seconds: 5));
      final updatesBefore = model.updates;
      backend.addInput([0x61]);
      controller.add([0x62]);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(model.updates, updatesBefore);
      expect(model.messages.whereType<KeyMsg>(), isEmpty);
      final rendered = output.toString();
      expect(rendered, isNot(contains(Ansi.requestBackgroundColor)));
      expect(rendered, isNot(contains(Ansi.requestColorScheme)));
      expect(rendered, isNot(contains(Ansi.requestPrimaryDeviceAttributes)));
      expect(rendered, isNot(contains(Ansi.requestSecondaryDeviceAttributes)));
      expect(rendered, isNot(contains(Ansi.requestKittyKeyboard)));
      await run.timeout(const Duration(seconds: 5));
    });

    test('input(stream) subscribes to the custom stream', () async {
      final controller = StreamController<List<int>>();
      addTearDown(() {
        unawaited(controller.close());
      });
      final firstView = Completer<void>();
      final model = _KeyRecordingModel(
        onFirstView: () {
          if (!firstView.isCompleted) firstView.complete();
        },
        quitOnKeyRune: 0x71,
      );
      final run = runProgram<_KeyRecordingModel>(
        model,
        options: [..._baseOptions(), .input(controller.stream)],
        host: ProgramHost.backend(_backend()),
      );
      await firstView.future.timeout(const Duration(seconds: 5));
      controller.add([0x71]);
      await run.timeout(const Duration(seconds: 5));
      expect(model.keyRunes, [0x71]);
    });

    test('terminalInput clears an earlier input(stream) override', () async {
      final controller = StreamController<List<int>>();
      addTearDown(() {
        unawaited(controller.close());
      });
      final backend = _backend();
      final firstView = Completer<void>();
      final model = _KeyRecordingModel(
        onFirstView: () {
          if (!firstView.isCompleted) firstView.complete();
        },
        quitOnKeyRune: 0x71,
      );
      final run = runProgram<_KeyRecordingModel>(
        model,
        options: [
          ..._baseOptions(),
          .input(controller.stream),
          .terminalInput(),
        ],
        host: ProgramHost.backend(backend),
      );
      await firstView.future.timeout(const Duration(seconds: 5));
      controller.add([0x61]);
      backend.addInput([0x71]);
      await run.timeout(const Duration(seconds: 5));
      expect(model.keyRunes, [0x71]);
    });
  });

  group('frame tick demand gate', () {
    test('FrameTickModel wanting ticks gets them', () async {
      final model = _DemandTickModel(
        wantsFrameTicks: true,
        quitOnFirstTick: true,
      );
      await runProgram<_DemandTickModel>(
        model,
        options: [..._baseOptions(), .fps(120)],
        host: ProgramHost.backend(_backend()),
      ).timeout(const Duration(seconds: 5));
      expect(model.ticks, greaterThanOrEqualTo(1));
    });

    test('FrameTickModel refusing ticks gets none', () async {
      final model = _DemandTickModel(
        wantsFrameTicks: false,
        quitOnFirstTick: false,
        quitAfter: const Duration(milliseconds: 80),
      );
      await runProgram<_DemandTickModel>(
        model,
        options: [..._baseOptions(), .fps(120)],
        host: ProgramHost.backend(_backend()),
      ).timeout(const Duration(seconds: 5));
      expect(model.ticks, 0);
    });

    test(
      'plain models receive no automatic ticks even with explicit fps',
      () async {
        final disabled = _PlainTickModel(
          quitOnFirstTick: false,
          quitAfter: const Duration(milliseconds: 80),
        );
        await runProgram<_PlainTickModel>(
          disabled,
          options: [..._baseOptions(), .fps(120)],
          host: ProgramHost.backend(_backend()),
        ).timeout(const Duration(seconds: 5));
        expect(disabled.ticks, 0);
      },
    );

    test('createModel(wantsFrameTicks: true) gets ticks', () async {
      var ticks = 0;
      final model = createModel<int>(
        initialState: () => 0,
        wantsFrameTicks: true,
        update: (count, msg) {
          if (msg is FrameTickMsg) {
            ticks++;
            return (count + 1, Cmd.quit());
          }
          return (count, null);
        },
        view: (count) => 'count=$count',
      );
      await runProgram<Model>(
        model,
        options: [..._baseOptions(), .fps(120)],
        host: ProgramHost.backend(_backend()),
      ).timeout(const Duration(seconds: 5));
      expect(ticks, greaterThanOrEqualTo(1));
    });
  });

  group('final model return', () {
    test('runProgram returns the replacement model', () async {
      final result = await runProgram<_ReplaceModel>(
        const _ReplaceModel(0),
        options: _baseOptions(),
        host: ProgramHost.backend(_backend()),
      ).timeout(const Duration(seconds: 5));
      expect(result, isA<_ReplaceModel>());
      expect(result.stage, 1);
    });

    test(
      'runProgramWithResult aliases runProgram final-model return',
      () async {
        final result = await runProgramWithResult<_ReplaceModel>(
          const _ReplaceModel(0),
          options: _baseOptions(),
          host: ProgramHost.backend(_backend()),
        ).timeout(const Duration(seconds: 5));
        expect(result, isA<_ReplaceModel>());
        expect(result.stage, 1);
      },
    );

    test(
      'runProgram falls back to the initial model when none was captured',
      () async {
        final model = _QuitModel();
        final result = await runProgram<_QuitModel>(
          model,
          options: _baseOptions(),
          host: ProgramHost.backend(_backend()),
        ).timeout(const Duration(seconds: 5));
        expect(identical(result, model), isTrue);
      },
    );
  });
}
