# Quick Start

Write a command that reports a successful build, then make it respond to a flag.

## Print a status message

In the [project you created during installation](installation.md), replace
the contents of `bin/dispatch.dart` with this program.

```dart run main
import 'package:artisanal/artisanal.dart';

void main() {
  Console().success('Ready to build');
}
```

Run the command from the project directory.

```sh
dart run bin/dispatch.dart
```

## Handle a flag

Keep the import and replace `main` with the function below. Dart passes
arguments after the script name to your program.

```dart
void main(List<String> args) {
  final console = Console();
  if (args.contains('--dry-run')) {
    console.info('Would build dispatch');
    return;
  }
  console.success('Ready to build');
}
```

```sh
dart run bin/dispatch.dart --dry-run
```

You should see **Would build dispatch** instead of the success message.

## Where to go next

Use [commands and flags](components/args.md) when you need argument
validation and help. For a screen that stays open and reacts to input,
try [key bindings](behaviors/input.md) or [build a widget app](guides/widgets.md).
