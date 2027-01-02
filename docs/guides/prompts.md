# Prompts

Ask questions and show progress inline in the shell, leaving the answers in
scrollback. Two shapes: bubble prompts on one shared terminal, and
`Console` prompts that also work in pipes.

Answer the setup flow in order:

1. Type a project name (placeholder: `my-app`), press `Enter`.
2. Choose an environment with the arrow keys, confirm with `Enter`.
3. Toggle features with `Space` — each press flips one check mark — then
   `Enter`. `Esc` or `Ctrl+C` cancels the whole flow.

<ExampleEmbed category="tui" slug="prompt" />

The last line prints your three answers. This is `prompt_demo.dart`:
`runTextInputPrompt`, `runSelectPrompt`, and `runMultiSelectPrompt` from
`package:artisanal/bubbles.dart`, each resolving with its answer or `null`
on cancel. What cancellation means — say, exit 130 — is your program's
decision. Run it in a terminal with:

```sh
dart run pkgs/artisanal/example/tui/prompt_demo.dart
```

The same family covers confirm, password (no echo), search, multi-search,
data-table, number, suggest, anticipate, textarea, and wizard prompts, plus
`runSpinnerTask(message: ..., task: ..., terminal: ...)` for progress
around async work. Each takes a model and a terminal; there is no global
prompt state to configure.

## Console prompts, including in pipes

`Console` asks text, select, multi-select, confirm, secret, and number
questions. On a TTY these use cursor-driven inline prompt UIs; when stdin
is piped (or stdout is not an ANSI terminal) the same calls fall back to
plain line mode — question and options print as lines, answers are read one
per line — so a script drives the identical flow:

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
final replicas = await console.number(
  'Replicas',
  defaultValue: 3,
  min: 1,
  max: 20,
  hint: '1-20',
);
```

`ask` re-prompts on invalid input (bound: `attempts`, or 3); `secret`
reads without echo and throws `StateError` when cancelled with no fallback;
`confirm` never takes a `y` that arrived inside a paste. Hand the console a
terminal that writes to stderr when stdout must stay clean for a pipe.

Watch the scripted version answer five setup questions from preset answers;
the summary at the end prints the secret by length only, never its value:

<ExampleEmbed category="tui" slug="prompts" />

Run the same flow yourself, interactively and then from a pipe, from the
repo root:

```sh
dart run pkgs/artisanal/example/tui/prompts_demo.dart
printf 'demo\n1\ny\ns3cr3t\n5\n0, 2\n' | dart run pkgs/artisanal/example/tui/prompts_demo.dart
```

## Your own inline panel

Prompts are programs like any other. For a small live panel below the
cursor that leaves finished lines in scrollback, run your own model inline:

```dart
await runProgram(
  MyPanelModel(),
  options: [.inline(height: 3, anchor: UiAnchor.bottom)],
);
```

Inline mode reserves the configured rows on the primary screen and restores
the surrounding cursor after each frame; lines sent through `Cmd.println`
scroll into history above it. This is the right shape for a build dashboard
that should still feel like a shell command — see
[inline TUI](../behaviors/inline_tui.md).
