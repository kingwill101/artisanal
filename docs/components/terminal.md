# Work with the terminal

Most applications should start with `Console`, the TUI runtime, or widgets.
Use the terminal API directly when you need cursor control, raw mode, input
events, ANSI helpers, or access to the underlying terminal dimensions.

## Quick Start

```dart run terminal id=quick_start
import 'package:artisanal/terminal.dart';

void main() {
  final terminal = StdioTerminal();
  try {
    terminal.clearScreen();
    terminal.hideCursor();
    terminal.moveCursor(1, 1);
    terminal.writeln('Hello, terminal!');
    terminal.showCursor();
    terminal.flush();
  } finally {
    terminal.dispose();
  }
}
```

## Terminal Surface

Use the `Terminal` interface for cursor movement, screen control, and writing:

```dart run terminal id=terminal_surface
import 'package:artisanal/terminal.dart';

void main() {
  final terminal = StdioTerminal();
  terminal.hideCursor();
  terminal.cursorToColumn(1);
  terminal.write('Working...');
  terminal.clearLine();
  terminal.write('Done');
  terminal.showCursor();
  terminal.flush();
  terminal.dispose();
}
```

## Raw Mode and Input

Raw mode is needed for interactive input (character-by-character, no local echo).

```dart static id=raw_mode_and_input
import 'package:artisanal/terminal.dart';

void main() {
  final terminal = StdioTerminal();
  final guard = terminal.enableRawMode();
  try {
    terminal.writeln('Press q to quit');
    while (true) {
      final byte = terminal.readByte();
      if (byte == -1) break;
      if (byte == 'q'.codeUnitAt(0)) break;
      if (Keys.isPrintable(byte)) {
        terminal.write(String.fromCharCode(byte));
      }
    }
  } finally {
    guard.restore();
    terminal.dispose();
  }
}
```

## ANSI Helpers

Use `Ansi` constants directly for simple styling:

```dart static
import 'package:artisanal/terminal.dart';
import 'dart:io';

void main() {
  stdout.write(Ansi.bold);
  stdout.write('Bold');
  stdout.write(Ansi.reset);
  stdout.writeln(' normal');
}
```

## Shared stdin stream

Some interactive workflows use the shared stdin stream. Remember to shut it down if you started it.

```dart run main id=shared_stdin_stream
import 'package:artisanal/terminal.dart';

Future<void> main() async {
  final sub = sharedStdinStream.listen((data) {
    // handle bytes
  });

  await Future<void>.delayed(const Duration(milliseconds: 200));
  await sub.cancel();
  await shutdownSharedStdinStream();
}
```

## Image Protocols (Kitty / iTerm2 / Sixel)

Artisanal includes helpers for terminal image protocols.

```dart static id=image_protocols_kitty_iterm2_sixel
import 'package:artisanal/terminal.dart';
import 'package:image/image.dart' as img;

void main() {
  final image = img.Image(width: 2, height: 1);
  image.setPixelRgba(0, 0, 255, 0, 0, 255);
  image.setPixelRgba(1, 0, 0, 255, 0, 255);

  final seq = KittyImage.encode(image, columns: 2, rows: 1);
  final terminal = StdioTerminal();
  terminal.write(seq);
  terminal.flush();
  terminal.dispose();
}
```

## Testing with StringTerminal

Use `StringTerminal` to capture output and simulate input in tests.

```dart run main
import 'package:artisanal/terminal.dart';

void main() {
  final terminal = StringTerminal();
  terminal.writeln('testing');
  terminal.simulateTyping('abc');

  print(terminal.output);
  print(terminal.operations);
}
```

## Force-killed programs (SIGTERM, SIGHUP, SIGKILL)

A TUI that enables mouse reporting (especially all-motion), the alternate
screen, or bracketed paste leaves the terminal garbled if it dies without
cleanup: every mouse move then types raw report sequences like
`35;153;73M` into the shell. `Program` handles the signals it can:

- **SIGINT** — InterruptMsg to the model (existing behavior).
- **SIGTERM** (`kill`, monitors, `timeout`) and **SIGHUP** (terminal close,
  pane kill) — the model receives an InterruptMsg, then the program quits
  on the next microtask if the model does not, restoring all applied
  terminal modes (mouse, focus reporting, bracketed paste, kitty keyboard
  flags, cursor, alternate screen) through the normal shutdown path.
  Both signal paths are installed before any terminal modes are enabled,
  and early signals during startup are latched and honored at init.
- **SIGKILL** (`kill -9`) cannot be caught by any process — this is also
  true for Bubble Tea (charmbracelet/bubbletea#945). The terminal state
  can then only be reset by whoever owns the terminal afterwards.

If your workflow involves force-killing TUIs, install a prompt hook that
resets the modes at the next shell prompt (the pattern cmux/Ghostty hosts
use). zsh:

```zsh
precmd() {
  printf '\e[?1000l\e[?1002l\e[?1003l\e[?1006l\e[?1004l\e[?2004l\e[?25h'
  # Leave the alternate screen only outside tmux/screen, whose alt-screen
  # cursor is independent of ESC 7 (leaving would jump the prompt).
  if [[ -z $TMUX && -z $STY ]]; then printf '\e7\e[?1049l'; fi
}
```

bash: put the same `printf` in `PROMPT_COMMAND`. fish: run it from
`fish_postexec`. Running `reset` in the affected terminal also recovers.

## Things to keep in mind

- Always call `dispose()` to restore cursor, raw mode, and input state.
- `enableRawMode()` is a no-op when stdin is not a TTY.
- `moveCursor()` and `cursorToColumn()` use 1-based coordinates.
- Shared stdin keeps the event loop alive; call `shutdownSharedStdinStream()` when done.

## Related guides

- [Program Status Protocol (OSC 7501)](../reference/program_status.md)
- [Choose where output goes](../concepts/renderer.md)
- [Draw directly with Ultraviolet](uv.md)
- [Build a TUI with the TEA runtime](../guides/tui.md)
