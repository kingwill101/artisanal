# Keybindings

A binding gives one action several keys. In the Build runs table, **↓** and
**j** both move the selection down one row.

Click the preview and press **↓**, then **j**. The highlight moves from
`lint` to `unit tests` to `native build`. Press **Enter**. The footer
now reads `Opened native build`.

<ExampleEmbed category="tui" slug="tui-table" />

The parent forwards navigation keys to `TableModel`. It handles **Enter**
itself, reading `table.selectedRow` to get the step name for the footer.

## Bindings

`KeyBinding.withHelp` takes the accepted key strings, a display label and
a description. Only the first argument affects which keys match.

Try **j** and **k** in this smaller example. At the first city, the
**up** shortcut disappears. At the last city, **down** disappears instead.

```dart run model=CityModel id=keymap_demo
import 'package:artisanal/bubbles.dart' show HelpModel;
import 'package:artisanal/tui.dart';

class CityModel implements Model {
  static const cities = ['Tokyo', 'Delhi', 'Shanghai'];
  int index = 0;
  final up = KeyBinding.withHelp(['up', 'k'], '↑/k', 'up')..enabled = false;
  final down = KeyBinding.withHelp(['down', 'j'], '↓/j', 'down');
  final quit = KeyBinding.withHelp(['q'], 'q', 'quit');
  late final keys = KeyMap.simple([up, down, quit]);
  final help = HelpModel();

  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) {
    if (msg is! KeyMsg || msg.key.isRelease) return (this, null);
    final action = keys.firstMatch(msg);
    if (action == quit) return (this, Cmd.quit());
    if (action == up) index--;
    if (action == down) index++;
    up.enabled = index > 0;
    down.enabled = index < cities.length - 1;
    return (this, null);
  }

  @override
  String view() => '${cities[index]}\n${help.view(keys)}\n';
}

Future<void> main() async {
  await runProgram(CityModel());
}
```

Use `binding.matches(msg)` to check a single binding. For a group,
`keys.firstMatch(msg)` searches `shortHelp` in order and returns the first
enabled match, or `null`. If two actions share a key, put the more specific
one first. See [Input](input.md) for the events behind key names.

## Scopes are enabled flags and surfaces

Use `enabled` when an individual action depends on state, as in the city
picker. Disable the binding instead of checking the boundary only after a
match. That way the shortcut and its help text change together.

For a dialog with its own set of shortcuts, put a `ShortcutSurface` above
the main screen in `KeymapHub`. The hub checks the top surface first. An
exclusive surface keeps keys from reaching the shortcuts underneath.
The [Keymap Hub guide](../guides/tui.md#keymap-hub) also covers sequences
such as **Ctrl+X** followed by **b**.

## Help

`HelpModel.view(keys)` renders enabled bindings from `shortHelp` on one
line. Set `width` to limit the line to the available columns.
For a longer reference, group bindings into columns in `KeyMap.fullHelp`
and render with `HelpModel(showAll: true)`. To switch views with **?**,
handle that binding in `update` and toggle `showAll` with `copyWith`.
