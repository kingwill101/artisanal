import 'dart:async';

import 'console_backend.dart';
import 'console_defaults_platform.dart';

/// Process-wide defaults for `Console`'s implicit I/O.
///
/// When a [Console] is constructed without `out`, `err`, `outRaw`, `errRaw`,
/// or `readLine` callbacks, those operations route through
/// [ConsoleDefaults.backend]. Native platforms default to real process stdio;
/// browsers and WebAssembly default to the no-op/EOF [ConsoleBackend] base.
///
/// Set [backend] before creating or using a `Console()` to install a custom
/// backend (for example, one that captures output and supplies scripted
/// answers), and restore the previous value when finished.
///
/// {@category Core}
final class ConsoleDefaults {
  ConsoleDefaults._();

  static final _key = Object();
  static final _default = ConsoleDefaults._()
    .._backend = createDefaultConsoleBackend();
  late ConsoleBackend _backend;
  int? _terminalWidth;

  static ConsoleDefaults get _current =>
      Zone.current[_key] as ConsoleDefaults? ?? _default;

  /// Backend used by new consoles in the current scope.
  static ConsoleBackend get backend => _current._backend;
  static set backend(ConsoleBackend value) => _current._backend = value;

  /// Terminal width used by new consoles in the current scope when they
  /// do not pass an explicit width (null → the console's own default).
  ///
  /// Embedded hosts use this to size formatted output (alert boxes,
  /// tables, dotted leaders) to their pane instead of the wide default.
  static int? get terminalWidth => _current._terminalWidth;
  static set terminalWidth(int? value) => _current._terminalWidth = value;

  /// Runs [body] and its asynchronous descendants with a local [backend]
  /// (and an optional ambient [terminalWidth] for new consoles).
  static T runWithBackend<T>(ConsoleBackend backend, T Function() body, {int? terminalWidth}) =>
      runZoned(
        body,
        zoneValues: {
          _key: ConsoleDefaults._()
            .._backend = backend
            .._terminalWidth = terminalWidth,
        },
      );
}
