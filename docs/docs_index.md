# Introduction

Build command-line tools and interactive terminal apps in Dart.

Artisanal can print a single status line, guide someone through a prompt,
or draw a dashboard that responds to keys and mouse movement. Try the apps
below. Switch to **Fluid** and move the pointer through the ink, or open
**Source** to see the Dart behind the screen.

<FeaturedApps />

## How an app works

A command prints its result and exits. An interactive app keeps a model in
memory. When you press a key, the model receives a message, updates its
state and describes what to draw next.

Click the counter and press **↑** or **k**. Once the count reaches one,
the help line offers a second action. Press **↓** or **j** to subtract.

<ExampleEmbed category="tui" slug="bindings" />

## Choose a starting point

- [Console output](components/console.md) Print a table, ask for input or show progress in a script.
- [Commands and flags](components/args.md) Give a tool subcommands, options and help text.
- [Interactive apps](guides/tui.md) Handle messages and redraw a screen from a model.
- [Widgets](guides/widgets.md) Compose forms, scrolling lists and screens with shared state.
- [Widget directory](widgets/index.md) Find a component by name and try it in a running app.
- [Input and key bindings](behaviors/input.md) Map keys to actions and display the shortcuts that work now.
- [Terminal graphics](components/uv.md) Draw a chart or render a cell buffer as selectable HTML.

## Next steps

[Install Artisanal](installation.md) in a Dart project or jump to the
[Quick Start](quick-start.md) to write your first command.
