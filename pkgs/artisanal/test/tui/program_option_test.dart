import 'dart:async';

import 'package:artisanal/tui.dart';
import 'package:test/test.dart';

final class _RecordingInterceptor extends ProgramInterceptor {
  _RecordingInterceptor(this.name, this.log);

  final String name;
  final List<String> log;

  @override
  void onStart(void Function(Msg msg) send) {
    log.add('start:$name');
  }

  @override
  Msg? onSend(Msg msg) {
    log.add('send:$name');
    return msg;
  }

  @override
  void onStop() {
    log.add('stop:$name');
  }
}

final ProgramOption _dashboardDefaults = ProgramOption.group([
  .fullScreen(),
  .mouseAllMotion(),

  .fps(30),
]);

extension _DashboardSetup on ProgramBuilder {
  void dashboard({int fps = 30}) {
    apply([_dashboardDefaults, .fps(fps)]);
  }
}

ProgramOption _monitoring({int fps = 30}) =>
    ProgramOption((opt) => opt.dashboard(fps: fps));

Matcher _argumentError(String name, Object? value) => isA<ArgumentError>()
    .having((error) => error.name, 'name', name)
    .having((error) => error.invalidValue, 'invalidValue', value)
    .having(
      (error) => error.toString(),
      'toString',
      allOf(contains(name), contains('$value')),
    );

void main() {
  group('ProgramOption API', () {
    test('supports dot shorthand list literals as in doc examples', () {
      final controls = <ProgramOption>[.mouseAllMotion(), .bracketedPaste()];
      final config = ProgramConfig.resolve(
        options: [...controls, .inline(height: 8)],
      );
      expect(config.mouseMode, MouseMode.allMotion);
      expect(config.bracketedPaste, isTrue);
      expect(config.screenMode, ScreenMode.inline);
      expect(config.inlineHeight, 8);

      final grouped = ProgramConfig.resolve(
        hostDefaults: [.fullScreen(), .fps(60)],
        packageDefaults: [.mouseAllMotion(), .bracketedPaste()],
        options: [
          .inline(height: 6, anchor: UiAnchor.top),
          .fps(30),
        ],
      );
      expect(grouped.screenMode, ScreenMode.inline);
      expect(grouped.inlineHeight, 6);
      expect(grouped.uiAnchor, UiAnchor.top);
      expect(grouped.fps, 30);
      expect(grouped.mouseMode, MouseMode.allMotion);
      expect(grouped.bracketedPaste, isTrue);
    });

    test('group snapshots its entries at creation', () {
      final entries = <ProgramOption>[.fps(10)];
      final group = ProgramOption.group(entries);
      entries
        ..clear()
        ..add(.fps(99));
      final config = ProgramConfig.resolve(options: [group]);
      expect(config.fps, 10);
    });

    test('configure supports package extension style setup', () {
      final viaConfigure = ProgramConfig.resolve(
        options: [
          .configure((opt) => opt.dashboard(fps: 45)),
          .title('System Monitor'),
        ],
      );
      expect(viaConfigure.fps, 45);
      expect(viaConfigure.mouseMode, MouseMode.allMotion);
      expect(viaConfigure.screenMode, ScreenMode.fullScreen);

      expect(viaConfigure.startupTitle, 'System Monitor');

      final viaFactory = ProgramConfig.resolve(options: [_monitoring(fps: 50)]);
      expect(viaFactory.fps, 50);
      expect(viaFactory.mouseMode, MouseMode.allMotion);
      expect(viaFactory.screenMode, ScreenMode.fullScreen);
    });
  });

  group('resolution precedence', () {
    test('later wins across host defaults, package defaults and caller', () {
      final config = ProgramConfig.resolve(
        hostDefaults: [.fps(15), .title('host'), .maxStackFrames(2)],
        packageDefaults: [.fps(25), .title('package'), .catchPanics(false)],
        options: [.fps(45), .title('caller')],
      );
      expect(config.fps, 45);
      expect(config.startupTitle, 'caller');
      expect(config.maxStackFrames, 2);
      expect(config.catchPanics, isFalse);
    });

    test('host < package < caller for same field', () {
      expect(ProgramConfig.resolve(hostDefaults: [.fps(11)]).fps, 11);
      expect(
        ProgramConfig.resolve(
          hostDefaults: [.fps(11)],
          packageDefaults: [.fps(22)],
        ).fps,
        22,
      );
      expect(
        ProgramConfig.resolve(
          hostDefaults: [.fps(11)],
          packageDefaults: [.fps(22)],
          options: [.fps(33)],
        ).fps,
        33,
      );
    });

    test('groups expand in place so position matters', () {
      final group = ProgramOption.group([.fps(20), .filter(_passthrough)]);
      final config = ProgramConfig.resolve(
        options: [.fps(10), group, .fps(30)],
      );
      expect(config.fps, 30);
      expect(config.filters, [_passthrough]);

      final afterGroup = ProgramConfig.resolve(options: [group, .fps(5)]);
      expect(afterGroup.fps, 5);

      final filterOrder = ProgramConfig.resolve(
        options: [
          .filter(_filterA),
          ProgramOption.group([.filter(_filterB), .filter(_filterC)]),
          .filter(_filterD),
        ],
      );
      expect(filterOrder.filters, [_filterA, _filterB, _filterC, _filterD]);
    });

    test('clearFilters removes inherited filters and appends continue', () {
      final config = ProgramConfig.resolve(
        hostDefaults: [.filter(_filterA)],
        packageDefaults: [.clearFilters(), .filter(_filterB)],
        options: [.filter(_filterC)],
      );
      expect(config.filters, [_filterB, _filterC]);
    });

    test('caller clearFilters wins over earlier defaults', () {
      final config = ProgramConfig.resolve(
        hostDefaults: [.filter(_filterA)],
        packageDefaults: [.filter(_filterB)],
        options: [.clearFilters(), .filter(_filterC)],
      );
      expect(config.filters, [_filterC]);
    });

    test('interceptors accumulate in order and clearInterceptors resets', () {
      final a = _RecordingInterceptor('a', []);
      final b = _RecordingInterceptor('b', []);
      final c = _RecordingInterceptor('c', []);
      final config = ProgramConfig.resolve(
        hostDefaults: [.intercept(a)],
        packageDefaults: [.intercept(b)],
        options: [.intercept(c)],
      );
      expect(config.interceptors, [a, b, c]);

      final cleared = ProgramConfig.resolve(
        hostDefaults: [.intercept(a)],
        options: [.clearInterceptors(), .intercept(c)],
      );
      expect(cleared.interceptors, [c]);
    });

    test('cancellation factories accumulate in order', () {
      Future<void> first() => Completer<void>().future;
      Future<void> second() => Completer<void>().future;
      final config = ProgramConfig.resolve(
        options: [.cancelOn(first), .cancelOn(second)],
      );
      expect(config.cancellations, [first, second]);
      expect(config.timeout, isNull);
    });

    test('clearCancellations removes factories and timeout', () {
      Future<void> cancelled() => Completer<void>().future;
      final config = ProgramConfig.resolve(
        hostDefaults: [
          .cancelOn(cancelled),
          .timeout(const Duration(seconds: 5)),
        ],
        options: [.clearCancellations()],
      );
      expect(config.cancellations, isEmpty);
      expect(config.timeout, isNull);

      final withTimeout = ProgramConfig.resolve(
        options: [
          .cancelOn(cancelled),
          .timeout(const Duration(seconds: 5)),
          .clearTimeout(),
        ],
      );
      expect(withTimeout.cancellations, [cancelled]);
      expect(withTimeout.timeout, isNull);

      final timeoutLastWins = ProgramConfig.resolve(
        options: [
          .timeout(const Duration(seconds: 5)),
          .timeout(const Duration(seconds: 2)),
        ],
      );
      expect(timeoutLastWins.timeout, const Duration(seconds: 2));
    });

    test('screen mode choices replace the whole dependent group', () {
      const viewport = FixedViewport(x: 1, y: 2, width: 20, height: 10);

      final inlineThenFixed = ProgramConfig.resolve(
        options: [
          .inline(height: 9, anchor: UiAnchor.top),
          .fixed(viewport),
        ],
      );
      expect(inlineThenFixed.screenMode, ScreenMode.fixed);
      expect(inlineThenFixed.fixedViewport, same(viewport));
      expect(inlineThenFixed.inlineHeight, 4);
      expect(inlineThenFixed.uiAnchor, UiAnchor.bottom);

      final inlineThenFull = ProgramConfig.resolve(
        options: [
          .inline(height: 9, anchor: UiAnchor.top),
          .fullScreen(),
        ],
      );
      expect(inlineThenFull.screenMode, ScreenMode.fullScreen);
      expect(inlineThenFull.fixedViewport, isNull);
      expect(inlineThenFull.inlineHeight, 4);
      expect(inlineThenFull.uiAnchor, UiAnchor.bottom);
      expect(inlineThenFull.altScreen, isTrue);

      final fixedThenInline = ProgramConfig.resolve(
        options: [
          .fixed(viewport),
          .inline(height: 6, anchor: UiAnchor.top),
        ],
      );
      expect(fixedThenInline.screenMode, ScreenMode.inline);
      expect(fixedThenInline.fixedViewport, isNull);
      expect(fixedThenInline.inlineHeight, 6);
      expect(fixedThenInline.uiAnchor, UiAnchor.top);
      expect(fixedThenInline.altScreen, isFalse);
    });

    test('mouse mode choices replace each other', () {
      final none = ProgramConfig.resolve(
        options: [.mouseAllMotion(), .noMouse()],
      );
      expect(none.mouseMode, MouseMode.none);
      expect(none.mouse, isFalse);

      final cell = ProgramConfig.resolve(
        options: [.noMouse(), .mouseCellMotion()],
      );
      expect(cell.mouseMode, MouseMode.cellMotion);
      expect(cell.mouse, isTrue);

      final all = ProgramConfig.resolve(
        options: [.mouseCellMotion(), .mouseAllMotion()],
      );
      expect(all.mouseMode, MouseMode.allMotion);
    });

    test('input source choices replace the input override group', () {
      final stream = Stream<List<int>>.empty();

      final disabled = ProgramConfig.resolve(
        options: [.input(stream), .noInput()],
      );
      expect(disabled.input, isNull);
      expect(disabled.inputDisabled, isTrue);

      final terminal = ProgramConfig.resolve(
        options: [.noInput(), .terminalInput()],
      );
      expect(terminal.input, isNull);
      expect(terminal.inputDisabled, isFalse);

      final custom = ProgramConfig.resolve(
        options: [.noInput(), .input(stream)],
      );
      expect(custom.input, same(stream));
      expect(custom.inputDisabled, isFalse);

      final cleared = ProgramConfig.resolve(
        options: [.input(stream), .input(null)],
      );
      expect(cleared.input, isNull);
      expect(cleared.inputDisabled, isFalse);
    });

    test('optional overrides have explicit clear operations', () {
      final config = ProgramConfig.resolve(
        options: [
          .title('old'),
          .clearTitle(),
          .startupProbes(true),
          .clearStartupProbes(),
          .autoProgramStatus(app: 'old-app'),
          .clearAutoProgramStatus(),
          .hideCursor(),
          .showCursor(),
          .output(_writer),
          .clearOutput(),
          .replay(ProgramReplay.script(const [])),
          .clearReplay(),
          .diagnostics(ProgramDiagnosticsOptions(maxMessages: 9)),
          .clearDiagnostics(),
          .hotReload(true),
          .clearHotReload(),
          .agent(const AgentOptions(name: 'old-agent')),
          .clearAgent(),
          .environment(['A=1']),
          .clearEnvironment(),
        ],
      );
      expect(config.startupTitle, isNull);
      expect(config.startupProbes, isNull);
      expect(config.autoProgramStatus, isFalse);
      expect(config.programStatusApp, isNull);
      expect(config.hideCursor, isFalse);
      expect(config.output, isNull);
      expect(config.replay, isNull);
      expect(config.diagnostics, isNull);
      expect(config.hotReload, isNull);
      expect(config.agent, isNull);
      expect(config.environment, isNull);
    });

    test('autoProgramStatus disable clears app id', () {
      final config = ProgramConfig.resolve(
        options: [
          .autoProgramStatus(app: 'monitor'),
          .autoProgramStatus(enabled: false),
        ],
      );
      expect(config.autoProgramStatus, isFalse);
      expect(config.programStatusApp, isNull);
    });
  });

  group('immutability and reuse', () {
    test('list mutation after group creation or resolve has no effect', () {
      final environment = <String>['A=1'];
      final entries = <ProgramOption>[
        .fps(10),
        ProgramOption.environment(environment),
      ];
      final group = ProgramOption.group(entries);
      entries
        ..clear()
        ..add(.fps(99));
      environment.add('B=2');

      final config = ProgramConfig.resolve(options: [group]);
      expect(config.fps, 10);
      expect(config.environment, ['A=1']);

      final options = <ProgramOption>[.fps(25)];
      final resolved = ProgramConfig.resolve(options: options);
      options.add(.fps(99));
      expect(resolved.fps, 25);
    });

    test('two resolves from same option list are independent', () {
      final options = <ProgramOption>[
        .filter(_filterA),
        ProgramOption.environment(['A=1']),
        .cancelOn(() => Completer<void>().future),
      ];
      final first = ProgramConfig.resolve(options: options);
      final second = ProgramConfig.resolve(options: options);

      expect(identical(first.filters, second.filters), isFalse);
      expect(identical(first.interceptors, second.interceptors), isFalse);
      expect(identical(first.cancellations, second.cancellations), isFalse);
      expect(identical(first.environment, second.environment), isFalse);
      expect(first.filters, [_filterA]);
      expect(second.filters, [_filterA]);
      expect(first.environment, ['A=1']);
      expect(second.environment, ['A=1']);

      final updated = ProgramConfig.resolve(options: [...options, .fps(24)]);
      expect(updated.fps, 24);
      expect(first.fps, 60);
      expect(second.fps, 60);
    });

    test('collections in the snapshot are unmodifiable', () {
      final config = ProgramConfig.resolve(
        options: [
          .filter(_filterA),
          .intercept(_RecordingInterceptor('a', [])),
          .cancelOn(() => Completer<void>().future),
          ProgramOption.environment(['A=1']),
        ],
      );
      expect(() => config.filters.add(_filterB), throwsUnsupportedError);
      expect(
        () => config.interceptors.add(_RecordingInterceptor('b', [])),
        throwsUnsupportedError,
      );
      expect(
        () => config.cancellations.add(() => Completer<void>().future),
        throwsUnsupportedError,
      );
      expect(() => config.environment!.add('B=2'), throwsUnsupportedError);
    });
  });

  group('builder lifetime', () {
    test('applying to a sealed builder throws StateError', () {
      late ProgramBuilder captured;
      final capture = ProgramOption.configure((builder) {
        captured = builder;
      });
      ProgramConfig.resolve(options: [capture]);
      expect(() => captured.apply([ProgramOption.fps(10)]), throwsStateError);
    });

    test('nested configure deeper than guard throws StateError', () {
      ProgramOption nest(int depth) => ProgramOption.configure((builder) {
        if (depth > 0) {
          builder.apply([nest(depth - 1)]);
        }
      });
      expect(
        () => ProgramConfig.resolve(options: [nest(160)]),
        throwsStateError,
      );
      expect(ProgramConfig.resolve(options: [nest(5)]).fps, 60);
    });
  });

  group('validation', () {
    test(
      'fps outside 1..120 throws ArgumentError naming setting and value',
      () {
        expect(
          () => ProgramConfig.resolve(options: [.fps(0)]),
          throwsA(_argumentError('fps', 0)),
        );
        expect(
          () => ProgramConfig.resolve(options: [.fps(121)]),
          throwsA(_argumentError('fps', 121)),
        );
        expect(
          () => ProgramConfig.resolve(options: [.fps(-5)]),
          throwsA(_argumentError('fps', -5)),
        );
        expect(ProgramConfig.resolve(options: [.fps(1)]).fps, 1);
        expect(ProgramConfig.resolve(options: [.fps(120)]).fps, 120);
      },
    );

    test(
      'inline height below 1 throws ArgumentError naming setting and value',
      () {
        expect(
          () => ProgramConfig.resolve(options: [.inline(height: 0)]),
          throwsA(_argumentError('inlineHeight', 0)),
        );
        expect(
          () => ProgramConfig.resolve(options: [.inline(height: -2)]),
          throwsA(_argumentError('inlineHeight', -2)),
        );
        expect(
          ProgramConfig.resolve(options: [.inline(height: 1)]).inlineHeight,
          1,
        );
      },
    );

    test('negative durations throw ArgumentError naming setting and value', () {
      const negative = Duration(milliseconds: -1);
      expect(
        () => ProgramConfig.resolve(options: [.inputTimeout(negative)]),
        throwsA(_argumentError('inputTimeout', negative)),
      );
      expect(
        () => ProgramConfig.resolve(options: [.metricsInterval(negative)]),
        throwsA(_argumentError('metricsInterval', negative)),
      );
      expect(
        () => ProgramConfig.resolve(options: [.timeout(negative)]),
        throwsA(_argumentError('timeout', negative)),
      );
      expect(
        () => ProgramConfig.resolve(
          options: [
            .renderBudget(const RenderBudgetOptions(frameBudget: negative)),
          ],
        ),
        throwsA(_argumentError('renderBudget.frameBudget', negative)),
      );
    });

    test('zero durations and boundary values are accepted', () {
      final config = ProgramConfig.resolve(
        options: [
          .fps(1),
          .inline(height: 1),
          .inputTimeout(Duration.zero),
          .metricsInterval(Duration.zero),
          .timeout(Duration.zero),
          .renderBudget(const RenderBudgetOptions(frameBudget: Duration.zero)),
        ],
      );
      expect(config.fps, 1);
      expect(config.inlineHeight, 1);
      expect(config.inputTimeout, Duration.zero);
      expect(config.metricsInterval, Duration.zero);
      expect(config.timeout, Duration.zero);
      expect(config.renderBudget.frameBudget, Duration.zero);
    });
  });

  group('resolved configuration', () {
    test('translates all configured fields', () {
      final now = DateTime.utc(2026, 1, 2, 3, 4, 5);
      final stream = Stream<List<int>>.empty();
      final replay = ProgramReplay.script(const []);
      final diagnostics = ProgramDiagnosticsOptions(maxMessages: 12);
      const agent = AgentOptions(name: 'test-agent');
      const budget = RenderBudgetOptions(
        enabled: true,
        overBudgetFrames: 4,
        recoveryFrames: 9,
        maxLevel: DegradationLevel.essentialOnly,
      );
      final interceptor = _RecordingInterceptor('a', []);
      const viewport = FixedViewport(x: 2, y: 3, width: 30, height: 12);

      final config = ProgramConfig.resolve(
        options: [
          .fixed(viewport),
          .showCursor(),
          .title('Hello'),
          .startupProbes(false),
          .autoProgramStatus(app: 'app-id'),
          .mouseAllMotion(),
          .bracketedPaste(),
          .inputTimeout(const Duration(milliseconds: 20)),
          .input(stream),
          .output(_writer),
          .captureOutput(),
          .fps(45),

          .renderBudget(budget),
          .ansiCompression(),
          .noRenderer(),
          .catchPanics(false),
          .maxStackFrames(4),
          .signalHandlers(false),
          .sendInterrupt(false),
          .sendSuspendSignal(false),
          .filter(_filterA),
          .intercept(interceptor),
          .replay(replay),
          .blockReplayInput(true),
          .nowProvider(() => now),
          .metricsInterval(const Duration(milliseconds: 250)),
          .diagnostics(diagnostics),
          .hotReload(false),
          .agent(agent),
          .environment(['TERM=xterm']),
        ],
      );

      expect(config.screenMode, ScreenMode.fixed);
      expect(config.altScreen, isFalse);
      expect(config.fixedViewport, same(viewport));
      expect(config.hideCursor, isFalse);
      expect(config.startupTitle, 'Hello');
      expect(config.startupProbes, isFalse);
      expect(config.autoProgramStatus, isTrue);
      expect(config.programStatusApp, 'app-id');
      expect(config.mouseMode, MouseMode.allMotion);
      expect(config.bracketedPaste, isTrue);
      expect(config.inputTimeout, const Duration(milliseconds: 20));
      expect(config.input, same(stream));
      expect(config.output, same(_writer));
      expect(config.captureOutput, isTrue);
      expect(config.fps, 45);

      expect(config.renderBudget, same(budget));
      expect(config.ansiCompress, isTrue);
      expect(config.disableRenderer, isTrue);
      expect(config.catchPanics, isFalse);
      expect(config.maxStackFrames, 4);
      expect(config.signalHandlers, isFalse);
      expect(config.sendInterrupt, isFalse);
      expect(config.sendSuspendSignal, isFalse);
      expect(config.filters, [_filterA]);
      expect(config.interceptors, [interceptor]);
      expect(config.replay, same(replay));
      expect(config.blockInputWhileReplay, isTrue);
      expect(config.nowProvider(), now);
      expect(config.metricsInterval, const Duration(milliseconds: 250));
      expect(config.diagnostics, same(diagnostics));
      expect(config.hotReload, isFalse);
      expect(config.agent, same(agent));
      expect(config.environment, ['TERM=xterm']);
    });
  });
}

Msg? _passthrough(Model model, Msg msg) => msg;
Msg? _filterA(Model model, Msg msg) => msg;
Msg? _filterB(Model model, Msg msg) => msg;
Msg? _filterC(Model model, Msg msg) => msg;
Msg? _filterD(Model model, Msg msg) => msg;
void _writer(String output) {}
