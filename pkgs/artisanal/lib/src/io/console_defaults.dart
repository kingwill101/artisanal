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

  /// Backend used by `Console()` for operations without explicit callbacks.
  static ConsoleBackend backend = createDefaultConsoleBackend();
}
