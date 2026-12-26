import '../terminal/program_status.dart';
import 'console.dart';

/// Sends one desktop notification for a program status transition.
///
/// The default sender uses [Console.notify]. Tests and hosts can inject a
/// fake sender to avoid native notification commands.
typedef ProgramStatusNotificationSender = Future<bool> Function(
  String title, {
  String body,
});

/// Emits rate-limited desktop notifications for status transitions.
///
/// Call [update] after applying reports to a [ProgramStatusStore]. Only
/// transitions into [ProgramStatusState.blocked], [ProgramStatusState.done],
/// or [ProgramStatusState.error] notify; unchanged records and non-terminal
/// states never notify. Duplicate `(id, state)` notifications are throttled
/// within [minimumInterval] along with all other notifications, using [_now]
/// as the injectable clock.
///
/// {@category IO}
final class ProgramStatusNotifier {
  /// Creates a notifier with an optional clock, interval, and sender.
  ProgramStatusNotifier({
    DateTime Function()? now,
    this.minimumInterval = const Duration(seconds: 30),
    ProgramStatusNotificationSender? sender,
  }) : assert(!minimumInterval.isNegative),
       _now = now ?? DateTime.now,
       _sender = sender ?? _sendWithConsole;

  /// Minimum time between notifications on this notifier.
  final Duration minimumInterval;

  final DateTime Function() _now;
  final ProgramStatusNotificationSender _sender;
  final Map<String?, ProgramStatusState> _states =
      <String?, ProgramStatusState>{};
  final Map<(String?, ProgramStatusState), DateTime> _notifiedAt =
      <(String?, ProgramStatusState), DateTime>{};
  DateTime? _lastNotificationAt;

  /// Clears remembered states and rate-limit timestamps.
  void reset() {
    _states.clear();
    _notifiedAt.clear();
    _lastNotificationAt = null;
  }

  /// Diffs [store] against the previous snapshot and sends due notifications.
  ///
  /// Returns the number of notifications the sender accepted. Failed sends
  /// still consume the rate-limit slot so a broken native command is not
  /// retried on every report.
  Future<int> update(ProgramStatusStore store) async {
    final now = _now();
    final records = store.records;
    final nextStates = <String?, ProgramStatusState>{
      for (final record in records) record.id: record.state,
    };

    final candidates = <ProgramStatusRecord>[];
    for (final record in records) {
      if (_states[record.id] == record.state) continue;
      if (!_notifiable(record.state)) continue;
      final key = (record.id, record.state);
      final lastFor = _notifiedAt[key];
      if (lastFor != null && now.difference(lastFor) < minimumInterval) {
        continue;
      }
      candidates.add(record);
    }

    _states
      ..clear()
      ..addAll(nextStates);

    var sent = 0;
    for (final record in candidates) {
      final last = _lastNotificationAt;
      if (last != null && now.difference(last) < minimumInterval) {
        // The first notification consumed the shared rate-limit window.
        break;
      }
      var delivered = false;
      try {
        delivered = await _sender(_titleFor(record), body: _bodyFor(record));
      } catch (_) {
        delivered = false;
      }
      _notifiedAt[(record.id, record.state)] = now;
      _lastNotificationAt = now;
      if (delivered) sent++;
    }
    return sent;
  }

  static bool _notifiable(ProgramStatusState state) =>
      state == ProgramStatusState.blocked ||
      state == ProgramStatusState.done ||
      state == ProgramStatusState.error;

  static String _titleFor(ProgramStatusRecord record) =>
      record.title ??
      record.effectiveApp ??
      record.app ??
      record.id ??
      'Program status';

  static String _bodyFor(ProgramStatusRecord record) {
    final message = record.msg;
    if (message != null && message.isNotEmpty) return message;
    final progress = record.progress;
    if (progress != null) return '${record.state.name} $progress%';
    return record.state.name;
  }

  static Future<bool> _sendWithConsole(String title, {String body = ''}) =>
      Console().notify(title, body: body);
}
