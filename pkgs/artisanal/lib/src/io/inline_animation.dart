import 'dart:async';

import '../style/color.dart';
import '../style/style.dart';
import '../style/chars.dart';
import '../terminal/terminal.dart';
import '../tui/bubbles/components/base.dart';
import '../tui/bubbles/spinner.dart';
import '../tui/cmd.dart';
import '../tui/msg.dart';
import 'console_format.dart';
import 'inline_program.dart';

/// Result metadata for an inline animation operation.
///
/// This value remains available for callers that want to describe an
/// operation's result separately from the convenience methods on
/// [InlineAnimation].
class InlineAnimationResult<T> {
  /// Creates an inline animation result.
  const InlineAnimationResult({
    required this.value,
    required this.duration,
    this.error,
  });

  /// The operation's value, or null when it did not produce one.
  final T? value;

  /// How long the operation took.
  final Duration duration;

  /// The operation error, if any.
  final Object? error;

  /// Whether the operation completed without an error.
  bool get success => error == null;
}

/// Lightweight inline animation runner.
///
/// Provides spinner and progress animations that run inline in the terminal.
/// On cursor-capable terminals each animation runs as a nested inline TEA
/// program rendered through the inline renderer; plain terminals keep the
/// line-based fallback. Animations can optionally disappear after completion.
///
/// ## Features
///
/// - **Spinner animations**: Show a spinner while a task runs
/// - **Progress bars**: Show progress for iterative or async operations
/// - **Clear on done**: Optionally remove animation after completion
/// - **Custom done messages**: Replace animation with a completion message
///
/// ## Example
///
/// ```dart
/// final animation = InlineAnimation(terminal: terminal);
///
/// // Spinner that disappears after task completes
/// final result = await animation.spin(
///   message: 'Loading...',
///   task: () => fetchData(),
///   clearOnDone: true,
/// );
///
/// // Spinner with completion message
/// await animation.spin(
///   message: 'Processing...',
///   task: () => processFiles(),
///   doneMessage: '✓ Done',
/// );
///
/// // Progress bar
/// await animation.progress(
///   message: 'Downloading',
///   task: (setProgress) async {
///     for (var i = 0; i <= 100; i++) {
///       await Future.delayed(Duration(milliseconds: 50));
///       setProgress(i / 100);
///     }
///   },
/// );
/// ```
class InlineAnimation {
  /// Creates an inline animation runner.
  InlineAnimation({required this.terminal, this.renderConfig});

  /// The terminal to render to.
  final Terminal terminal;

  /// Optional render configuration retained for backwards compatibility.
  ///
  /// The animation currently derives its rendering behavior from [terminal].
  @Deprecated('InlineAnimation derives rendering behavior from terminal.')
  final RenderConfig? renderConfig;

  /// Whether the terminal cannot redraw inline animations with cursor moves.
  ///
  /// Reuses the terminal capability probes instead of environment checks.
  /// When true, spinner/progress output is emitted as plain status lines with
  /// newlines and no cursor positioning or line-clearing sequences.
  bool get _plainOutput => !terminal.supportsAnsi || !terminal.isTerminal;

  String _plainProgress(String message, int percent, Duration elapsed) {
    final status = '$percent% ${formatConsoleDuration(elapsed)}';
    return message.isEmpty ? status : '$message $status';
  }

  /// Runs a spinner animation while executing a task.
  ///
  /// The spinner animates until the [task] completes. By default, the final
  /// frame remains visible. Set [clearOnDone] to true to remove the spinner
  /// after completion, or provide a [doneMessage] to replace it.
  ///
  /// Parameters:
  /// - [message]: Text to display next to the spinner
  /// - [task]: Async function to execute
  /// - [spinner]: Spinner animation to use (default: miniDot)
  /// - [clearOnDone]: If true, clear the line after completion
  /// - [doneMessage]: Optional message to show after completion
  /// - [errorMessage]: Optional message to show on error (uses doneMessage format)
  ///
  /// Returns the result of [task].
  ///
  /// Throws if [task] throws, after cleaning up the animation.
  Future<T> spin<T>({
    required String message,
    required FutureOr<T> Function() task,
    Spinner spinner = Spinners.miniDot,
    bool clearOnDone = false,
    String? doneMessage,
    String? errorMessage,
    String Function(T value, Duration elapsed)? successMessage,
    String Function(Object error, Duration elapsed)? failureMessage,
  }) async {
    final frames = spinner.frames;
    if (frames.isEmpty) {
      // No animation frames, just run the task
      return await task();
    }
    if (_plainOutput) {
      return _spinPlain(
        message: message,
        task: task,
        clearOnDone: clearOnDone,
        doneMessage: doneMessage,
        errorMessage: errorMessage,
        successMessage: successMessage,
        failureMessage: failureMessage,
      );
    }

    final state = _SpinAnimationState(
      frames: frames,
      message: message,
    );
    Cmd tick() => Cmd.tick(spinner.fps, (_) => const _SpinTickMsg());
    String runningView() => _spinnerText(
      frames[state.frameIndex],
      message,
      state.elapsed,
    );

    final program = InlineAnimationProgram<_SpinAnimationState>(
      terminal: terminal,
      state: state,
      init: (_) => Cmd.batch([
        Cmd.perform<T>(
          () async {
            // Let the program paint its initial frame before a fast task
            // completes; the previous animation always rendered one frame
            // synchronously before awaiting the task.
            await Future<void>.delayed(Duration.zero);
            state.watch.start();
            try {
              return await task();
            } finally {
              state.watch.stop();
            }
          },
          onSuccess: _InlineDoneMsg<T>.new,
          onError: (error, stack) => _InlineErrorMsg(error, stack),
        ),
        tick(),
      ]),
      update: (current, msg) {
        switch (msg) {
          case _SpinTickMsg():
            if (current.done) return (current, null);
            current
              ..frameIndex = (current.frameIndex + 1) % frames.length
              ..elapsed = current.watch.elapsed;
            return (current, tick());
          case _InlineDoneMsg<T>(:final value):
            if (current.done) return (current, null);
            final elapsed = current.watch.elapsed;
            current
              ..done = true
              ..resultValue = value;
            if (clearOnDone && doneMessage == null) {
              current.finalView = '';
            } else if (successMessage != null || doneMessage != null) {
              current.finalView =
                  successMessage?.call(value, elapsed) ?? doneMessage!;
            } else {
              current.finalView = runningView();
            }
            return (current, quitAfterFrame());
          case _InlineErrorMsg(:final error, :final stack):
            if (current.done) return (current, null);
            final elapsed = current.watch.elapsed;
            current
              ..done = true
              ..error = error
              ..stack = stack;
            if (clearOnDone &&
                failureMessage == null &&
                errorMessage == null &&
                doneMessage == null) {
              current.finalView = '';
            } else if (failureMessage != null || errorMessage != null) {
              current.finalView =
                  failureMessage?.call(error, elapsed) ?? errorMessage!;
            } else if (doneMessage != null) {
              current.finalView = doneMessage;
            } else {
              current.finalView = runningView();
            }
            return (current, quitAfterFrame());
          default:
            return (current, null);
        }
      },
      view: (current) => current.done
          ? current.finalView!
          : _spinnerText(
              frames[current.frameIndex],
              message,
              current.elapsed,
            ),
    );

    terminal.hideCursor();
    try {
      await program.run();
    } finally {
      terminal.showCursor();
    }
    if (state.error != null) {
      Error.throwWithStackTrace(
        state.error!,
        state.stack ?? StackTrace.current,
      );
    }
    return state.resultValue as T;
  }

  /// Clears the current line, homing the cursor first: clearing alone
  /// leaves the cursor at the end of the previous frame, so a following
  /// done-message would start mid-line (and wrap at narrow widths).
  void _clearLineHome() {
    terminal.cursorToColumn(1);
    terminal.clearLine();
  }

  String _spinnerText(String frame, String message, Duration elapsed) {
    final elapsedStr = formatConsoleDuration(elapsed);
    return '$frame $message ${Style().dim().render(elapsedStr)}';
  }

  Future<T> _spinPlain<T>({
    required String message,
    required FutureOr<T> Function() task,
    required bool clearOnDone,
    String? doneMessage,
    String? errorMessage,
    String Function(T value, Duration elapsed)? successMessage,
    String Function(Object error, Duration elapsed)? failureMessage,
  }) async {
    final watch = Stopwatch()..start();
    Timer? timer;
    if (!clearOnDone) {
      timer = Timer.periodic(plainStatusInterval, (_) {
        terminal.writeln('$message ${formatConsoleDuration(watch.elapsed)}');
      });
    }
    try {
      final result = await task();
      watch.stop();
      timer?.cancel();
      if (clearOnDone && doneMessage == null) {
        // Plain equivalent of clearing the spinner line: emit nothing.
      } else if (successMessage != null || doneMessage != null) {
        terminal.writeln(
          successMessage?.call(result, watch.elapsed) ?? doneMessage!,
        );
      } else {
        terminal.writeln('$message ${formatConsoleDuration(watch.elapsed)}');
      }
      return result;
    } catch (error) {
      watch.stop();
      timer?.cancel();
      if (clearOnDone &&
          failureMessage == null &&
          errorMessage == null &&
          doneMessage == null) {
        // Plain equivalent of clearing the spinner line: emit nothing.
      } else if (failureMessage != null || errorMessage != null) {
        terminal.writeln(
          failureMessage?.call(error, watch.elapsed) ?? errorMessage!,
        );
      } else if (doneMessage != null) {
        terminal.writeln(doneMessage);
      } else {
        terminal.writeln('$message ${formatConsoleDuration(watch.elapsed)}');
      }
      rethrow;
    }
  }

  /// Runs a progress bar animation while executing a task.
  ///
  /// The [task] receives a callback to update progress (0.0 to 1.0).
  ///
  /// Parameters:
  /// - [message]: Text to display with the progress bar
  /// - [task]: Async function that receives a progress updater
  /// - [clearOnDone]: If true, clear the line after completion
  /// - [doneMessage]: Optional message to show after completion
  /// - [width]: Width of the progress bar (default: auto-fit to terminal)
  ///
  /// Returns the result of [task].
  Future<T> progress<T>({
    required String message,
    required FutureOr<T> Function(void Function(double progress) setProgress)
    task,
    bool clearOnDone = false,
    String? doneMessage,
    int? width,
  }) async {
    if (_plainOutput) {
      return _progressPlain(
        message: message,
        task: task,
        clearOnDone: clearOnDone,
        doneMessage: doneMessage,
      );
    }

    // Calculate bar width to fit terminal
    // Format: "message [====] 100% 1.2s"
    // Reserve: message + space + brackets (2) + space + "100%" (4) + space + "999ms" (5) + buffer
    final termWidth = terminal.width;
    final reserved = message.length + 1 + 2 + 1 + 4 + 1 + 6;
    final barWidth = width ?? (termWidth - reserved).clamp(10, 40);

    final state = _ProgressAnimationState(
      message: message,
      barWidth: barWidth,
    );
    late final InlineAnimationProgram<_ProgressAnimationState> program;

    void updateProgress(double progress) {
      program.send(
        _ProgressUpdateMsg(progress.clamp(0.0, 1.0), state.watch.elapsed),
      );
    }

    String runningView() => _progressText(
      message,
      state.progress,
      state.elapsed,
      barWidth,
    );

    program = InlineAnimationProgram<_ProgressAnimationState>(
      terminal: terminal,
      state: state,
      init: (_) => Cmd.perform<T>(
        () async {
          // Let the program paint its initial frame before a fast task
          // completes; the previous animation always rendered one frame
          // synchronously before awaiting the task.
          await Future<void>.delayed(Duration.zero);
          state.watch.start();
          try {
            return await task(updateProgress);
          } finally {
            state.watch.stop();
          }
        },
        onSuccess: _InlineDoneMsg<T>.new,
        onError: (error, stack) => _InlineErrorMsg(error, stack),
      ),
      update: (current, msg) {
        switch (msg) {
          case _ProgressUpdateMsg(:final progress, :final elapsed):
            if (current.done) return (current, null);
            current
              ..progress = progress
              ..elapsed = elapsed;
            return (current, null);
          case _InlineDoneMsg<T>(:final value):
            if (current.done) return (current, null);
            current
              ..done = true
              ..resultValue = value;
            if (clearOnDone && doneMessage == null) {
              current.finalView = '';
            } else if (doneMessage != null) {
              current.finalView = doneMessage;
            } else {
              current
                ..progress = 1.0
                ..elapsed = current.watch.elapsed
                ..finalView = _progressText(
                  message,
                  1.0,
                  current.elapsed,
                  barWidth,
                );
            }
            return (current, quitAfterFrame());
          case _InlineErrorMsg(:final error, :final stack):
            if (current.done) return (current, null);
            current
              ..done = true
              ..error = error
              ..stack = stack;
            if (clearOnDone && doneMessage == null) {
              current.finalView = '';
            } else if (doneMessage != null) {
              current.finalView = doneMessage;
            } else {
              current.finalView = runningView();
            }
            return (current, quitAfterFrame());
          default:
            return (current, null);
        }
      },
      view: (current) => current.done ? current.finalView! : runningView(),
    );

    terminal.hideCursor();
    try {
      await program.run();
    } finally {
      terminal.showCursor();
    }
    if (state.error != null) {
      Error.throwWithStackTrace(
        state.error!,
        state.stack ?? StackTrace.current,
      );
    }
    return state.resultValue as T;
  }

  String _progressText(
    String message,
    double progress,
    Duration elapsed,
    int width,
  ) {
    final percent = (progress * 100).round();
    final filled = (progress * width).round();
    final empty = width - filled;

    final bar = '[${Style().bold().render('=' * filled)}${' ' * empty}]';
    final elapsedStr = formatConsoleDuration(elapsed);
    return '$message $bar $percent% ${Style().dim().render(elapsedStr)}';
  }

  void _renderProgressFrame(
    String message,
    double progress,
    Duration elapsed,
    int width,
  ) {
    // Move to start of line, write content, then clear any leftover chars.
    // This avoids the flash caused by clearLine() which clears before writing.
    terminal.cursorToColumn(1);
    terminal.write(_progressText(message, progress, elapsed, width));
    terminal.clearLineToEnd();
  }

  Future<T> _progressPlain<T>({
    required String message,
    required FutureOr<T> Function(void Function(double progress) setProgress)
    task,
    required bool clearOnDone,
    String? doneMessage,
  }) async {
    var currentProgress = 0.0;
    var lastReportedPercent = 0;
    final watch = Stopwatch()..start();

    void reportStatus(double progress) {
      final percent = (progress * 100).round();
      terminal.writeln(_plainProgress(message, percent, watch.elapsed));
      lastReportedPercent = percent;
    }

    Timer? timer;
    if (!clearOnDone) {
      timer = Timer.periodic(plainStatusInterval, (_) {
        reportStatus(currentProgress);
      });
    }
    try {
      final result = await task((progress) {
        currentProgress = progress.clamp(0.0, 1.0);
        if (clearOnDone) return;
        final percent = (currentProgress * 100).round();
        if (percent >= 10 &&
            percent < 100 &&
            percent - lastReportedPercent >= 10) {
          reportStatus(currentProgress);
        }
      });
      watch.stop();
      timer?.cancel();
      if (clearOnDone && doneMessage == null) {
        // Plain equivalent of clearing the progress line: emit nothing.
      } else if (doneMessage != null) {
        terminal.writeln(doneMessage);
      } else {
        terminal.writeln(_plainProgress(message, 100, watch.elapsed));
      }
      return result;
    } catch (_) {
      watch.stop();
      timer?.cancel();
      if (clearOnDone && doneMessage == null) {
        // Plain equivalent of clearing the progress line: emit nothing.
      } else if (doneMessage != null) {
        terminal.writeln(doneMessage);
      } else {
        final percent = (currentProgress * 100).round();
        terminal.writeln(_plainProgress(message, percent, watch.elapsed));
      }
      rethrow;
    }
  }

  /// Iterates over items while showing a progress bar.
  ///
  /// This is a synchronous generator that yields items from [items] while
  /// updating a progress bar.
  ///
  /// Parameters:
  /// - [items]: Items to iterate over
  /// - [message]: Optional message to display
  /// - [total]: Total count (if items doesn't have a length)
  /// - [clearOnDone]: If true, clear the progress bar after iteration
  /// - [doneMessage]: Optional message to show after completion
  /// - [width]: Width of the progress bar (default: auto-fit to terminal)
  ///
  /// Yields each item from [items].
  Iterable<T> progressIterate<T>(
    Iterable<T> items, {
    String? message,
    int? total,
    bool clearOnDone = false,
    String? doneMessage,
    int? width,
  }) sync* {
    final itemList = items is List<T> ? items : items.toList();
    final count = total ?? itemList.length;
    if (count == 0) return;

    if (_plainOutput) {
      final milestone = ((count / 10).ceil()).clamp(1, count);
      final msg = message ?? '';
      final watch = Stopwatch()..start();
      var current = 0;
      for (final item in itemList) {
        yield item;
        current++;
        if (!clearOnDone && (current % milestone == 0 || current == count)) {
          final percent = ((current / count) * 100).round();
          terminal.writeln(_plainProgress(msg, percent, watch.elapsed));
        }
      }
      watch.stop();
      if (doneMessage != null) {
        terminal.writeln(doneMessage);
      }
      return;
    }

    // Calculate bar width to fit terminal
    // Format: "message [====] 100% 1.2s"
    // Reserve: message + space + brackets (2) + space + "100%" (4) + space + "999ms" (5) + buffer
    final msg = message ?? '';
    final termWidth = terminal.width;
    final reserved = msg.length + 1 + 2 + 1 + 4 + 1 + 6;
    final barWidth = width ?? (termWidth - reserved).clamp(10, 40);

    final watch = Stopwatch()..start();
    var current = 0;

    terminal.hideCursor();

    try {
      for (final item in itemList) {
        final progress = count > 0 ? current / count : 0.0;
        _renderProgressFrame(msg, progress, watch.elapsed, barWidth);

        yield item;
        current++;
      }

      watch.stop();

      // Handle completion
      if (clearOnDone && doneMessage == null) {
        _clearLineHome();
      } else if (doneMessage != null) {
        _clearLineHome();
        terminal.writeln(doneMessage);
      } else {
        // Render final 100% state
        _renderProgressFrame(msg, 1.0, watch.elapsed, barWidth);
        terminal.writeln();
      }
    } finally {
      terminal.showCursor();
    }
  }

  /// Runs multiple tasks sequentially with a spinner for each.
  ///
  /// Each task is displayed with its message and a spinner. Results are
  /// collected and returned as a list.
  ///
  /// Parameters:
  /// - [tasks]: List of (message, task) pairs to execute
  /// - [spinner]: Spinner animation to use
  /// - [clearOnDone]: If true, clear each task's line after completion
  /// - [showCheckmarks]: If true, show ✓/✗ for each completed task
  ///
  /// Returns list of results from all tasks.
  Future<List<T>> spinAll<T>({
    required List<(String message, FutureOr<T> Function() task)> tasks,
    Spinner spinner = Spinners.miniDot,
    bool clearOnDone = false,
    bool showCheckmarks = true,
  }) async {
    final results = <T>[];
    final check = _plainOutput
        ? StatusChars.check
        : Style().foreground(Colors.success).render(StatusChars.check);

    for (final (message, task) in tasks) {
      try {
        final result = await spin(
          message: message,
          task: task,
          spinner: spinner,
          clearOnDone: clearOnDone,
          doneMessage: showCheckmarks && !clearOnDone
              ? '$check $message'
              : null,
        );
        results.add(result);
      } catch (e) {
        if (showCheckmarks && !clearOnDone) {
          final cross = _plainOutput
              ? StatusChars.cross
              : Style().foreground(Colors.error).render(StatusChars.cross);
          if (_plainOutput) {
            terminal.writeln('$cross $message');
          } else {
            _clearLineHome();
            terminal.writeln('$cross $message');
          }
        }
        rethrow;
      }
    }

    return results;
  }
}

final class _SpinAnimationState {
  _SpinAnimationState({required this.frames, required this.message});

  final List<String> frames;
  final String message;
  final Stopwatch watch = Stopwatch();
  int frameIndex = 0;
  Duration elapsed = Duration.zero;
  bool done = false;
  String? finalView;
  Object? resultValue;
  Object? error;
  StackTrace? stack;
}

final class _ProgressAnimationState {
  _ProgressAnimationState({required this.message, required this.barWidth});

  final String message;
  final int barWidth;
  final Stopwatch watch = Stopwatch();
  double progress = 0.0;
  Duration elapsed = Duration.zero;
  bool done = false;
  String? finalView;
  Object? resultValue;
  Object? error;
  StackTrace? stack;
}

final class _SpinTickMsg extends Msg {
  const _SpinTickMsg();
}

final class _ProgressUpdateMsg extends Msg {
  const _ProgressUpdateMsg(this.progress, this.elapsed);
  final double progress;
  final Duration elapsed;
}

final class _InlineDoneMsg<T> extends Msg {
  const _InlineDoneMsg(this.value);
  final T value;
}

final class _InlineErrorMsg extends Msg {
  const _InlineErrorMsg(this.error, this.stack);
  final Object error;
  final StackTrace stack;
}
