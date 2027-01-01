# How Artisanal fits together

A command can write one line at a time through `Console`. An interactive app
gives `Program` control of input, rendering and terminal cleanup for the
duration of a session. A CLI can use both paths. For example, parse arguments,
open a picker, then print the selected value after the picker exits.

## Choose how to structure an interactive app

Both approaches run on the same `Program` runtime and Ultraviolet renderer.
Choose based on how you prefer to organize application code:

| | TEA model | Widget system |
|---|---|---|
| **A good fit for** | Small apps, custom event flows, and direct runtime control | Screens, forms, navigation, and reusable UI |
| **Code shape** | `Model`, `update`, and `view` | `Widget`, `State`, and `build` |
| **Start with** | [The TEA runtime](../guides/tui.md) | [The widget framework](../guides/widgets.md) |

`WidgetApp` implements `Model`. The widget launcher adds defaults such as
mouse tracking, then runs the same event loop. You can use
[program options](../guides/tui.md#program-options) to override those defaults.

## How output reaches the terminal

| Starting point | What you provide | Who writes the output |
| --- | --- | --- |
| [Console](../components/console.md) | Messages, tables or prompts | The console writes to its configured output. |
| [Style](../components/style.md) | Text and formatting | `render()` returns a string for the caller to write. `renderTo()` also writes through a renderer. |
| [TEA](../guides/tui.md) | A model that handles messages and produces a view | `Program` schedules rendering. The default Ultraviolet renderer compares cells with the previous frame. |
| [Widgets](../guides/widgets.md) | A widget tree | The framework lays out and paints the tree within the program session. |
| [Ultraviolet](../components/uv.md) | Cells or a buffer | Your integration controls when to present the buffer. |

### Keep output in order

While a full-screen program is active, a direct `print()` writes outside
the renderer’s view of the screen. Use `Cmd.println` for runtime-managed
output or opt into `.captureOutput()` to handle prints as messages.
Use [inline mode](../behaviors/inline_tui.md) when shell history should
stay visible above the app.

After `await runProgram(model)` returns, the terminal has been restored.
Read the result from the returned model. An update may have replaced the
original instance.

### Choose a color type

When formatting text, use `Style` colors such as `Colors.red` or
`AdaptiveColor`. The renderer resolves them for the output device.
When painting individual cells, use `UvStyle` and `UvColor` to keep
foreground and background information on each cell. See
[color detection](../behaviors/colorprofile.md) for terminals with limited
palettes.

## Choose an import

| Task | Dart library |
| --- | --- |
| Write a CLI or use console helpers | `package:artisanal/artisanal.dart` |
| Parse subcommands and flags | `package:artisanal/args.dart` |
| Format and arrange text | `package:artisanal/style.dart` |
| Run a model and handle messages | `package:artisanal/tui.dart` |
| Add reusable TEA components | `package:artisanal/bubbles.dart` |
| Build a widget app | `package:artisanal_widgets/artisanal_widgets.dart` |
| Work directly with terminal input and output | `package:artisanal/terminal.dart` |
| Paint cell buffers | `package:ultraviolet/ultraviolet.dart` |
