import '../terminal/terminal.dart';
import '../style/style.dart';
import '../tui/bubbles/components/base.dart';
import 'component_theme.dart';

/// Internal console capabilities needed by interactive operation helpers.
abstract interface class ConsoleOperationHost {
  /// Whether interactive operations are enabled.
  bool get interactive;

  /// Terminal used for cursor-driven inline operations.
  Terminal get promptTerminal;

  /// Current component rendering configuration.
  RenderConfig get renderConfig;

  /// Theme used by interactive components.
  ComponentTheme get componentTheme;

  /// Looks up a named semantic style override.
  Style? getStyle(String name);

  /// Writes raw output without a trailing newline.
  void write(String text);

  /// Writes one output line.
  void writeln([String line = '']);

  /// Writes one or more blank lines.
  void newLine([int count = 1]);

  /// Runs [action] with any active inline animation suspended (prints
  /// on its own line, then the frame redraws); see `Console`.
  void suspendInlineAnimation(void Function() action);

  /// Installs (or clears, with null) the inline-animation suspension
  /// and returns the previous one. Animated operations call this for
  /// the duration of their run.
  void Function(void Function() action)? setInlineAnimationSuspend(
    void Function(void Function() action)? suspend,
  );
}

/// Optional input capability for prompt hosts.
///
/// Cursor-driven prompts (select, multiselect, password, number, search,
/// table, suggest) require an interactive input stream. Hosts that expose
/// this capability can report piped/redirected stdin so prompts use their
/// plain line-mode fallback even when output is a terminal. Hosts that omit it
/// are treated as having terminal input once the console is interactive.
abstract interface class ConsoleInputTerminalHost {
  /// Whether the configured input source is attached to a terminal.
  bool get inputIsTerminal;
}

/// Internal console capabilities needed by synchronous prompts.
abstract interface class ConsolePromptHost implements ConsoleOperationHost {
  /// Reads one line from the configured input source.
  String? readConsoleLine();

  /// Reads one secret line from the configured input source.
  String? readSecretLine();

  /// Uses the configured secret reader, or returns null when none is installed.
  String? readConfiguredSecret(String prompt, {String? fallback});

  /// Writes one error line.
  void writelnErr([String line = '']);
}

/// Whether a console operation should use cursor-driven interactive output.
///
/// The terminal is resolved lazily so non-interactive consoles do not allocate
/// or inspect a terminal merely to select their plain-output fallback. Both
/// ANSI support and a real terminal are required: redirected/piped stdout can
/// report ANSI support on some platforms while still not accepting cursor
/// movement.
bool supportsInteractiveConsole(
  bool interactive,
  Terminal Function() terminal,
) {
  if (!interactive) return false;
  final resolved = terminal();
  return resolved.supportsAnsi && resolved.isTerminal;
}

/// Whether a prompt should use its cursor-driven terminal UI.
///
/// Line-mode prompts only need a readable input source, but interactive TUI
/// prompts require both an ANSI-capable output terminal and a terminal input
/// stream. The terminal probe stays lazy so non-interactive consoles never
/// allocate one.
bool supportsInteractivePrompts(
  bool interactive,
  Terminal Function() terminal, {
  required bool inputIsTerminal,
}) {
  if (!interactive || !inputIsTerminal) return false;
  return supportsInteractiveConsole(interactive, terminal);
}
