import 'dart:async';

import '../style/chars.dart';
import '../style/color.dart';
import '../style/style.dart';
import '../terminal/terminal.dart';
import '../tui/bubbles/components/base.dart';
import '../tui/bubbles/components/progress_bar.dart';
import '../tui/bubbles/pause.dart';
import '../tui/bubbles/prompt.dart' show promptProgramOptions;
import '../tui/bubbles/spinner.dart';
import '../tui/cmd.dart';
import '../tui/motion_ticker.dart';
import '../tui/msg.dart';
import '../tui/program.dart';
import 'console_context.dart';
import 'console_format.dart';
import 'console_presentation.dart';
import 'inline_animation.dart';
import 'inline_program.dart';
import 'operation_results.dart';

/// Shared implementation of interactive console operations.
///
/// Public facades such as `Console` and `Components` delegate here so activity
/// lifecycle, fallback behavior, and presentation have one source of truth.
final class ConsoleOperations {
  /// Creates operations backed by [host].
  ConsoleOperations(this.host);

  /// Console capabilities and output used by these operations.
  final ConsoleOperationHost host;

  /// Displays a dotted task line with an optional animated running state.
  Future<TaskResult> task(
    String description, {
    FutureOr<TaskResult> Function()? run,
    bool clearOnDone = false,
  }) async {
    final descriptionText = description.trimRight();
    final prefix = '  $descriptionText ';
    final animate =
        run != null &&
        supportsInteractiveConsole(host.interactive, () => host.promptTerminal);
    // Interactive consoles whose output is redirected/piped cannot redraw the
    // task line with cursor controls; emit periodic plain status lines instead.
    final plainStatus = host.interactive && !animate && run != null;
    final terminal = animate ? host.promptTerminal : null;
    final width = terminal?.width ?? host.renderConfig.terminalWidth;

    if (animate) {
      return _animatedTask(
        descriptionText: descriptionText,
        prefix: prefix,
        width: width,
        terminal: terminal!,
        run: run,
        clearOnDone: clearOnDone,
      );
    }

    if (!clearOnDone) {
      host.write(prefix);
    }

    final watch = Stopwatch()..start();
    var result = TaskResult.success;
    Timer? timer;
    var lineOpen = !clearOnDone;
    try {
      if (plainStatus && !clearOnDone) {
        timer = Timer.periodic(plainStatusInterval, (_) {
          final elapsed = _muted(formatConsoleDuration(watch.elapsed));
          if (lineOpen) {
            host.writeln(elapsed);
            lineOpen = false;
          } else {
            host.writeln('$prefix$elapsed');
          }
        });
      }

      result = await (run?.call() ?? TaskResult.success);
      return result;
    } catch (_) {
      result = TaskResult.failure;
      rethrow;
    } finally {
      watch.stop();
      timer?.cancel();

      if (!clearOnDone) {
        final elapsed = run == null
            ? ''
            : ' ${formatConsoleDuration(watch.elapsed)}';
        final status = _taskStatus(result);
        final used =
            2 +
            Style.visibleLength(descriptionText) +
            1 +
            Style.visibleLength(elapsed) +
            1 +
            4;
        final dots = (width - used).clamp(0, width);
        final suffix =
            '${_muted('.' * dots)}${elapsed.isEmpty ? '' : _muted(elapsed)} $status';
        if (lineOpen) {
          host.writeln(suffix);
        } else {
          host.writeln('$prefix$suffix');
        }
      }
    }
  }

  Future<TaskResult> _animatedTask({
    required String descriptionText,
    required String prefix,
    required int width,
    required Terminal terminal,
    required FutureOr<TaskResult> Function() run,
    required bool clearOnDone,
  }) async {
    final frames = Spinners.line.frames;
    final state = _TaskAnimationState(
      prefix: prefix,
      descriptionText: descriptionText,
      width: width,
      clearOnDone: clearOnDone,
      watch: Stopwatch(),
      ticker: createPhaseTicker(_taskAnimationFps),
    );

    String runningView() {
      final elapsed = _muted(' ${formatConsoleDuration(state.watch.elapsed)}');
      final used = Style.visibleLength(prefix) + Style.visibleLength(elapsed);
      final dotsLength = (width - used - 2).clamp(0, width);
      var dots = '.' * dotsLength;
      if (dotsLength > 0) {
        final frame = frames[state.tick % frames.length];
        final index = (state.tick + 1) % dotsLength;
        dots = '${dots.substring(0, index)}$frame${dots.substring(index + 1)}';
      }
      return '$prefix${_muted(dots)}$elapsed';
    }

    String finalView() {
      if (clearOnDone) return '';
      final elapsed = ' ${formatConsoleDuration(state.watch.elapsed)}';
      final status = _taskStatus(state.result);
      final used =
          2 +
          Style.visibleLength(descriptionText) +
          1 +
          Style.visibleLength(elapsed) +
          1 +
          4;
      final dots = (width - used).clamp(0, width);
      final suffix = '${_muted('.' * dots)}${_muted(elapsed)} $status';
      return '$prefix$suffix';
    }

    final program = InlineAnimationProgram<_TaskAnimationState>(
      terminal: terminal,
      state: state,
      motions: (current) => [current.ticker],
      init: (current) => Cmd.batch([
        Cmd.perform<TaskResult>(
          () async {
            state.watch.start();
            try {
              return await run();
            } finally {
              state.watch.stop();
            }
          },
          onSuccess: _TaskDoneMsg.new,
          onError: (error, stack) => _TaskFailedMsg(error, stack),
        ),
        ?current.ticker.start(),
      ]),
      update: (current, msg) {
        switch (msg) {
          case _TaskDoneMsg(:final result):
            if (current.done) return (current, null);
            current
              ..done = true
              ..result = result;
            return (current, quitAfterFrame());
          case _TaskFailedMsg(:final error, :final stack):
            if (current.done) return (current, null);
            current
              ..done = true
              ..result = TaskResult.failure
              ..error = error
              ..stack = stack;
            return (current, quitAfterFrame());
          default:
            return (current, null);
        }
      },
      view: (current) => current.done ? finalView() : runningView(),
    );

    terminal.hideCursor();
    // Prints from inside the run (e.g. `console.text` progress notes)
    // suspend the frame: the program renderer clears it, the print lands on
    // its own line, and the frame repaints underneath.
    final previousSuspend = host.setInlineAnimationSuspend(program.suspend);
    try {
      await program.run();
    } finally {
      host.setInlineAnimationSuspend(previousSuspend);
      terminal.showCursor();
    }
    if (state.error != null) {
      Error.throwWithStackTrace(
        state.error!,
        state.stack ?? StackTrace.current,
      );
    }
    return state.result;
  }

  /// Runs a sequential group of named operations.
  Future<TaskGroupResult> taskGroup({
    String? title,
    required List<(String description, FutureOr<void> Function() task)> tasks,
    bool showProgress = true,
    bool continueOnError = false,
    Spinner spinner = Spinners.miniDot,
  }) async {
    if (tasks.isEmpty) {
      return const TaskGroupResult(completed: [], failed: [], skipped: []);
    }

    final interactive = supportsInteractiveConsole(
      host.interactive,
      () => host.promptTerminal,
    );
    final watch = Stopwatch()..start();
    if (title != null) host.writeln(_baseStyle().bold().render(title));

    final completed = <String>[];
    final failed = <(String, Object)>[];
    final skipped = <String>[];
    var hadError = false;

    for (var index = 0; index < tasks.length; index++) {
      final (description, operation) = tasks[index];
      if (hadError && !continueOnError) {
        skipped.add(description);
        host.writeln(
          '  ${_muted(PaginationDots.inactive)} $description ${_muted('(skipped)')}',
        );
        continue;
      }

      if (interactive) {
        try {
          await spin(
            description,
            run: operation,
            spinner: spinner,
            showResult: true,
          );
          completed.add(description);
        } catch (error) {
          failed.add((description, error));
          hadError = true;
          if (!continueOnError) {
            for (
              var remaining = index + 1;
              remaining < tasks.length;
              remaining++
            ) {
              skipped.add(tasks[remaining].$1);
            }
            break;
          }
        }
      } else {
        host.write('  $description... ');
        try {
          await operation();
          host.writeln(_styleFor('success').render('done'));
          completed.add(description);
        } catch (error) {
          host.writeln(_styleFor('error').render('failed'));
          failed.add((description, error));
          hadError = true;
          if (!continueOnError) {
            for (
              var remaining = index + 1;
              remaining < tasks.length;
              remaining++
            ) {
              skipped.add(tasks[remaining].$1);
            }
            break;
          }
        }
      }
    }

    watch.stop();
    if (title != null) {
      host.newLine();
      final summary = failed.isEmpty
          ? 'Completed ${completed.length} task(s) in ${formatConsoleDuration(watch.elapsed)}'
          : 'Completed ${completed.length}, failed ${failed.length}, skipped ${skipped.length} in ${formatConsoleDuration(watch.elapsed)}';
      host.writeln(
        _styleFor(failed.isEmpty ? 'success' : 'warning').render(summary),
      );
    }

    return TaskGroupResult(
      completed: completed,
      failed: failed,
      skipped: skipped,
      duration: watch.elapsed,
    );
  }

  /// Runs a numbered sequence of workflow steps.
  Future<StepsResult> steps({
    String? title,
    required List<(String name, FutureOr<void> Function() action)> steps,
    bool continueOnError = false,
  }) async {
    if (steps.isEmpty) {
      return const StepsResult(completed: [], failed: [], skipped: []);
    }

    final interactive = supportsInteractiveConsole(
      host.interactive,
      () => host.promptTerminal,
    );
    final terminal = interactive ? host.promptTerminal : null;
    final watch = Stopwatch()..start();
    final total = steps.length;
    final numberWidth = total.toString().length;

    if (title != null) {
      host.writeln(_baseStyle().bold().render(title));
      host.newLine();
    }

    final completed = <String>[];
    final failed = <(String, Object)>[];
    final skipped = <String>[];

    for (var index = 0; index < steps.length; index++) {
      final (name, action) = steps[index];
      final number = (index + 1).toString().padLeft(numberWidth);
      final prefix = '[$number/$total]';

      if (interactive) {
        terminal!.hideCursor();
        final stepWatch = Stopwatch()..start();
        var spinnerTick = 0;
        final frames = Spinners.miniDot.frames;
        Timer? timer;

        try {
          void renderRunning() {
            final style = _styleFor('info');
            terminal
              ..cursorToColumn(1)
              ..clearLine()
              ..write(
                '  ${style.render(prefix)} $name ${style.render(frames[spinnerTick % frames.length])}',
              );
            spinnerTick++;
          }

          timer = Timer.periodic(
            const Duration(milliseconds: 83),
            (_) => renderRunning(),
          );
          renderRunning();
          await action();
          stepWatch.stop();
          terminal
            ..cursorToColumn(1)
            ..clearLine()
            ..writeln(
              '  ${_styleFor('success').render(prefix)} $name ${_styleFor('success').render(StatusChars.check)} ${_muted(formatConsoleDuration(stepWatch.elapsed))}',
            );
          completed.add(name);
        } catch (error) {
          stepWatch.stop();
          terminal
            ..cursorToColumn(1)
            ..clearLine()
            ..writeln(
              '  ${_styleFor('error').render(prefix)} $name ${_styleFor('error').render(StatusChars.cross)} ${_muted(formatConsoleDuration(stepWatch.elapsed))}',
            );
          failed.add((name, error));
          if (!continueOnError) {
            _appendSkippedSteps(
              steps,
              after: index,
              total: total,
              numberWidth: numberWidth,
              skipped: skipped,
            );
            break;
          }
        } finally {
          timer?.cancel();
          terminal.showCursor();
        }
      } else {
        host.write('  $prefix $name... ');
        try {
          await action();
          host.writeln(_styleFor('success').render('done'));
          completed.add(name);
        } catch (error) {
          host.writeln(_styleFor('error').render('failed'));
          failed.add((name, error));
          if (!continueOnError) {
            _appendSkippedSteps(
              steps,
              after: index,
              total: total,
              numberWidth: numberWidth,
              skipped: skipped,
            );
            break;
          }
        }
      }
    }

    watch.stop();
    host.newLine();
    final summary = failed.isEmpty
        ? 'All ${completed.length} step(s) completed in ${formatConsoleDuration(watch.elapsed)}'
        : 'Steps: ${completed.length} completed, ${failed.length} failed, ${skipped.length} skipped';
    host.writeln(
      _styleFor(failed.isEmpty ? 'success' : 'error').render(summary),
    );

    return StepsResult(
      completed: completed,
      failed: failed,
      skipped: skipped,
      duration: watch.elapsed,
    );
  }

  /// Runs a countdown before invoking an optional completion callback.
  Future<bool> countdown(
    String message, {
    required int seconds,
    FutureOr<void> Function()? onComplete,
  }) async {
    final interactive = supportsInteractiveConsole(
      host.interactive,
      () => host.promptTerminal,
    );
    final terminal = interactive ? host.promptTerminal : null;

    if (!interactive) {
      host.writeln('$message $seconds seconds...');
      await Future<void>.delayed(Duration(seconds: seconds));
    } else {
      await Program(
        CountdownModel(
          duration: Duration(seconds: seconds),
          message: message,
        ),
        options: [promptProgramOptions],
        terminal: terminal!,
      ).run();
    }

    await onComplete?.call();
    return true;
  }

  /// Iterates over values while updating an inline progress bar.
  Iterable<T> progressIterate<T>(
    Iterable<T> iterable, {
    int? max,
    bool clearOnDone = false,
  }) sync* {
    final total = max ?? (iterable is List<T> ? iterable.length : 0);
    if (!supportsInteractiveConsole(
      host.interactive,
      () => host.promptTerminal,
    )) {
      // Explicit non-interactive mode keeps the existing silent pass-through.
      // An interactive console whose output is a pipe/redirect gets plain
      // milestone lines instead of cursor-controlled progress updates.
      if (!host.interactive || clearOnDone) {
        yield* iterable;
        return;
      }
      final safeTotal = total > 0 ? total : 0;
      final milestone = safeTotal > 0
          ? ((safeTotal / 10).ceil()).clamp(1, safeTotal)
          : 10;
      var current = 0;
      for (final item in iterable) {
        yield item;
        current++;
        if (safeTotal > 0) {
          if (current % milestone == 0 || current == safeTotal) {
            final percent = ((current / safeTotal) * 100).round();
            host.writeln('${_muted('$current/$safeTotal')} $percent%');
          }
        } else if (current % milestone == 0) {
          host.writeln(_muted('$current items'));
        }
      }
      if (safeTotal > 0 &&
          current > 0 &&
          current < safeTotal &&
          current % milestone != 0) {
        final percent = ((current / safeTotal) * 100).round();
        host.writeln('${_muted('$current/$safeTotal')} $percent%');
      } else if (safeTotal == 0 && current > 0 && current % milestone != 0) {
        host.writeln(_muted('$current items'));
      }
      return;
    }

    final terminal = host.promptTerminal;
    final config = RenderConfig(
      terminalWidth: terminal.width,
      colorProfile: host.renderConfig.colorProfile,
      hasDarkBackground: host.renderConfig.hasDarkBackground,
    );
    final renderer = createInlineAnimationRenderer(terminal)..initialize();

    void renderProgress(int current) {
      renderer.render(
        ProgressBarComponent(
          current: current,
          total: total,
          renderConfig: config,
        ).render(),
      );
    }

    terminal.hideCursor();
    try {
      var current = 0;
      renderProgress(current);
      for (final item in iterable) {
        yield item;
        renderProgress(++current);
      }

      if (clearOnDone) {
        renderer.clear();
      } else {
        // The renderer already terminated the progress row; keep the trailing
        // blank line the hand-rolled writer used to add via `terminal.writeln`.
        host.newLine();
      }
    } finally {
      renderer.dispose();
      terminal.showCursor();
    }
  }

  void _appendSkippedSteps(
    List<(String name, FutureOr<void> Function() action)> steps, {
    required int after,
    required int total,
    required int numberWidth,
    required List<String> skipped,
  }) {
    for (var index = after + 1; index < steps.length; index++) {
      final name = steps[index].$1;
      skipped.add(name);
      final number = (index + 1).toString().padLeft(numberWidth);
      host.writeln(
        '  ${_muted('[$number/$total]')} ${_muted(name)} ${_muted('${PaginationDots.inactive} skipped')}',
      );
    }
  }

  /// Runs an operation while displaying a spinner or a plain fallback.
  Future<T> spin<T>(
    String message, {
    required FutureOr<T> Function() run,
    Spinner spinner = Spinners.miniDot,
    bool clearOnDone = false,
    bool showResult = true,
    String? doneMessage,
  }) async {
    final interactive = supportsInteractiveConsole(
      host.interactive,
      () => host.promptTerminal,
    );
    if (!interactive) {
      final plainStatus = host.interactive && !clearOnDone;
      if (!clearOnDone) host.write('$message ');
      final watch = Stopwatch()..start();
      var lineOpen = !clearOnDone;
      Timer? statusTimer;
      if (plainStatus) {
        statusTimer = Timer.periodic(plainStatusInterval, (_) {
          final elapsed = _muted(formatConsoleDuration(watch.elapsed));
          if (lineOpen) {
            host.writeln(elapsed);
            lineOpen = false;
          } else {
            host.writeln('$message $elapsed');
          }
        });
      }
      try {
        final result = await run();
        watch.stop();
        statusTimer?.cancel();
        if (doneMessage != null && !clearOnDone) {
          host.writeln(lineOpen ? doneMessage : '$message $doneMessage');
        } else if (showResult && !clearOnDone) {
          final completion =
              '${_styleFor('success').render(StatusChars.check)}${_muted(' ${formatConsoleDuration(watch.elapsed)}')}';
          host.writeln(lineOpen ? completion : '$message $completion');
        } else if (!clearOnDone) {
          host.writeln(lineOpen ? '' : message);
        }
        return result;
      } catch (_) {
        watch.stop();
        statusTimer?.cancel();
        if (showResult && !clearOnDone) {
          final completion =
              '${_styleFor('error').render(StatusChars.cross)}${_muted(' ${formatConsoleDuration(watch.elapsed)}')}';
          host.writeln(lineOpen ? completion : '$message $completion');
        } else if (!clearOnDone) {
          host.writeln(lineOpen ? '' : message);
        }
        rethrow;
      }
    }

    return InlineAnimation(terminal: host.promptTerminal).spin(
      message: message,
      task: run,
      spinner: spinner,
      clearOnDone: clearOnDone,
      doneMessage: doneMessage,
      successMessage: doneMessage == null && showResult && !clearOnDone
          ? (_, elapsed) =>
                '${_styleFor('success').render(StatusChars.check)} $message ${_muted(formatConsoleDuration(elapsed))}'
          : null,
      failureMessage: showResult && !clearOnDone
          ? (_, elapsed) =>
                '${_styleFor('error').render(StatusChars.cross)} $message ${_muted(formatConsoleDuration(elapsed))}'
          : null,
    );
  }

  /// Runs an operation with an inline progress callback.
  Future<T> progress<T>(
    String message, {
    required FutureOr<T> Function(void Function(double) setProgress) run,
    bool clearOnDone = false,
    String? doneMessage,
  }) async {
    final interactive = supportsInteractiveConsole(
      host.interactive,
      () => host.promptTerminal,
    );
    if (!interactive) {
      final plainStatus = host.interactive && !clearOnDone;
      final watch = Stopwatch()..start();
      var latestProgress = 0.0;
      var lastReportedPercent = 0;
      var lastReportElapsed = Duration.zero;
      var lineOpen = !clearOnDone;
      if (!clearOnDone) host.write('$message ');
      void reportStatus() {
        final percent = (latestProgress * 100).round();
        final elapsed = watch.elapsed;
        final status =
            '${_muted('$percent%')} ${_muted(formatConsoleDuration(elapsed))}';
        if (lineOpen) {
          host.writeln(status);
          lineOpen = false;
        } else {
          host.writeln('$message $status');
        }
        lastReportedPercent = percent;
        lastReportElapsed = elapsed;
      }

      Timer? statusTimer;
      if (plainStatus) {
        statusTimer = Timer.periodic(plainStatusInterval, (_) {
          reportStatus();
        });
      }
      try {
        final result = await run((value) {
          latestProgress = value.clamp(0.0, 1.0);
          if (!plainStatus) return;
          final percent = (latestProgress * 100).round();
          final elapsed = watch.elapsed;
          final progressed =
              percent >= 10 && percent - lastReportedPercent >= 10;
          final due = elapsed - lastReportElapsed >= plainStatusInterval;
          if (progressed || due) reportStatus();
        });
        watch.stop();
        statusTimer?.cancel();
        if (!clearOnDone) {
          if (doneMessage != null) {
            host.writeln(lineOpen ? doneMessage : '$message $doneMessage');
          } else if (lineOpen) {
            if (plainStatus) {
              latestProgress = 1.0;
              reportStatus();
            } else {
              host.writeln();
            }
          } else if (plainStatus && latestProgress < 1.0) {
            latestProgress = 1.0;
            reportStatus();
          }
        }
        return result;
      } catch (_) {
        watch.stop();
        statusTimer?.cancel();
        if (!clearOnDone && lineOpen) {
          host.writeln();
        }
        rethrow;
      }
    }

    return InlineAnimation(terminal: host.promptTerminal).progress(
      message: message,
      task: run,
      clearOnDone: clearOnDone,
      doneMessage: doneMessage,
    );
  }

  String _muted(String text) => _styleFor('muted').render(text);

  Style _baseStyle() => host.renderConfig.configureStyle(Style());

  String _taskStatus(TaskResult result) {
    final (role, fallback, label) = switch (result) {
      TaskResult.success => ('success', Colors.success, 'DONE'),
      TaskResult.skipped => ('warning', Colors.warning, 'SKIPPED'),
      TaskResult.failure => ('error', Colors.error, 'FAIL'),
    };
    final style =
        host.getStyle(role) ??
        (host.renderConfig.configureStyle(Style())
          ..bold()
          ..foreground(fallback));
    return style.render(label);
  }

  Style _styleFor(String role) {
    final themed = switch (role) {
      'success' => host.componentTheme.successStyle(host.renderConfig),
      'error' => host.componentTheme.errorStyle(host.renderConfig),
      _ => host.componentTheme.mutedStyle(host.renderConfig),
    };
    return resolveConsoleComponentStyle(themed, host.getStyle(role));
  }
}

/// Frame cadence for the animated task line (~120ms per spinner step).
const int _taskAnimationFps = 8;

final class _TaskAnimationState {
  _TaskAnimationState({
    required this.prefix,
    required this.descriptionText,
    required this.width,
    required this.clearOnDone,
    required this.watch,
    required this.ticker,
  });

  final String prefix;
  final String descriptionText;
  final int width;
  final bool clearOnDone;
  final Stopwatch watch;

  /// Phase ticker driving spinner advance; [tick] derives from its motion.
  final MotionTicker ticker;

  int get tick => (ticker.motion.value * _taskAnimationFps).floor();
  bool done = false;
  TaskResult result = TaskResult.success;
  Object? error;
  StackTrace? stack;
}

final class _TaskDoneMsg extends Msg {
  const _TaskDoneMsg(this.result);
  final TaskResult result;
}

final class _TaskFailedMsg extends Msg {
  const _TaskFailedMsg(this.error, this.stack);
  final Object error;
  final StackTrace stack;
}


