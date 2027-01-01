# Keep a live status panel in shell scrollback

Inline mode reserves a fixed number of rows on the primary screen. Return
only the live panel from `view()` and send finished log lines through
`Cmd.println`. With a bottom anchor the log lines appear above the panel
and move into shell history as new output arrives.

## Quick Start

Use `ScreenMode.inline` and choose a fixed height for the live UI region.

```dart
import 'package:artisanal/tui.dart';

Future<void> main() async {
  await runProgram(
    MyStatusModel(),
    options: [.inline(height: 4, anchor: UiAnchor.bottom), .noMouse(), .startupProbes(false)],
  );
}
```

`screenMode: ScreenMode.inline` is the preferred API. `altScreen: false` still
maps to inline mode for compatibility, but new code should use `screenMode`.

## When to Use Inline Mode

Use inline mode when:

- logs or child-process output should remain visible above the UI;
- users should be able to scroll back through normal terminal history;
- the UI is a small, bounded surface rather than a full application shell;
- the command should feel like a CLI with a live panel, not a full-screen app.

Use full-screen mode when:

- the UI owns the whole terminal;
- mouse interaction, hover, or complex layout is the primary workflow;
- scrollback is less important than a stable application viewport;
- the app needs modal surfaces, large lists, editors, or routed screens.

## Bottom-Pinned Dashboards

Bottom-pinned inline mode is the common layout for long-running commands. The
dashboard stays fixed in the bottom rows and process output streams above it.

Emit logs with `Cmd.println`; do not print directly to stdout from the model.
The runtime routes `Cmd.println` through the inline log-insertion path so the
panel remains pinned and native scrollback stays useful.

```dart
class BuildModel implements Model {
  const BuildModel({this.tick = 0});

  final int tick;

  @override
  Cmd? init() {
    return every(
      const Duration(milliseconds: 500),
      (_) => const BuildTick(),
    );
  }

  @override
  (Model, Cmd?) update(Msg msg) {
    if (msg is KeyMsg &&
        msg.key.type == KeyType.runes &&
        msg.key.runes.isNotEmpty &&
        String.fromCharCode(msg.key.runes.first) == 'q') {
      return (this, Cmd.quit());
    }

    if (msg is BuildTick) {
      final next = BuildModel(tick: tick + 1);
      return (
        next,
        Cmd.println('[${next.tick.toString().padLeft(4, '0')}] compiling...'),
      );
    }

    return (this, null);
  }

  @override
  String view() {
    return 'RUNNING  phase: compile kernel  progress: ${tick % 100}%\n'
        'device: linux ready  perf: ${60 + tick % 40}fps\n'
        'keys: q quit';
  }
}

class BuildTick extends Msg {
  const BuildTick();
}
```

## Top-Pinned Monitors

Use `UiAnchor.top` when the live panel should stay above normal output. This is
useful for compact monitors where subsequent command output should appear below
the status region.

```dart
await runProgram(
  MonitorModel(),
  options: [.inline(height: 4, anchor: UiAnchor.top), .noMouse(), .startupProbes(false)],
);
```

## Widget-Based Inline TUIs

Widget apps can run inline too. Prefer calling `runProgram` with a `WidgetApp`
when native scrollback matters, because the higher-level widget runners default
to mouse tracking for hover-heavy apps.

```dart
import 'package:artisanal/tui.dart' as tui;
import 'package:artisanal_widgets/widgets.dart' as w;

Future<void> main() async {
  await tui.runProgram(
    w.WidgetApp(MyInlinePanel()),
    options: [.inline(height: 8, anchor: tui.UiAnchor.bottom), .noMouse(), .startupProbes(false)],
  );
}
```

If the inline UI truly needs pointer interaction, opt in deliberately with
`MouseMode.cellMotion` or `MouseMode.allMotion`. Native scrollback behavior can
vary once mouse tracking is enabled because the terminal may send wheel events
to the app instead of scrolling history.

## Child Process Output

For commands that run a child process, route stdout and stderr into program
messages and turn those messages into `Cmd.println` calls.

```dart
class ProcessLine extends Msg {
  const ProcessLine(this.text);
  final String text;
}

@override
(Model, Cmd?) update(Msg msg) {
  if (msg is ProcessLine) {
    return (this, Cmd.println(msg.text));
  }
  return (this, null);
}
```

This keeps terminal writes serialized through the TUI runtime. One writer must
own the terminal while an inline UI is active.
