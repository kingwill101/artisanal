/// How often plain (non-TTY) spinner/progress output emits a status line.
///
/// Non-TTY output cannot redraw a line in place with cursor controls, so
/// long-running operations write elapsed/progress snapshots at this interval.
const Duration plainStatusInterval = Duration(seconds: 1);

/// Formats a short elapsed duration for console activity output.
String formatConsoleDuration(Duration duration) {
  final milliseconds = duration.inMilliseconds;
  if (milliseconds < 1000) return '${milliseconds}ms';
  final seconds = milliseconds / 1000;
  return '${seconds.toStringAsFixed(seconds < 10 ? 1 : 0)}s';
}
