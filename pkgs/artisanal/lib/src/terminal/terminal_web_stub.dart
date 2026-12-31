/// Non-web fallback for the browser terminal implementation.
library;

import 'terminal_base.dart';

/// Web-safe API stub for the native stdio terminal implementation.
///
/// This variant is selected when `dart.library.js_interop` is unavailable, so
/// platforms that compile the web stub without a browser DOM keep the previous
/// in-memory [StringTerminal] behavior.
class StdioTerminal extends StringTerminal {
  /// Creates a stub terminal on platforms without `dart:io`.
  StdioTerminal({Object? stdout, Object? stdin, void Function(String)? output});
}
