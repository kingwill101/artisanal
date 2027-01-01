// Characterization tests for the v1 program-options baseline.
//
// Stage 4 supersedes the legacy host rewrites and raw altScreen leak.
// Keep all other baseline assertions until their migration is explicit.
// Run on the VM:
//   dart test pkgs/artisanal/test/tui/program_options_characterization_test.dart
// The browser-translation test is skipped there because `BrowserRunOptions`
// lives in a library that imports `dart:js_interop`; run the same file under
// Chrome to execute it:
//   dart test -p chrome pkgs/artisanal/test/tui/program_options_characterization_test.dart

import 'dart:async';

import 'package:artisanal/src/terminal/ansi.dart' show Ansi;
import 'package:artisanal/src/terminal/backend.dart'
    show BackendTerminal, EmbeddedTerminalBackend;
import 'package:artisanal/src/tui/cmd.dart';
import 'package:artisanal/src/tui/degradation.dart'
    show DegradationLevel, RenderBudgetOptions;
import 'package:artisanal/src/tui/model.dart' show FrameTickModel, Model;
import 'package:artisanal/src/tui/msg.dart'
    show FrameTickMsg, InterruptMsg, KeyMsg, MouseMode, Msg;
import 'package:artisanal/src/tui/key.dart' show KeyType;
import 'package:artisanal/src/tui/program.dart';
import 'package:artisanal/src/tui/program_option.dart'
    show ProgramConfig, ProgramOption;
import 'package:artisanal/src/web/browser_program_options.dart';
import 'package:test/test.dart';

import 'program_options_browser_probe.dart';

final _inlineBase = <ProgramOption>[
  .inline(),
  .startupProbes(false),
  .ultravioletRenderer(false),
  .hotReload(false),
  .signalHandlers(false),
];
List<ProgramOption> _noProbes({
  bool altScreen = false,

  ScreenMode? screenMode,
  bool mouse = false,
  MouseMode mouseMode = MouseMode.none,
  bool hideCursor = true,
  bool bracketedPaste = false,
  bool disableRenderer = false,
  int fps = 60,
  String? startupTitle,
  bool? startupProbes = false,
}) => [
  ..._inlineBase,
  if (altScreen) .fullScreen(),
  if (screenMode == ScreenMode.inline) .inline(),
  if (screenMode == ScreenMode.fullScreen) .fullScreen(),
  if (mouse || mouseMode == MouseMode.cellMotion) .mouseCellMotion(),
  if (mouseMode == MouseMode.allMotion) .mouseAllMotion(),
  .fps(fps),
  if (!hideCursor) .showCursor(),
  .bracketedPaste(bracketedPaste),
  .noRenderer(disableRenderer),
  if (startupTitle != null) .title(startupTitle),
  .startupProbes(startupProbes),
];
Future<String> _runWithBackend(Model model, List<ProgramOption> options) async {
  final buffer = StringBuffer();
  final backend = EmbeddedTerminalBackend(output: (data) => buffer.write(data));
  await runProgram<Model>(
    model,
    options: options,
    host: ProgramHost.backend(backend),
  );
  return buffer.toString();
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

class _NeverQuitModel implements Model {
  _NeverQuitModel({required this.onUpdate});

  final void Function() onUpdate;

  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) {
    onUpdate();
    return (this, null);
  }

  @override
  String view() => 'never quit';
}

class _PrintThenQuitModel implements Model {
  @override
  Cmd? init() => Cmd.sequence([Cmd.println('marker-line'), Cmd.quit()]);

  @override
  (Model, Cmd?) update(Msg msg) => (this, null);

  @override
  String view() => 'print-model';
}

class _TimeoutMsg extends Msg {
  const _TimeoutMsg();
}

class _TickProbeModel implements Model, FrameTickModel {
  _TickProbeModel({
    required this.wantsFrameTicks,
    required this.waitForTimeout,
  });

  @override
  final bool wantsFrameTicks;

  /// When true, exit after a short delay instead of exiting on the first tick.
  final bool waitForTimeout;

  int ticks = 0;
  int? firstFrameNumber;
  Duration? firstDelta;

  @override
  Cmd? init() {
    if (!waitForTimeout) return null;
    return Cmd.perform<void>(
      () => Future<void>.delayed(const Duration(milliseconds: 120)),
      onSuccess: (_) => const _TimeoutMsg(),
    );
  }

  @override
  (Model, Cmd?) update(Msg msg) {
    if (msg is FrameTickMsg) {
      ticks++;
      firstFrameNumber ??= msg.frameNumber;
      firstDelta ??= msg.delta;
      if (!waitForTimeout) return (this, Cmd.quit());
      return (this, null);
    }
    if (msg is _TimeoutMsg) return (this, Cmd.quit());
    return (this, null);
  }

  @override
  String view() => 'ticks=$ticks';
}

class _KeyCaptureModel implements Model {
  _KeyCaptureModel({this.onFirstUpdate});

  final void Function()? onFirstUpdate;
  bool _notified = false;
  final List<KeyMsg> keys = <KeyMsg>[];
  bool gotInterrupt = false;

  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) {
    if (!_notified) {
      _notified = true;
      onFirstUpdate?.call();
    }
    if (msg is KeyMsg) {
      keys.add(msg);
      if (msg.key.type == KeyType.runes && msg.key.runes.contains(0x71)) {
        return (this, Cmd.quit());
      }
    }
    if (msg is InterruptMsg) {
      gotInterrupt = true;
      return (this, Cmd.quit());
    }
    return (this, null);
  }

  @override
  String view() => 'keys=${keys.length}';
}

class _DelayedQuitModel implements Model {
  @override
  Cmd? init() => Cmd.perform<void>(
    () => Future<void>.delayed(const Duration(milliseconds: 30)),
    onSuccess: (_) => const _TimeoutMsg(),
  );

  @override
  (Model, Cmd?) update(Msg msg) {
    if (msg is _TimeoutMsg) return (this, Cmd.quit());
    return (this, null);
  }

  @override
  String view() => 'delayed';
}

class _RecordingInterceptor extends ProgramInterceptor {
  final List<String> events = <String>[];

  @override
  void onStart(void Function(Msg msg) send) => events.add('start');

  @override
  Msg? onSend(Msg msg) {
    if (events.isEmpty || events.last != 'send') events.add('send');
    return msg;
  }

  @override
  void onProcessed(Msg msg, Duration elapsed) {
    if (!events.contains('processed')) events.add('processed');
  }

  @override
  void onStop() => events.add('stop');
}

void main() {
  final browserDefaults = browserRunOptionsDefaults();
  final browserSkip = browserDefaults == null
      ? 'BrowserRunOptions cannot compile on the VM (dart:js_interop). '
            'Run this file with: dart test -p chrome '
            'test/tui/program_options_characterization_test.dart'
      : null;

  group('ProgramConfig bare defaults', () {
    test('resolved fields match their documented defaults', () {
      final options = ProgramConfig.resolve();
      expect(options.altScreen, isTrue);

      expect(options.screenMode, ScreenMode.fullScreen);
      expect(options.inlineHeight, 4);
      expect(options.uiAnchor, UiAnchor.bottom);
      expect(options.fixedViewport, isNull);
      expect(options.mouse, isFalse);
      expect(options.mouseMode, MouseMode.none);
      expect(options.fps, 60);

      expect(options.hideCursor, isTrue);
      expect(options.bracketedPaste, isFalse);
      expect(options.inputTimeout, const Duration(milliseconds: 50));
      expect(options.catchPanics, isTrue);
      expect(options.maxStackFrames, 10);
      expect(options.filters, isEmpty);
      expect(options.interceptors, isEmpty);
      expect(options.replay, isNull);
      expect(options.blockInputWhileReplay, isFalse);
      expect(options.signalHandlers, isTrue);
      expect(options.sendInterrupt, isTrue);
      expect(options.sendSuspendSignal, isTrue);
      expect(options.startupTitle, isNull);
      expect(options.input, isNull);
      expect(options.output, isNull);
      expect(options.disableRenderer, isFalse);
      expect(options.ansiCompress, isFalse);
      expect(options.useUltravioletRenderer, isTrue);
      expect(options.useUltravioletInputDecoder, isTrue);
      expect(options.startupProbes, isNull);
      expect(options.autoProgramStatus, isFalse);
      expect(options.programStatusApp, isNull);
      expect(options.hotReload, isNull);
      expect(options.diagnostics, isNull);
      expect(options.captureOutput, isFalse);
      expect(options.cancellations, isEmpty);
      expect(options.environment, isNull);

      expect(options.movementCapsOverride, isNull);
      expect(options.shutdownSharedStdinOnExit, isTrue);
      expect(options.metricsInterval, const Duration(seconds: 1));
      expect(options.renderBudget.enabled, isFalse);
      expect(options.renderBudget.frameBudget, isNull);
      expect(options.renderBudget.overBudgetFrames, 3);
      expect(options.renderBudget.recoveryFrames, 8);
      expect(options.renderBudget.maxLevel, DegradationLevel.skeleton);
      expect(
        options.renderBudget.maxLevel,
        const RenderBudgetOptions().maxLevel,
      );

      final before = DateTime.now();
      final now = options.nowProvider();
      final after = DateTime.now();
      expect(now.isBefore(before), isFalse);
      expect(now.isAfter(after), isFalse);
      expect(options.agent, isNull);
    });
  });
  group('screen precedence', () {
    test(
      'renderer setup uses effectiveScreenMode (no alt-screen leak)',
      () async {
        final defaultOut = await _runWithBackend(
          _QuitModel(),
          _noProbes(altScreen: true),
        );
        expect(defaultOut, contains(Ansi.altScreenEnter));

        final altFalseOut = await _runWithBackend(
          _QuitModel(),
          _noProbes(altScreen: false),
        );
        expect(altFalseOut, isNot(contains(Ansi.altScreenEnter)));

        // screenMode: inline overrides the default altScreen: true.
        final inlineModeOut = await _runWithBackend(
          _QuitModel(),
          _noProbes(altScreen: true, screenMode: ScreenMode.inline),
        );
        expect(inlineModeOut, isNot(contains(Ansi.altScreenEnter)));

        // screenMode: fullScreen overrides altScreen: false.
        final fullModeOut = await _runWithBackend(
          _QuitModel(),
          _noProbes(altScreen: false, screenMode: ScreenMode.fullScreen),
        );
        expect(fullModeOut, contains(Ansi.altScreenEnter));
      },
    );

    test('PrintLineMsg follows the resolved screen mode', () async {
      final inlineModeOut = await _runWithBackend(
        _PrintThenQuitModel(),
        _noProbes(altScreen: true, screenMode: ScreenMode.inline),
      );
      expect(inlineModeOut, contains('marker-line'));

      final plainInlineOut = await _runWithBackend(
        _PrintThenQuitModel(),
        _noProbes(altScreen: false),
      );
      expect(plainInlineOut, contains('marker-line'));

      // Fullscreen suppresses inline printing even when altScreen was false.
      final fullModeOut = await _runWithBackend(
        _PrintThenQuitModel(),
        _noProbes(altScreen: false, screenMode: ScreenMode.fullScreen),
      );
      expect(fullModeOut, isNot(contains('marker-line')));
    });
  });

  group('mouse / mouseMode precedence', () {
    test('mouse: true selects cell motion; default selects none', () async {
      final noneOut = await _runWithBackend(_QuitModel(), _noProbes());
      expect(noneOut, isNot(contains(Ansi.mouseEnableButton)));
      expect(noneOut, isNot(contains(Ansi.mouseEnableAny)));

      final mouseOut = await _runWithBackend(
        _QuitModel(),
        _noProbes(mouse: true),
      );
      expect(mouseOut, contains(Ansi.mouseEnableButton));
      expect(mouseOut, isNot(contains(Ansi.mouseEnableAny)));
    });

    test('mouseMode wins over mouse when not none', () async {
      final allMotionOut = await _runWithBackend(
        _QuitModel(),
        _noProbes(mouse: false, mouseMode: MouseMode.allMotion),
      );
      expect(allMotionOut, contains(Ansi.mouseEnableAny));

      final mouseAndAllOut = await _runWithBackend(
        _QuitModel(),
        _noProbes(mouse: true, mouseMode: MouseMode.allMotion),
      );
      expect(mouseAndAllOut, contains(Ansi.mouseEnableAny));

      final cellMotionOut = await _runWithBackend(
        _QuitModel(),
        _noProbes(mouse: true, mouseMode: MouseMode.cellMotion),
      );
      expect(cellMotionOut, contains(Ansi.mouseEnableButton));
      expect(cellMotionOut, isNot(contains(Ansi.mouseEnableAny)));
    });

    test(
      'mouse: true still applies when mouseMode is the default none',
      () async {
        final out = await _runWithBackend(
          _QuitModel(),
          _noProbes(mouse: true, mouseMode: MouseMode.none),
        );
        expect(out, contains(Ansi.mouseEnableButton));
        expect(out, isNot(contains(Ansi.mouseEnableAny)));
      },
    );
  });

  group('frame tick demand gating', () {
    test(
      'model demand starts ticks; first FrameTickMsg is numbered 1',
      () async {
        final model = _TickProbeModel(
          wantsFrameTicks: true,
          waitForTimeout: false,
        );
        await runProgram<Model>(
          model,
          options: _noProbes(fps: 120),
          host: ProgramHost.backend(EmbeddedTerminalBackend(output: (_) {})),
        ).timeout(const Duration(seconds: 5));
        expect(model.ticks, greaterThanOrEqualTo(1));
        expect(model.firstFrameNumber, 1);
        expect(model.firstDelta, isA<Duration>());
      },
    );

    test('active demand keeps the timer running', () async {
      final model = _TickProbeModel(
        wantsFrameTicks: true,
        waitForTimeout: true,
      );
      await runProgram<Model>(
        model,
        options: _noProbes(fps: 120),
        host: ProgramHost.backend(EmbeddedTerminalBackend(output: (_) {})),
      ).timeout(const Duration(seconds: 5));
      expect(model.ticks, greaterThanOrEqualTo(1));
    });

    test(
      'FrameTickModel.wantsFrameTicks false gates the default timer',
      () async {
        final model = _TickProbeModel(
          wantsFrameTicks: false,
          waitForTimeout: true,
        );
        await runProgram<Model>(
          model,
          options: _noProbes(fps: 120),
          host: ProgramHost.backend(EmbeddedTerminalBackend(output: (_) {})),
        ).timeout(const Duration(seconds: 5));
        expect(model.ticks, 0);
      },
    );
  });

  group('terminal-side option reads', () {
    test('startupTitle writes OSC 0 during setup', () async {
      final out = await _runWithBackend(
        _QuitModel(),
        _noProbes(startupTitle: 'demo-title'),
      );
      expect(out, contains(Ansi.setTitle('demo-title')));
    });

    test('bracketedPaste enables and disables by option', () async {
      final offOut = await _runWithBackend(
        _QuitModel(),
        _noProbes(bracketedPaste: false),
      );
      expect(offOut, isNot(contains(Ansi.bracketedPasteEnable)));

      final onOut = await _runWithBackend(
        _QuitModel(),
        _noProbes(bracketedPaste: true),
      );
      expect(onOut, contains(Ansi.bracketedPasteEnable));
    });

    test(
      'hideCursor and disableRenderer gate alt-screen/cursor setup',
      () async {
        final fullScreenOut = await _runWithBackend(
          _QuitModel(),
          _noProbes(altScreen: true, hideCursor: true),
        );
        expect(fullScreenOut, contains(Ansi.altScreenEnter));
        expect(fullScreenOut, contains(Ansi.cursorHide));

        final cursorShownOut = await _runWithBackend(
          _QuitModel(),
          _noProbes(altScreen: true, hideCursor: false),
        );
        expect(cursorShownOut, contains(Ansi.altScreenEnter));
        expect(cursorShownOut, isNot(contains(Ansi.cursorHide)));

        final noRendererOut = await _runWithBackend(
          _QuitModel(),
          _noProbes(altScreen: true, hideCursor: true, disableRenderer: true),
        );
        expect(noRendererOut, isNot(contains(Ansi.altScreenEnter)));
        expect(noRendererOut, isNot(contains(Ansi.cursorHide)));
      },
    );
  });

  group('input / filter / interceptor / cancel reads', () {
    test('custom input stream overrides terminal input', () async {
      final started = Completer<void>();
      final controller = StreamController<List<int>>();
      addTearDown(controller.close);
      final model = _KeyCaptureModel(
        onFirstUpdate: () {
          if (!started.isCompleted) started.complete();
        },
      );
      final backend = EmbeddedTerminalBackend(output: (_) {});
      final run = runProgram<Model>(
        model,
        options: [
          .inline(),
          .startupProbes(false),
          .ultravioletRenderer(false),
          .hotReload(false),
          .signalHandlers(false),
          .input(controller.stream),
        ],
        host: ProgramHost.custom(
          (options) => ProgramHostBinding(terminal: BackendTerminal(backend)),
        ),
      );
      await started.future.timeout(const Duration(seconds: 5));
      controller.add(<int>[0x71]);
      await run.timeout(const Duration(seconds: 5));
      expect(model.keys, hasLength(1));
      expect(model.keys.single.key.runes, <int>[0x71]);
    });

    test('filter rewrites messages before dispatch', () async {
      final started = Completer<void>();
      final controller = StreamController<List<int>>();
      addTearDown(controller.close);
      final model = _KeyCaptureModel(
        onFirstUpdate: () {
          if (!started.isCompleted) started.complete();
        },
      );
      final backend = EmbeddedTerminalBackend(output: (_) {});
      final run = runProgram<Model>(
        model,
        options: [
          .inline(),
          .startupProbes(false),
          .ultravioletRenderer(false),
          .hotReload(false),
          .signalHandlers(false),
          .input(controller.stream),
          .filter((_, msg) => msg is KeyMsg ? const InterruptMsg() : msg),
        ],
        host: ProgramHost.custom(
          (options) => ProgramHostBinding(terminal: BackendTerminal(backend)),
        ),
      );
      await started.future.timeout(const Duration(seconds: 5));
      controller.add(<int>[0x61]);
      await run.timeout(const Duration(seconds: 5));
      expect(model.gotInterrupt, isTrue);
      expect(model.keys, isEmpty);
    });

    test('interceptor lifecycle hooks fire around a program run', () async {
      final interceptor = _RecordingInterceptor();
      final backend = EmbeddedTerminalBackend(output: (_) {});
      await runProgram<Model>(
        _DelayedQuitModel(),
        options: [
          .inline(),
          .startupProbes(false),
          .ultravioletRenderer(false),
          .hotReload(false),
          .signalHandlers(false),
          .intercept(interceptor),
        ],
        host: ProgramHost.custom(
          (options) => ProgramHostBinding(terminal: BackendTerminal(backend)),
        ),
      ).timeout(const Duration(seconds: 5));
      expect(interceptor.events, containsAll(<String>['start', 'stop']));
      expect(interceptor.events, contains('send'));
      expect(interceptor.events, contains('processed'));
    });

    test('cancelSignal raises ProgramCancelledError after cleanup', () async {
      final started = Completer<void>();
      final cancel = Completer<void>();
      final backend = EmbeddedTerminalBackend(output: (_) {});
      final model = _NeverQuitModel(
        onUpdate: () {
          if (!started.isCompleted) started.complete();
        },
      );
      final run = runProgram<Model>(
        model,
        options: [
          .inline(),
          .startupProbes(false),
          .ultravioletRenderer(false),
          .hotReload(false),
          .signalHandlers(false),
          .cancelOn(() => cancel.future),
        ],
        host: ProgramHost.custom(
          (options) => ProgramHostBinding(terminal: BackendTerminal(backend)),
        ),
      );
      await started.future.timeout(const Duration(seconds: 5));
      cancel.complete();
      await expectLater(run, throwsA(isA<ProgramCancelledError>()));
    });
  });

  group('host resolvers', () {
    test('inputTTY selection by host kind', () {
      final backend = EmbeddedTerminalBackend(output: (_) {});
      final terminal = BackendTerminal(backend);
      addTearDown(terminal.dispose);

      final stdioDefault = ProgramHost.stdio().bind(ProgramConfig.resolve());
      expect(stdioDefault.inputTTY, isFalse);
      expect(stdioDefault.terminal, isNull);

      final stdioOn = ProgramHost.stdio(inputTTY: true)
          .bind(ProgramConfig.resolve());
      expect(stdioOn.inputTTY, isTrue);

      final terminalBinding = ProgramHost.terminal(terminal)
          .bind(ProgramConfig.resolve());
      expect(terminalBinding.inputTTY, isFalse);
      expect(terminalBinding.terminal, same(terminal));

      final backendBinding = ProgramHost.backend(
        EmbeddedTerminalBackend(output: (_) {}),
      ).bind(ProgramConfig.resolve());
      expect(backendBinding.inputTTY, isFalse);
      expect(backendBinding.terminal, isA<BackendTerminal>());
      backendBinding.terminal?.dispose();

      final control = EmbeddedTerminalBackend(output: (_) {});
      final output = EmbeddedTerminalBackend(output: (_) {});
      final splitBinding = ProgramHost.split(
        control: BackendTerminal(control),
        output: BackendTerminal(output),
      ).bind(ProgramConfig.resolve());
      expect(splitBinding.inputTTY, isFalse);
      splitBinding.terminal?.dispose();
    });

    test('custom host sees the caller title above its default', () async {
      final buffer = StringBuffer();
      final backend = EmbeddedTerminalBackend(
        output: (data) => buffer.write(data),
      );
      ProgramConfig? seen;
      final host = ProgramHost.custom((options) {
        seen = options;
        return ProgramHostBinding(terminal: BackendTerminal(backend));
      }, defaults: [.title('host-default')]);
      await runProgram<Model>(
        _QuitModel(),
        options: [.inline(), .title('from-host')],
        host: host,
      ).timeout(const Duration(seconds: 5));
      expect(seen, isNotNull);
      expect(seen!.startupTitle, 'from-host');
      expect(seen!.fps, 60);
      expect(buffer.toString(), contains(Ansi.setTitle('from-host')));
    });

    test('Program constructor rejects host and terminal together', () {
      final backend = EmbeddedTerminalBackend(output: (_) {});
      final terminal = BackendTerminal(backend);
      addTearDown(terminal.dispose);
      expect(
        () => Program<Model>(
          _QuitModel(),
          host: ProgramHost.stdio(),
          terminal: terminal,
        ),
        throwsArgumentError,
      );
    });
  });

  group('launch helpers and panic policy', () {
    test(
      'runProgram catches panics by default and completes normally',
      () async {
        final backend = EmbeddedTerminalBackend(output: (_) {});
        await runProgram<Model>(
          _InitPanicModel(),
          options: _inlineBase,
          host: ProgramHost.backend(backend),
        ).timeout(const Duration(seconds: 5));
      },
    );

    test('caller panic policy overrides host defaults', () async {
      final throwBackend = EmbeddedTerminalBackend(output: (_) {});
      final throwingHost = ProgramHost.custom(
        (options) =>
            ProgramHostBinding(terminal: BackendTerminal(throwBackend)),
        defaults: [.catchPanics(false)],
      );
      await expectLater(
        runProgram<Model>(
          _InitPanicModel(),
          options: [.inline()],
          host: throwingHost,
        ),
        throwsA(isA<StateError>()),
      );

      final swallowBackend = EmbeddedTerminalBackend(output: (_) {});
      final swallowingHost = ProgramHost.custom(
        (options) =>
            ProgramHostBinding(terminal: BackendTerminal(swallowBackend)),
        defaults: [.catchPanics(false)],
      );
      await runProgram<Model>(
        _InitPanicModel(),
        options: [.inline(), .catchPanics(true)],
        host: swallowingHost,
      ).timeout(const Duration(seconds: 5));
    });

    test('host binding sees explicit catchPanics(false)', () async {
      final backend = EmbeddedTerminalBackend(output: (_) {});
      ProgramConfig? seen;
      final host = ProgramHost.custom((options) {
        seen = options;
        return ProgramHostBinding(terminal: BackendTerminal(backend));
      });
      await expectLater(
        runProgram<Model>(
          _InitPanicModel(),
          options: [..._inlineBase, .catchPanics(false)],
          host: host,
        ),
        throwsA(isA<StateError>()),
      );
      // Binding sees the final debug configuration.
      expect(seen, isNotNull);
      expect(seen!.catchPanics, isFalse);
    });

    test('catchPanics(false) propagates init panic', () async {
      final backend = EmbeddedTerminalBackend(output: (_) {});
      await expectLater(
        runProgram<Model>(
          _InitPanicModel(),
          options: [..._inlineBase, .catchPanics(false)],
          host: ProgramHost.backend(backend),
        ),
        throwsA(isA<StateError>()),
      );
    });

    test('runProgram returns the model after a caught panic and '
        'throws when catchPanics is false', () async {
      final backend = EmbeddedTerminalBackend(output: (_) {});
      final model = _InitPanicModel();
      final result = await runProgram<Model>(
        model,
        options: _inlineBase,
        host: ProgramHost.backend(backend),
      ).timeout(const Duration(seconds: 5));
      expect(identical(result, model), isTrue);

      final throwingBackend = EmbeddedTerminalBackend(output: (_) {});
      final throwingModel = _InitPanicModel();
      await expectLater(
        runProgram<Model>(
          throwingModel,
          options: [..._inlineBase, .catchPanics(false)],
          host: ProgramHost.backend(throwingBackend),
        ),
        throwsA(isA<StateError>()),
      );
    });
  });

  group('browser translator (BrowserRunOptions)', () {
    test('BrowserRunOptions defaults and translated ProgramConfig mapping', () {
      final d = browserRunOptionsDefaults()!;
      expect(d['fontSize'], 14.0);
      expect(d['fontFamily'], 'monospace');
      expect(d['canvasId'], isNull);
      expect(d['containerId'], isNull);
      expect(d['container'], isNull);
      expect(d['appendToBody'], isTrue);

      expect(d['autofocus'], isFalse);
      expect(d['captureTab'], isFalse);

      final config = resolveBrowserProgramConfig();
      expect(config.fps, 60);
      expect(config.mouse, isFalse);
      expect(config.mouseMode, MouseMode.none);
      expect(config.bracketedPaste, isTrue);
      expect(config.useUltravioletInputDecoder, isTrue);
      // Core defaults fill the rest (including fullScreen/altScreen: true
      // even though the browser renderer is constructed with altScreen:
      // false).
      expect(config.altScreen, isTrue);
      expect(config.screenMode, ScreenMode.fullScreen);
      expect(config.hideCursor, isTrue);
      expect(config.startupProbes, isNull);
      expect(config.diagnostics, isNull);
    }, skip: browserSkip);
  });

  group('browser host-defaults layer (VM-testable seam)', () {
    test('silent BrowserRunOptions defaults preserve browser behaviour', () {
      final config = resolveBrowserProgramConfig();

      expect(config.fps, 60);
      expect(config.mouseMode, MouseMode.none);
      expect(config.bracketedPaste, isTrue);
      expect(config.altScreen, isTrue);
      expect(config.screenMode, ScreenMode.fullScreen);
      expect(config.hideCursor, isTrue);
      expect(config.useUltravioletInputDecoder, isTrue);
      expect(config.startupProbes, isNull);
      expect(config.diagnostics, isNull);
    });

    test('package defaults layer over browser host defaults', () {
      final config = resolveBrowserProgramConfig(
        packageDefaults: [
          .fps(30),
          .mouseAllMotion(),
          .bracketedPaste(false),
          .title('package'),
        ],
      );

      expect(config.fps, 30);
      expect(config.mouseMode, MouseMode.allMotion);
      expect(config.bracketedPaste, isFalse);
      expect(config.startupTitle, 'package');
    });

    test('caller options win over package and browser defaults', () {
      final config = resolveBrowserProgramConfig(
        packageDefaults: [.fps(30), .title('package')],
        options: [
          .fps(45),
          .mouseCellMotion(),
          .bracketedPaste(false),
          .inline(height: 6),
          .title('caller'),
        ],
      );

      expect(config.fps, 45);
      expect(config.mouseMode, MouseMode.cellMotion);
      expect(config.bracketedPaste, isFalse);
      expect(config.screenMode, ScreenMode.inline);
      expect(config.inlineHeight, 6);
      expect(config.startupTitle, 'caller');
    });

    test('worker wire encode/decode round-trips a resolved config', () {
      final config = resolveBrowserProgramConfig(
        options: [
          .fps(24),

          .mouseAllMotion(),
          .bracketedPaste(false),
          .showCursor(),
          .title('worker'),
          .startupProbes(true),
          .inline(height: 5, anchor: UiAnchor.top),
          .inputTimeout(const Duration(milliseconds: 25)),
          .catchPanics(false),
          .maxStackFrames(4),
          .signalHandlers(false),
          .sendInterrupt(false),
          .sendSuspendSignal(false),
          .captureOutput(true),
          .metricsInterval(const Duration(milliseconds: 250)),
          .renderBudget(
            const RenderBudgetOptions(
              enabled: true,
              overBudgetFrames: 2,
              recoveryFrames: 5,
              maxLevel: DegradationLevel.simpleBorders,
            ),
          ),
          .noInput(),
          .ansiCompression(true),
          .timeout(const Duration(seconds: 2)),
        ],
      );
      final encoded = encodeBrowserWorkerProgramConfig(config);
      final decoded = ProgramConfig.resolve(
        hostDefaults: decodeBrowserWorkerProgramConfig(encoded),
      );
      expect(decoded.fps, 24);

      expect(decoded.mouseMode, MouseMode.allMotion);
      expect(decoded.bracketedPaste, isFalse);
      expect(decoded.hideCursor, isFalse);
      expect(decoded.startupTitle, 'worker');
      expect(decoded.startupProbes, isTrue);
      expect(decoded.screenMode, ScreenMode.inline);
      expect(decoded.inlineHeight, 5);
      expect(decoded.uiAnchor, UiAnchor.top);
      expect(decoded.inputTimeout, const Duration(milliseconds: 25));
      expect(decoded.catchPanics, isFalse);
      expect(decoded.maxStackFrames, 4);
      expect(decoded.signalHandlers, isFalse);
      expect(decoded.sendInterrupt, isFalse);
      expect(decoded.sendSuspendSignal, isFalse);
      expect(decoded.captureOutput, isTrue);
      expect(decoded.metricsInterval, const Duration(milliseconds: 250));
      expect(decoded.renderBudget.enabled, isTrue);
      expect(decoded.renderBudget.overBudgetFrames, 2);
      expect(decoded.renderBudget.recoveryFrames, 5);
      expect(decoded.renderBudget.maxLevel, DegradationLevel.simpleBorders);
      expect(decoded.inputDisabled, isTrue);
      expect(decoded.ansiCompress, isTrue);
      expect(decoded.timeout, const Duration(seconds: 2));
    });

    test('worker wire encoder rejects non-transferable options', () {
      final config = resolveBrowserProgramConfig(
        options: [.filter((_, msg) => msg)],
      );
      expect(
        () => encodeBrowserWorkerProgramConfig(config),
        throwsA(isA<UnsupportedError>()),
      );
    });
  });
}
