/// App-local scanner spinner controller for the OpenCode footer.
///
/// Deliberately not a framework API: the widget framework's spinner is
/// [SpinnerIndicator]; apps that need a listenable frame string (e.g. to
/// render it inside a `ValueListenableBuilder` in chrome that also checks
/// `isRunning`) can keep this small timer-based notifier locally.
library;

import 'dart:async';

import 'package:artisanal/runtime.dart' show Spinner;
import 'package:listen/listen.dart' show ValueNotifier;

/// Cycles through [spinner] frames on a periodic timer.
class ScannerController extends ValueNotifier<String> {
  /// Creates a controller that animates [spinner] (auto-starts by default).
  ScannerController(this.spinner, {bool autoStart = true})
    : super(spinner.frames.first) {
    if (autoStart) _start();
  }

  /// The spinner animation being driven.
  final Spinner spinner;

  int _frame = 0;
  Timer? _timer;

  /// Whether the animation is currently running.
  bool get isRunning => _timer != null;

  /// Starts or restarts the animation from the first frame.
  void start() {
    _frame = 0;
    value = spinner.frames.first;
    _start();
  }

  /// Stops the animation.
  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  void _start() {
    _timer?.cancel();
    _timer = Timer.periodic(spinner.fps, (_) => _advance());
  }

  void _advance() {
    _frame = (_frame + 1) % spinner.frames.length;
    value = spinner.frames[_frame];
  }

  @override
  void dispose() {
    stop();
    super.dispose();
  }
}
