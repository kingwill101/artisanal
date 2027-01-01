# Build your first terminal app

Install the package and run a command that prints a status message. The
preview shows how your terminal will display it.

## Print a status message

```sh
dart pub add artisanal
```

Save this as `bin/hello.dart` and run `dart run bin/hello.dart`.

```dart full
import 'package:artisanal/artisanal.dart';

void main() {
  Console().success('Ready to build');
}
```

## Choose a starting point

| What you need next | Guide |
| --- | --- |
| Ask a question or show progress | [Console output](components/console.md) |
| Parse flags and subcommands | [Commands and arguments](components/args.md) |
| Bind shortcuts and inspect key events | [Input and key bindings](behaviors/input.md) |
| Handle input with a model and update loop | [TEA runtime](guides/tui.md) |
| Build a screen with reusable controls | [Widgets](guides/widgets.md) |
| Keep shell history visible | [Inline mode](behaviors/inline_tui.md) |
