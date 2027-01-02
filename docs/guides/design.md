# Design a readable terminal screen

A full-screen app redraws the whole screen from state every frame. Three
surfaces, a small accent palette, and deliberate spacing are the difference
between a screen you can scan and one you have to decode. This page builds
those habits on a demo with overlapping windows, then applies them to your
own models.

Drag a window by its title bar: the window follows the pointer, and the
last-touched window comes to the front, over the others.

<ExampleEmbed category="tui" slug="tui-desktop" />

Notice the layering while you drag — menu bar at the top, four windows with
live content (clock, globe, paint, charts) each on its own raised surface,
shadows separating the overlaps. That separation is the whole game: surfaces
that touch need a visible step or a border between them.

## Three surfaces

Build every screen from three levels:

- **Background** — the whole screen, lowest contrast.
- **Raised** — panels and toolbars on the background, holding main content.
- **Overlay** — dialogs and menus above the screen, highest contrast.

A difference of a few RGB levels is hard to see on many terminals; use a
visible step. In a widget app these are theme slots with a step between
them. In a TEA model they are three `Style`s — give text on a surface a
style carrying that surface's background, so text and panel never fight
over which colors win:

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
${_success.render('All checks passed')}
''');
    return '${_heading.render('Deploys')}\n$panel';
  }
}

Future<void> main() async {
  await runProgram(const DesignModel());
}
```

Keep one background tone, one raised tone, and one overlay tone for the
whole app. Run the snippet and check the panel reads as one surface with
its text — the padding puts a cell between the border-less panel edge and
the words.

## Accents with meaning

Use color for meaning, not decoration: success for a finished check,
warning for "needs attention", error/danger for failure or destructive
actions, a neutral info tone for what happens next. Put the accent on the
value or label that carries the meaning; one primary accent and one status
color per screen is usually enough. Set explicit hex colors instead of
relying on palette indices, which different terminals render as different
hues.

Never mark selection with a background fill alone — keep the row's text and
structure and add a marker such as `›`, so the row still reads if color is
unavailable.

## Space and one focal area

Give one area most of the screen: a main pane at two thirds to three
quarters of the width, one narrower side pane with muted text. Concretely:

- Inset the page by at least one cell on narrow screens, more on wide ones
  (`FrameArea.inset`, container padding, `Style.padding`).
- One row or column of gap between panes (`FrameLayout` `gap:`, widget
  `Row`/`Column` `gap:`).
- One cell of padding inside a bordered panel. `Style.width` is the content
  width — reserve two columns for borders.
- Left-align labels, right-align numbers.
- One level of border. A box in a box in a box hides the content.

Positioned panes are a `FrameView` writing into allocated areas — see the
[TEA guide](tui.md#choosing-a-view-representation). Run the layout-splits
demo to watch allocations respond to resize:

```sh
dart run pkgs/artisanal/example/tui/layout_demo.dart
```

## Draw with the built-in parts

Reach for these before painting cells by hand:

- `Style` with border and padding groups a region into a panel.
- Progress: bubbles progress or `LinearProgressIndicator`, with the number
  printed beside it.
- `drawMeter` (Ultraviolet) paints one bounded value into a one-row rect.
- `drawSparklineRow` shows recent history; newest value at the right.
- `ListModel` and `DataTable` align rows/columns and handle the keyboard.
- `Canvas`/`PixelCanvas` (Ultraviolet) for spatial data — see
  [Graphics](graphics.md); charts in the widget charting library and the
  `artisanal` charting helpers for axis-labeled plots.

## Keep stdout clean

A full-screen `Program` owns the terminal while it runs; a stray `print`
corrupts the screen. Keep the interface inside the program, print results
to stdout only after `await runProgram(...)` returns (the terminal is
restored by then), and use `Cmd.println` for runtime-managed lines. For a
panel that should stay in shell scrollback while output flows above it, use
[inline mode](../behaviors/inline_tui.md); for questions that leave answers
in scrollback, see [Prompts](prompts.md). With a `--json` flag, skip the
interface entirely and write only JSON to stdout — status lines on stdout
corrupt whatever a pipe reads.

## Read piped input

Check `stdin.hasTerminal` (from `dart:io`) before choosing the interactive
path. When stdin is not a terminal, `Console` prompts fall back to plain
line mode — the question prints as a line to stderr, one answer line is
read — so the same question works in a pipe and stdout carries only the
answer:

```dart
import 'dart:io';

Future<void> main() async {
  final console = Console();
  if (stdin.hasTerminal) {
    await runProgram(const DesignModel());
  } else {
    final name = console.ask('Project name');
    stdout.writeln(name);
  }
}
```

Verify the piped path writes only the answer to stdout:

```console
$ printf 'my-app\n' | dart run app.dart > name.txt
$ cat name.txt
my-app
```

## Check the result

1. Run your app at 80×24 and at a wide size. Nothing clipped, columns
   aligned, raised surfaces visible at both sizes.
2. Drive it headlessly and read the screen back — widget tests with
   `WidgetTester`, model unit tests feeding messages directly, or the PTY
   harness in [Testing](testing.md). A text snapshot proves layout and
   spacing, not color, so pair it with looking at a real terminal.
3. Change one thing at a time — padding, one accent, one alignment — and
   recheck the same two sizes.

A screen that reads well at 40 columns usually reads well at 80. If a label
truncates at 40 and the value is the point of the row, shorten the label,
not the value.
