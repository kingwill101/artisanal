# Prompts


Ask questions and show progress inline in the shell, leaving the answers in
the terminal's scrollback. Artisanal offers the same shape two ways: a
`Console` prompt API for command-line programs, and standalone bubble
prompts that share one terminal for richer pickers.

## Console prompts

`Console` asks text, single- and multi-select, confirm, secret, and number
questions. On a TTY these use cursor-driven inline prompt UIs; when stdin
is piped (or stdout is not an ANSI terminal) the same calls fall back to
plain line mode — the question and numbered options print as lines and
answers are read with `readLine` — so a script can drive the same flow:

```sh
printf 'demo\n1\ny\ns3cr3t\n5\n0, 2\n' | dart run example/tui/prompts_demo.dart
```

```dart
final console = Console();
final project = console.ask(
  'Project name',
  defaultValue: 'artisanal',
  validator: (value) =>
      value.contains(' ') ? 'Project name cannot contain spaces' : null,
);
final environment = await console.selectChoice<String>(
  'Target environment',
  choices: const ['staging', 'production'],
  defaultIndex: 0,
);
final confirmed = console.confirm('Deploy now?', defaultValue: true);
```

`ask` validates with `validator` and re-prompts on invalid input (the retry
bound is `attempts`, or 3); `secret` reads without echo and throws
`StateError` when cancelled with no fallback; `confirm` never takes a `y`
that is part of a paste on the interactive path. Write the prompt UI to the
terminal you choose — pass a terminal whose output is stderr to keep stdout
clean for data a pipe reads, exactly as a full-screen app would.

## Bubble prompts on one terminal

For pickers built from bubbles, the `run*Prompt` functions in
`package:artisanal/bubbles.dart` run one prompt model on a shared terminal
and resolve with the answer, or `null` when cancelled:

```dart run main id=prompt_flow
import 'package:artisanal/bubbles.dart';
import 'package:artisanal/terminal.dart';

Future<void> main() async {
  final terminal = StdioTerminal();
  final project = await runTextInputPrompt(
    TextInputModel(prompt: 'Project: ', placeholder: 'my-app'),
    terminal,
  );
  if (project == null) return;
  final environment = await runSelectPrompt(
    SelectModel<String>(
      items: const ['development', 'staging', 'production'],
      title: 'Environment',
    ),
    terminal,
  );
  if (environment == null) return;
  final features = await runMultiSelectPrompt(
    MultiSelectModel<String>(
      items: const ['metrics', 'backups', 'alerts'],
      title: 'Features',
    ),
    terminal,
  );
  print('$project / $environment / $features');
}
```

The family also covers confirm, password, search, multi-search, data-table,
number, suggest, anticipate, textarea, and wizard prompts, plus
`runSpinnerTask(message: ..., task: ..., terminal: ...)` for progress
around async work. Each resolves `null` on cancel (Ctrl+C or Escape) rather
than exiting the process — deciding what cancellation means is your code's
job, typically an exit code such as 130.

## Your own inline app

Prompts are programs like any other. For a small live panel below the
cursor that leaves finished lines in scrollback, run your own model inline:

```dart
await runProgram(
  MyPanelModel(),
  options: [.inline(height: 3, anchor: UiAnchor.bottom)],
);
```

Inline mode reserves the configured rows on the primary screen and restores
the surrounding cursor after each frame; log lines sent through
`Cmd.println` scroll into history above it. See
[inline TUI](../behaviors/inline_tui.md) for the full picture.

## Try it

- [prompts_demo.dart](../../pkgs/artisanal/example/tui/prompts_demo.dart) —
  the Console sequence above, interactive and piped.
- [prompt_demo.dart](../../pkgs/artisanal/example/tui/prompt_demo.dart) —
  the bubble prompts on one shared terminal.
