# Design a readable terminal screen


An Artisanal app redraws the whole screen from state on each frame, so
surfaces, accents, and spacing are what make the screen easy to read. The
same care applies to the streams: the interface goes to the terminal through
`Program`, data goes to stdout, and a pipe reads one answer per line.

## Three surfaces

Build the screen from three surface levels, each a visible step from the
one below it:

- **Background** — the whole screen, lowest contrast.
- **Raised** — panels and toolbars on the background, holding the main content.
- **Overlay** — dialogs and menus above the screen, highest contrast.

A difference of a few RGB levels is hard to see on many terminals. Use a
visible step, and put a gap or a border between surfaces that touch. In a
widget app these are theme slots (`background`, `surface`, and the dialog
theme) with a visible step between them; in a TEA model they are three
`Style`s applied with `.background(...)` behind the text they carry:

```dart run model=DesignModel id=design_surfaces
import 'package:artisanal/style.dart';
import 'package:artisanal/tui.dart';

class DesignModel implements Model {
  const DesignModel();

  static final _raised = Style().background(BasicColor('#161b22'));
  static final _heading = Style().bold().foreground(BasicColor('#c9d1d9'));
  static final _success = Style().bold().foreground(BasicColor('#3fb950'));

  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) {
    return switch (msg) {
      KeyMsg(key: Key(type: KeyType.runes, runes: [0x71])) => (this, Cmd.quit()),
      _ => (this, null),
    };
  }

  @override
  String view() {
    final panel = _raised.padding(1, 1).render('''
Builds
All checks passed
''');
    return '${_heading.render('Deploys')}\n$panel';
  }
}

Future<void> main() async {
  await runProgram(const DesignModel());
}
```

Keep one background, one raised tone, and one overlay tone for the whole
app. Give text on a surface a style that includes that surface's background,
so the text and its panel never fight over which colors win.

## Accents with meaning

Use color for meaning, not decoration:

- **Success** — a finished check, a healthy value.
- **Warning** — needs attention but does not stop the app.
- **Danger** — a failure or a destructive action.
- **Info** — a neutral note about what happens next.

Put the accent on the value or label that carries the meaning. One primary
accent and one status color on a screen is usually enough. The widget
`Theme` has semantic slots for these (`primary`, `success`, `error`,
`warning`-style roles on the theme tokens); in a TEA model, define the
accent styles next to your model as in the snippet above. Set explicit hex
colors instead of relying on palette indices, which different terminals
render as different hues.

Do not rely on a background fill alone to mark the selected row. Keep the
row's text and structure, and add a marker such as `›`.

## Space and one focal area

Give one area most of the screen. A main pane at two thirds or three
quarters of the width, with one narrower side pane, is easier to scan than
equal columns. Make the side pane secondary with muted text and no more
than one accent.

- Inset the page by at least one cell (`FrameArea.inset`, `Container`
  padding, or `Style.padding`).
- Put one row or column of gap between panes (`FrameLayout` `gap:`, widget
  `Row`/`Column` `gap:`).
- Put one cell of padding inside a bordered panel so a title does not touch
  the border. `Style.width` is the content width; reserve two columns for
  borders.
- Left-align labels and right-align numbers.
- Draw one level of border. A box inside a box inside a box hides the content.

Positioned panes are a `FrameView` with `frame.write(..., target: pane)` —
see the [layout concept](../concepts/layout.md) and the
[TEA guide](tui.md#choosing-a-view-representation).

## Draw with the built-in parts

Reach for these before painting cells by hand:

- `Style` with a border and padding groups a region into a panel.
- A progress bar (bubbles progress, or the `LinearProgressIndicator` widget)
  shows one bounded value from 0 to 1. Put the number next to it.
- `drawMeter` in `package:ultraviolet/ultraviolet.dart` paints one bounded
  value into a rect; give it one row.
- `drawSparklineRow` shows a value's recent history: latency, throughput,
  prices. The newest value is at the right.
- `ListModel` (bubbles) and `DataTable` (widgets) align rows and columns and
  handle the keyboard. Right-align numeric columns.
- `Canvas` and `PixelCanvas` in Ultraviolet draw pixels and braille dots for
  spatial data; see [Graphics](graphics.md).
- Charts live in `package:artisanal_widgets` charting and in the `artisanal`
  charting helpers, for a line chart with labeled axes when a sparkline is
  too small.

## Keep stdout clean

A full-screen `Program` owns the terminal while it runs; anything your code
prints directly would corrupt the screen. Keep the interface inside the
program, write results to stdout only after `await runProgram(...)` returns
(the terminal is restored by then), and use `Cmd.println` for runtime-managed
lines. For a bounded panel that should stay in shell scrollback, use
[inline mode](../behaviors/inline_tui.md); for prompts that leave answers in
scrollback, see [Prompts](prompts.md).

For a `--json` flag, skip the interface and write only JSON to stdout. A
full-screen app that writes status lines to stdout corrupts the data a pipe
reads.

## Read piped input

Check whether stdin is a terminal before choosing an interactive path. Dart
code sees this as `stdin.hasTerminal` from `dart:io`. When stdin is not a
terminal, `Console` prompts fall back to plain line mode — the question is
printed as a line and one answer line is read — so the same question works
in a pipe:

```dart
import 'dart:io';

Future<void> main() async {
  if (stdin.hasTerminal) {
    await runProgram(const DesignModel());
  } else {
    final console = Console();
    final name = console.ask('Project name');
    stdout.writeln(name);
  }
}
```

The piped path writes only the answer to stdout:

```console
$ printf 'my-app\n' | dart run app.dart > name.txt
$ cat name.txt
my-app
```

## Check the result

Run the app and look at the screen before calling it done:

1. Run it in a terminal at 80×24 and at a wide size. Check that nothing is
   clipped, columns line up, and raised surfaces stay visible in both sizes.
2. Drive it headlessly and read the screen back. Widget tests use
   `WidgetTester`; TEA models can be fed messages directly in a unit test,
   and [Testing](testing.md) covers the PTY-backed harness. A snapshot shows
   layout and spacing but not color, so it complements — not replaces —
   looking at a real terminal.
3. Change one thing at a time: padding, one accent, one alignment. Recheck
   the same two sizes.

A screen that reads well at 40 columns usually reads well at 80. If a label
is truncated at 40 and the value is the point of the row, shorten the label
rather than the value.
