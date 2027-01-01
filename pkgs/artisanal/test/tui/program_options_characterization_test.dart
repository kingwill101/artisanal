// Characterization tests for the v1 program-options baseline.
//
// These tests intentionally pin CURRENT behaviour (including known precedence
// inconsistencies) so the stage-2 resolver and stage-3 runtime migration can
// prove parity. They must not be changed to encode the desired v1 behaviour.
//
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
import 'package:artisanal/src/tui/agent/agent_options.dart' show AgentOptions;
import 'package:artisanal/src/tui/cmd.dart';
import 'package:artisanal/src/tui/degradation.dart'
    show DegradationLevel, RenderBudgetOptions;
import 'package:artisanal/src/tui/model.dart' show FrameTickModel, Model;
import 'package:artisanal/src/tui/msg.dart'
    show FrameTickMsg, InterruptMsg, KeyMsg, MouseMode, Msg;
import 'package:artisanal/src/tui/key.dart' show KeyType;
import 'package:artisanal/src/tui/program.dart';
import 'package:artisanal/src/tui/program_devtools.dart'
    show ProgramDiagnosticsOptions;
import 'package:artisanal/src/tui/program_option.dart' show ProgramConfig;
import 'package:artisanal/src/web/browser_program_options.dart';
import 'package:test/test.dart';

import 'program_options_browser_probe.dart';

const _inlineBase = ProgramOptions(
  altScreen: false,
  frameTick: false,
  startupProbes: false,
  useUltravioletRenderer: false,
  hotReload: false,
  signalHandlers: false,
);

ProgramOptions _noProbes({
  bool altScreen = false,
  bool frameTick = false,
  ScreenMode? screenMode,
  bool mouse = false,
  MouseMode mouseMode = MouseMode.none,
  bool hideCursor = true,
  bool bracketedPaste = false,
  bool disableRenderer = false,
  int fps = 60,
  String? startupTitle,
  bool? startupProbes = false,
}) => ProgramOptions(
  altScreen: altScreen,
  screenMode: screenMode,
  mouse: mouse,
  mouseMode: mouseMode,
  fps: fps,
  frameTick: frameTick,
  hideCursor: hideCursor,
  bracketedPaste: bracketedPaste,
  disableRenderer: disableRenderer,
  startupTitle: startupTitle,
  startupProbes: startupProbes,
  useUltravioletRenderer: false,
  hotReload: false,
  signalHandlers: false,
);

Future<String> _runWithBackend(Model model, ProgramOptions options) async {
  final buffer = StringBuffer();
  final backend = EmbeddedTerminalBackend(output: (data) => buffer.write(data));
  await runProgram<Model>(
    model,
    legacyOptions: options,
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

  group('ProgramOptions bare defaults', () {
    test('all 43 constructor fields match their documented defaults', () {
      const options = ProgramOptions();
      expect(options.altScreen, isTrue);
      expect(options.screenMode, isNull);
      expect(options.effectiveScreenMode, ScreenMode.fullScreen);
      expect(options.inlineHeight, 4);
      expect(options.uiAnchor, UiAnchor.bottom);
      expect(options.fixedViewport, isNull);
      expect(options.mouse, isFalse);
      expect(options.mouseMode, MouseMode.none);
      expect(options.fps, 60);
      expect(options.frameTick, isTrue);
      expect(options.hideCursor, isTrue);
      expect(options.bracketedPaste, isFalse);
      expect(options.inputTimeout, const Duration(milliseconds: 50));
      expect(options.catchPanics, isTrue);
      expect(options.maxStackFrames, 10);
      expect(options.filter, isNull);
      expect(options.interceptor, isNull);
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
      expect(options.cancelSignal, isNull);
      expect(options.environment, isNull);
      expect(options.inputTTY, isFalse);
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

    test('constructor asserts fps bounds and fixed viewport', () {
      expect(() => ProgramOptions(fps: 0), throwsA(isA<AssertionError>()));
      expect(() => ProgramOptions(fps: 121), throwsA(isA<AssertionError>()));
      expect(const ProgramOptions(fps: 1).fps, 1);
      expect(const ProgramOptions(fps: 120).fps, 120);
      expect(
        () => ProgramOptions(screenMode: ScreenMode.fixed),
        throwsA(isA<AssertionError>()),
      );
      expect(
        const ProgramOptions(
          screenMode: ScreenMode.fixed,
          fixedViewport: FixedViewport(x: 0, y: 0, width: 10, height: 4),
        ).fixedViewport,
        isNotNull,
      );
    });
  });

  group('screenMode / altScreen precedence', () {
    test('effectiveScreenMode: screenMode wins over altScreen', () {
      expect(const ProgramOptions().effectiveScreenMode, ScreenMode.fullScreen);
      expect(
        const ProgramOptions(altScreen: false).effectiveScreenMode,
        ScreenMode.inline,
      );
      expect(
        const ProgramOptions(
          altScreen: false,
          screenMode: ScreenMode.fullScreen,
        ).effectiveScreenMode,
        ScreenMode.fullScreen,
      );
      expect(
        const ProgramOptions(screenMode: ScreenMode.inline).effectiveScreenMode,
        ScreenMode.inline,
      );
      expect(
        const ProgramOptions(screenMode: ScreenMode.inlineAuto)
            .effectiveScreenMode,
        ScreenMode.inlineAuto,
      );
      expect(
        const ProgramOptions(
          screenMode: ScreenMode.fixed,
          fixedViewport: FixedViewport(x: 0, y: 0, width: 10, height: 4),
        ).effectiveScreenMode,
        ScreenMode.fixed,
      );
    });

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

    test('raw altScreen read blocks PrintLineMsg in inline screenMode '
        '(known precedence inconsistency)', () async {
      // Non-UV InlineTuiRenderer path reads raw `_options.altScreen` at
      // program.dart:3504, bypassing `effectiveScreenMode`.
      final inlineModeOut = await _runWithBackend(
        _PrintThenQuitModel(),
        _noProbes(altScreen: true, screenMode: ScreenMode.inline),
      );
      expect(inlineModeOut, isNot(contains('marker-line')));

      final plainInlineOut = await _runWithBackend(
        _PrintThenQuitModel(),
        _noProbes(altScreen: false),
      );
      expect(plainInlineOut, contains('marker-line'));

      // The inverse leak: altScreen: false + screenMode: fullScreen prints
      // even though effectiveScreenMode is fullScreen.
      final fullModeOut = await _runWithBackend(
        _PrintThenQuitModel(),
        _noProbes(altScreen: false, screenMode: ScreenMode.fullScreen),
      );
      expect(fullModeOut, contains('marker-line'));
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

  group('frameTick reads and demand gating', () {
    test(
      'default frameTick starts ticks; first FrameTickMsg is numbered 1',
      () async {
        final model = _TickProbeModel(
          wantsFrameTicks: true,
          waitForTimeout: false,
        );
        await runProgram<Model>(
          model,
          legacyOptions: _noProbes(fps: 120, frameTick: true),
          host: ProgramHost.backend(EmbeddedTerminalBackend(output: (_) {})),
        ).timeout(const Duration(seconds: 5));
        expect(model.ticks, greaterThanOrEqualTo(1));
        expect(model.firstFrameNumber, 1);
        expect(model.firstDelta, isA<Duration>());
      },
    );

    test(
      'FrameTickModel demand overrides legacy frameTick: false '
      '(stage 3A demand gate)',
      () async {
        // Intentional stage 3A behaviour change: a model that implements
        // FrameTickModel has authoritative demand, so wantsFrameTicks: true
        // starts ticks even when the legacy frameTick boolean is false.
        final model = _TickProbeModel(
          wantsFrameTicks: true,
          waitForTimeout: true,
        );
        await runProgram<Model>(
          model,
          legacyOptions: _noProbes(fps: 120, frameTick: false),
          host: ProgramHost.backend(EmbeddedTerminalBackend(output: (_) {})),
        ).timeout(const Duration(seconds: 5));
        expect(model.ticks, greaterThanOrEqualTo(1));
      },
    );

    test(
      'FrameTickModel.wantsFrameTicks false gates the default timer',
      () async {
        final model = _TickProbeModel(
          wantsFrameTicks: false,
          waitForTimeout: true,
        );
        await runProgram<Model>(
          model,
          legacyOptions: _noProbes(fps: 120, frameTick: true),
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
        legacyOptions: ProgramOptions(
          altScreen: false,
          frameTick: false,
          startupProbes: false,
          useUltravioletRenderer: false,
          hotReload: false,
          signalHandlers: false,
          input: controller.stream,
        ),
        host: ProgramHost.custom(
          (options) => ProgramHostBinding(
            options: options,
            terminal: BackendTerminal(backend),
          ),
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
        legacyOptions: ProgramOptions(
          altScreen: false,
          frameTick: false,
          startupProbes: false,
          useUltravioletRenderer: false,
          hotReload: false,
          signalHandlers: false,
          input: controller.stream,
          filter: (_, msg) => msg is KeyMsg ? const InterruptMsg() : msg,
        ),
        host: ProgramHost.custom(
          (options) => ProgramHostBinding(
            options: options,
            terminal: BackendTerminal(backend),
          ),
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
        legacyOptions: ProgramOptions(
          altScreen: false,
          frameTick: false,
          startupProbes: false,
          useUltravioletRenderer: false,
          hotReload: false,
          signalHandlers: false,
          interceptor: interceptor,
        ),
        host: ProgramHost.custom(
          (options) => ProgramHostBinding(
            options: options,
            terminal: BackendTerminal(backend),
          ),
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
        legacyOptions: ProgramOptions(
          altScreen: false,
          frameTick: false,
          startupProbes: false,
          useUltravioletRenderer: false,
          hotReload: false,
          signalHandlers: false,
          cancelSignal: cancel.future,
        ),
        host: ProgramHost.custom(
          (options) => ProgramHostBinding(
            options: options,
            terminal: BackendTerminal(backend),
          ),
        ),
      );
      await started.future.timeout(const Duration(seconds: 5));
      cancel.complete();
      await expectLater(run, throwsA(isA<ProgramCancelledError>()));
    });
  });

  group('copyWith and clearing sentinels', () {
    test('copyWith retains nullable fields when passed null', () {
      Msg passthrough(Model model, Msg msg) => msg;
      final interceptor = _RecordingInterceptor();
      final replay = ProgramReplay.stream(const Stream<Msg>.empty());
      final input = const Stream<List<int>>.empty();
      void output(String data) {}
      final cancel = Completer<void>().future;
      final diagnostics = ProgramDiagnosticsOptions();
      final rich = ProgramOptions(
        altScreen: false,
        screenMode: ScreenMode.inline,
        inlineHeight: 7,
        uiAnchor: UiAnchor.top,
        fixedViewport: const FixedViewport(x: 1, y: 2, width: 30, height: 6),
        mouse: true,
        mouseMode: MouseMode.allMotion,
        fps: 30,
        frameTick: false,
        hideCursor: false,
        bracketedPaste: true,
        inputTimeout: const Duration(milliseconds: 25),
        catchPanics: false,
        maxStackFrames: 3,
        filter: passthrough,
        interceptor: interceptor,
        replay: replay,
        blockInputWhileReplay: true,
        signalHandlers: false,
        sendInterrupt: false,
        sendSuspendSignal: false,
        startupTitle: 'title',
        input: input,
        output: output,
        disableRenderer: true,
        ansiCompress: true,
        useUltravioletRenderer: false,
        useUltravioletInputDecoder: false,
        startupProbes: true,
        autoProgramStatus: true,
        programStatusApp: 'app-id',
        hotReload: true,
        diagnostics: diagnostics,
        captureOutput: true,
        cancelSignal: cancel,
        environment: const <String>['A=B'],
        inputTTY: true,
        movementCapsOverride: const (useTabs: true, useBackspace: false),
        shutdownSharedStdinOnExit: false,
        metricsInterval: const Duration(milliseconds: 250),
        renderBudget: const RenderBudgetOptions(enabled: true),
        nowProvider: () => DateTime.utc(2024),
        agent: const AgentOptions(name: 'agent'),
      );

      final copy = rich.copyWith();
      expect(copy.altScreen, isFalse);
      expect(copy.screenMode, ScreenMode.inline);
      expect(copy.inlineHeight, 7);
      expect(copy.uiAnchor, UiAnchor.top);
      expect(copy.fixedViewport, same(rich.fixedViewport));
      expect(copy.mouse, isTrue);
      expect(copy.mouseMode, MouseMode.allMotion);
      expect(copy.fps, 30);
      expect(copy.frameTick, isFalse);
      expect(copy.hideCursor, isFalse);
      expect(copy.bracketedPaste, isTrue);
      expect(copy.inputTimeout, const Duration(milliseconds: 25));
      expect(copy.catchPanics, isFalse);
      expect(copy.maxStackFrames, 3);
      expect(copy.filter, isNotNull);
      final probeMsg = const _TimeoutMsg();
      expect(copy.filter!(_QuitModel(), probeMsg), same(probeMsg));
      expect(copy.interceptor, same(interceptor));
      expect(copy.replay, same(replay));
      expect(copy.blockInputWhileReplay, isTrue);
      expect(copy.signalHandlers, isFalse);
      expect(copy.sendInterrupt, isFalse);
      expect(copy.sendSuspendSignal, isFalse);
      expect(copy.startupTitle, 'title');
      expect(copy.input, same(input));
      expect(copy.output, isNotNull);
      expect(copy.disableRenderer, isTrue);
      expect(copy.ansiCompress, isTrue);
      expect(copy.useUltravioletRenderer, isFalse);
      expect(copy.useUltravioletInputDecoder, isFalse);
      expect(copy.startupProbes, isTrue);
      expect(copy.autoProgramStatus, isTrue);
      expect(copy.programStatusApp, 'app-id');
      expect(copy.hotReload, isTrue);
      expect(copy.diagnostics, same(diagnostics));
      expect(copy.captureOutput, isTrue);
      expect(copy.cancelSignal, same(cancel));
      expect(copy.environment, same(rich.environment));
      expect(copy.inputTTY, isTrue);
      expect(copy.movementCapsOverride, rich.movementCapsOverride);
      expect(copy.shutdownSharedStdinOnExit, isFalse);
      expect(copy.metricsInterval, const Duration(milliseconds: 250));
      expect(copy.renderBudget.enabled, isTrue);
      expect(copy.nowProvider(), DateTime.utc(2024));
      expect(copy.agent, same(rich.agent));

      // Null arguments are treated as "retain", never "clear".
      final nulled = rich.copyWith(
        startupTitle: null,
        screenMode: null,
        filter: null,
        input: null,
        output: null,
        startupProbes: null,
        diagnostics: null,
        cancelSignal: null,
        environment: null,
        movementCapsOverride: null,
        agent: null,
        hotReload: null,
        programStatusApp: null,
        fixedViewport: null,
      );
      expect(nulled.startupTitle, 'title');
      expect(nulled.screenMode, ScreenMode.inline);
      expect(nulled.filter, isNotNull);
      expect(nulled.input, same(input));
      expect(nulled.output, isNotNull);
      expect(nulled.startupProbes, isTrue);
      expect(nulled.diagnostics, same(diagnostics));
      expect(nulled.cancelSignal, same(cancel));
      expect(nulled.environment, same(rich.environment));
      expect(nulled.movementCapsOverride, rich.movementCapsOverride);
      expect(nulled.agent, same(rich.agent));
      expect(nulled.hotReload, isTrue);
      expect(nulled.programStatusApp, 'app-id');
      expect(nulled.fixedViewport, same(rich.fixedViewport));
    });

    test('without* helpers clear nullable overrides', () {
      Msg passthrough(Model model, Msg msg) => msg;
      final interceptor = _RecordingInterceptor();
      final replay = ProgramReplay.stream(const Stream<Msg>.empty());
      final input = const Stream<List<int>>.empty();
      void output(String data) {}
      final cancel = Completer<void>().future;
      final rich = ProgramOptions(
        filter: passthrough,
        interceptor: interceptor,
        replay: replay,
        startupTitle: 'title',
        input: input,
        output: output,
        startupProbes: true,
        autoProgramStatus: true,
        programStatusApp: 'app-id',
        cancelSignal: cancel,
        movementCapsOverride: const (useTabs: true, useBackspace: false),
        agent: const AgentOptions(),
        captureOutput: true,
        hotReload: true,
        diagnostics: ProgramDiagnosticsOptions(),
        environment: const <String>['A=B'],
        screenMode: ScreenMode.inline,
        fixedViewport: const FixedViewport(x: 0, y: 0, width: 5, height: 2),
      );

      final cleared = rich
          .withoutFilter()
          .withoutInterceptor()
          .withoutReplay()
          .withoutStartupTitle()
          .withoutInput()
          .withoutOutput()
          .withoutStartupProbeOverride()
          .withoutAutoProgramStatus()
          .withoutCancelSignal()
          .withoutMovementCapsOverride()
          .withoutAgent();
      expect(cleared.filter, isNull);
      expect(cleared.interceptor, isNull);
      expect(cleared.replay, isNull);
      expect(cleared.startupTitle, isNull);
      expect(cleared.input, isNull);
      expect(cleared.output, isNull);
      expect(cleared.startupProbes, isNull);
      expect(cleared.autoProgramStatus, isFalse);
      expect(cleared.programStatusApp, isNull);
      expect(cleared.cancelSignal, isNull);
      expect(cleared.movementCapsOverride, isNull);
      expect(cleared.agent, isNull);
      // Current `_copyClearingNullable` (program.dart:921-986) omits
      // captureOutput, hotReload and diagnostics, so every without* helper
      // resets them to their defaults even though they were set on `rich`.
      expect(cleared.captureOutput, isFalse);
      expect(cleared.hotReload, isNull);
      expect(cleared.diagnostics, isNull);
      expect(cleared.environment, same(rich.environment));
      expect(cleared.screenMode, ScreenMode.inline);
      expect(cleared.fixedViewport, same(rich.fixedViewport));
      // copyWith-based helpers keep captureOutput, hotReload and diagnostics.
      expect(rich.withoutCatchPanics().captureOutput, isTrue);
      expect(rich.withoutCatchPanics().hotReload, isTrue);
      expect(rich.withoutCatchPanics().diagnostics, same(rich.diagnostics));

      final status = const ProgramOptions().withAutoProgramStatus(app: 'x');
      expect(status.autoProgramStatus, isTrue);
      expect(status.programStatusApp, 'x');
      final statusWithoutApp = status.withAutoProgramStatus();
      expect(statusWithoutApp.autoProgramStatus, isTrue);
      expect(statusWithoutApp.programStatusApp, isNull);
    });

    test('fluent flag helpers and mouse helpers', () {
      const base = ProgramOptions();
      expect(base.withoutCatchPanics().catchPanics, isFalse);
      expect(base.withoutSignalHandlers().signalHandlers, isFalse);
      expect(base.withoutInterruptMsg().sendInterrupt, isFalse);
      expect(base.withoutSuspendSignal().sendSuspendSignal, isFalse);
      expect(base.withoutFrameTick().frameTick, isFalse);
      expect(base.withCaptureOutput().captureOutput, isTrue);
      expect(base.withoutRenderer().disableRenderer, isTrue);
      expect(base.withReplayInputBlocking(true).blockInputWhileReplay, isTrue);
      expect(base.withStartupProbes(false).startupProbes, isFalse);
      expect(base.withStartupTitle('t').startupTitle, 't');
      expect(base.withMouseCellMotion().mouseMode, MouseMode.cellMotion);
      expect(base.withMouseCellMotion().mouse, isFalse);
      expect(base.withMouseAllMotion().mouseMode, MouseMode.allMotion);
      expect(
        base.withNowProvider(() => DateTime.utc(2020)).nowProvider(),
        DateTime.utc(2020),
      );
      expect(base.withAgent(const AgentOptions()).agent, isNotNull);
    });
  });

  group('host resolvers', () {
    test('inputTTY rewrites by host kind', () {
      final backend = EmbeddedTerminalBackend(output: (_) {});
      final terminal = BackendTerminal(backend);
      addTearDown(terminal.dispose);

      final stdioDefault = ProgramHost.stdio().resolve(const ProgramOptions());
      expect(stdioDefault.options.inputTTY, isFalse);
      expect(stdioDefault.terminal, isNull);

      final stdioOn = ProgramHost.stdio(inputTTY: true)
          .resolve(const ProgramOptions());
      expect(stdioOn.options.inputTTY, isTrue);

      final stdioCallerOn = ProgramHost.stdio(inputTTY: false)
          .resolve(const ProgramOptions(inputTTY: true));
      expect(stdioCallerOn.options.inputTTY, isTrue);

      final terminalBinding = ProgramHost.terminal(terminal)
          .resolve(const ProgramOptions(inputTTY: true));
      expect(terminalBinding.options.inputTTY, isFalse);
      expect(terminalBinding.terminal, same(terminal));

      final backendBinding = ProgramHost.backend(
        EmbeddedTerminalBackend(output: (_) {}),
      ).resolve(const ProgramOptions(inputTTY: true));
      expect(backendBinding.options.inputTTY, isFalse);
      expect(backendBinding.terminal, isA<BackendTerminal>());
      backendBinding.terminal?.dispose();

      final control = EmbeddedTerminalBackend(output: (_) {});
      final output = EmbeddedTerminalBackend(output: (_) {});
      final splitBinding = ProgramHost.split(
        control: BackendTerminal(control),
        output: BackendTerminal(output),
      ).resolve(const ProgramOptions(inputTTY: true));
      expect(splitBinding.options.inputTTY, isFalse);
      splitBinding.terminal?.dispose();
    });

    test(
      'custom host resolver receives options and can rewrite them',
      () async {
        final buffer = StringBuffer();
        final backend = EmbeddedTerminalBackend(
          output: (data) => buffer.write(data),
        );
        ProgramOptions? seen;
        final host = ProgramHost.custom((options) {
          seen = options;
          return ProgramHostBinding(
            options: options.copyWith(startupTitle: 'from-host'),
            terminal: BackendTerminal(backend),
          );
        });
        await runProgram<Model>(
          _QuitModel(),
          legacyOptions: _inlineBase,
          host: host,
        ).timeout(const Duration(seconds: 5));
        expect(seen, isNotNull);
        expect(seen!.startupTitle, isNull);
        expect(seen!.fps, 60);
        expect(buffer.toString(), contains(Ansi.setTitle('from-host')));
      },
    );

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
        throwsA(isA<AssertionError>()),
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
          legacyOptions: _inlineBase,
          host: ProgramHost.backend(backend),
        ).timeout(const Duration(seconds: 5));
      },
    );

    test('runProgram honours host-rewritten catchPanics', () async {
      final throwBackend = EmbeddedTerminalBackend(output: (_) {});
      final throwingHost = ProgramHost.custom(
        (options) => ProgramHostBinding(
          options: options.copyWith(catchPanics: false),
          terminal: BackendTerminal(throwBackend),
        ),
      );
      await expectLater(
        runProgram<Model>(
          _InitPanicModel(),
          legacyOptions: _inlineBase,
          host: throwingHost,
        ),
        throwsA(isA<StateError>()),
      );

      final swallowBackend = EmbeddedTerminalBackend(output: (_) {});
      final swallowingHost = ProgramHost.custom(
        (options) => ProgramHostBinding(
          options: options.copyWith(catchPanics: true),
          terminal: BackendTerminal(swallowBackend),
        ),
      );
      await runProgram<Model>(
        _InitPanicModel(),
        legacyOptions: _inlineBase.copyWith(catchPanics: false),
        host: swallowingHost,
      ).timeout(const Duration(seconds: 5));
    });

    test(
      'runProgramDebug forces catchPanics: false after host resolution',
      () async {
        final backend = EmbeddedTerminalBackend(output: (_) {});
        ProgramOptions? seen;
        final host = ProgramHost.custom((options) {
          seen = options;
          return ProgramHostBinding(
            options: options.copyWith(catchPanics: true),
            terminal: BackendTerminal(backend),
          );
        });
        await expectLater(
          runProgramDebug<Model>(
            _InitPanicModel(),
            legacyOptions: _inlineBase,
            host: host,
          ),
          throwsA(isA<StateError>()),
        );
        // The resolver sees caller options before the debug preset is applied.
        expect(seen, isNotNull);
        expect(seen!.catchPanics, isTrue);
      },
    );

    test('runProgramDebug defaults to throwing on init panic', () async {
      final backend = EmbeddedTerminalBackend(output: (_) {});
      await expectLater(
        runProgramDebug<Model>(
          _InitPanicModel(),
          legacyOptions: _inlineBase,
          host: ProgramHost.backend(backend),
        ),
        throwsA(isA<StateError>()),
      );
    });

    test('runProgramWithResult returns the model after a caught panic and '
        'throws when catchPanics is false', () async {
      final backend = EmbeddedTerminalBackend(output: (_) {});
      final model = _InitPanicModel();
      final result = await runProgramWithResult<Model>(
        model,
        legacyOptions: _inlineBase,
        host: ProgramHost.backend(backend),
      ).timeout(const Duration(seconds: 5));
      expect(identical(result, model), isTrue);

      final throwingBackend = EmbeddedTerminalBackend(output: (_) {});
      final throwingModel = _InitPanicModel();
      await expectLater(
        runProgramWithResult<Model>(
          throwingModel,
          legacyOptions: _inlineBase.copyWith(catchPanics: false),
          host: ProgramHost.backend(throwingBackend),
        ),
        throwsA(isA<StateError>()),
      );
    });
  });

  group('browser translator (BrowserRunOptions)', () {
    test(
      'BrowserRunOptions defaults and translated ProgramOptions mapping',
      () {
        final d = browserRunOptionsDefaults()!;
        expect(d['fontSize'], 14.0);
        expect(d['fontFamily'], 'monospace');
        expect(d['canvasId'], isNull);
        expect(d['containerId'], isNull);
        expect(d['container'], isNull);
        expect(d['appendToBody'], isTrue);
        expect(d['frameTick'], isFalse);
        expect(d['fps'], 60);
        expect(d['mouse'], isFalse);
        expect(d['bracketedPaste'], isTrue);
        expect(d['autofocus'], isFalse);
        expect(d['captureTab'], isFalse);

        // The browser host-defaults layer derives from the BrowserRunOptions
        // convenience fields; the effective defaults are unchanged from the
        // legacy ProgramOptions translation recorded in the baseline.
        final config = resolveBrowserProgramConfig(
          frameTick: d['frameTick']! as bool,
          fps: d['fps']! as int,
          mouse: d['mouse']! as bool,
          bracketedPaste: d['bracketedPaste']! as bool,
        );
        expect(config.frameTick, isFalse);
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
      },
      skip: browserSkip,
    );
  });

  group('browser host-defaults layer (VM-testable seam)', () {
    test('silent BrowserRunOptions defaults preserve browser behaviour', () {
      final config = resolveBrowserProgramConfig(
        frameTick: false,
        fps: 60,
        mouse: false,
        bracketedPaste: true,
      );
      expect(config.frameTick, isFalse);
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
        frameTick: false,
        fps: 60,
        mouse: false,
        bracketedPaste: true,
        packageDefaults: [
          .frameTicks(true),
          .fps(30),
          .mouseAllMotion(),
          .bracketedPaste(false),
          .title('package'),
        ],
      );
      expect(config.frameTick, isTrue);
      expect(config.fps, 30);
      expect(config.mouseMode, MouseMode.allMotion);
      expect(config.bracketedPaste, isFalse);
      expect(config.startupTitle, 'package');
    });

    test('caller options win over package and browser defaults', () {
      final config = resolveBrowserProgramConfig(
        frameTick: false,
        fps: 60,
        mouse: false,
        bracketedPaste: true,
        packageDefaults: [.frameTicks(true), .fps(30), .title('package')],
        options: [
          .frameTicks(false),
          .fps(45),
          .mouseCellMotion(),
          .bracketedPaste(false),
          .inline(height: 6),
          .title('caller'),
        ],
      );
      expect(config.frameTick, isFalse);
      expect(config.fps, 45);
      expect(config.mouseMode, MouseMode.cellMotion);
      expect(config.bracketedPaste, isFalse);
      expect(config.screenMode, ScreenMode.inline);
      expect(config.inlineHeight, 6);
      expect(config.startupTitle, 'caller');
    });

    test('worker wire encode/decode round-trips a resolved config', () {
      final config = resolveBrowserProgramConfig(
        frameTick: false,
        fps: 60,
        mouse: false,
        bracketedPaste: true,
        options: [
          .fps(24),
          .frameTicks(true),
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
      expect(decoded.frameTick, isTrue);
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
        frameTick: false,
        fps: 60,
        mouse: false,
        bracketedPaste: true,
        options: [.filter((_, msg) => msg)],
      );
      expect(
        () => encodeBrowserWorkerProgramConfig(config),
        throwsA(isA<UnsupportedError>()),
      );
    });
  });
}
