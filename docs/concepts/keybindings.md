# Keybindings


A key map turns keys into named actions. Declare the bindings once, match
them in `update`, and draw the active ones with the help bubble instead of
writing shortcut checks and footer text in every app.

## Bindings

`KeyBinding.withHelp(keys, label, description)` takes the accepted key
strings, the short label shown in help, and the description. The label is
display-only; changing it does not change the keys.

```dart run main id=keymap_demo
import 'package:artisanal/tui.dart';

void main() {
  final save = KeyBinding.withHelp(['ctrl+s'], 'ctrl+s', 'save');
  final quit = KeyBinding.withHelp(['q'], 'q', 'quit');
  final keyMap = KeyMap.simple([save, quit]);

  final msg = KeyMsg(Key(KeyType.runes, runes: [0x73], ctrl: true));
  print('matched: ${keyMap.firstMatch(msg)?.help.desc}');
  print(keyMap.shortHelp.map((b) => '${b.help.key} ${b.help.desc}').join(' · '));
}
```

| Member              | What it does                                                                 |
| ------------------- | ---------------------------------------------------------------------------- |
| `binding.matches(msg)` | Whether an enabled binding matches a `KeyMsg`                             |
| `binding.enabled`   | Set `false` to stop matching without losing the assigned keys                |
| `binding.keys`      | The accepted key strings (`'up'`, `'k'`, `'ctrl+s'`, `'shift+tab'`, …)       |
| `keyMap.firstMatch(msg)` | The first enabled binding in `shortHelp` that matches, or `null`      |
| `keyMap.intercept(msg)`  | Invoke widget-level `action` callbacks for the first match                   |
| `binding.help`      | `Help(key: label, desc: description)` used by the help view                  |

Key strings use the same names as the input patterns in
[Input](input.md): `up`, `ctrl+k`, `alt+enter`, `shift+tab`, one letter for
a typed rune.

## Scopes are enabled flags and surfaces

Upstream scopes (`handle(key, scope)` with `when` guards) map to two
Artisanal mechanisms, depending on how much layering you need:

- **Conditional bindings** — keep one `KeyBinding` per action and set
  `binding.enabled = false` when its context is inactive. The same flag
  filters the help line, so disabled shortcuts neither fire nor advertise
  themselves. At zero, the counter in the [input behavior doc](../behaviors/input.md)
  disables its subtract bindings exactly this way.
- **Layered surfaces** — `KeymapHub` is a `ProgramInterceptor` holding a
  stack of `ShortcutSurface`s. Each surface declares its bindings; the hub
  routes keys top-down so an exclusive dialog surface claims keys before
  the session surface below it. Leader chords (`ctrl+x` then `b`) become
  `KeymapActionMsg`s with the binding id, and `hub.pending` feeds a
  which-key panel. See the [TEA guide](../guides/tui.md#keymap-hub) for
  the full surface.

There is no `when` callback on a binding and no `handle(key, [scopes])`
returning an action string: in a model you write the branch on
`firstMatch` (comparing identity, as in the `KeyMap` docs), and in a hub
surface the binding's `id` is the action string.

## Help

`HelpModel.view(keyMap)` renders the short help line from `keyMap.shortHelp`
— one line, `·`-separated, truncated with an ellipsis past `width` — or
the grouped full help from `keyMap.fullHelp` when `showAll` is set (toggle
it with `?`, the `CommonKeyBindings.help` binding). Disabled bindings are
skipped, so the line always shows only shortcuts that work now:

```dart
String view() => '''${renderBody()}

${help.view(keyMap)}''';
```

That pairing — the same binding objects driving both matching and help — is
the whole contract: declare once, match in `update`, draw in `view`, and
toggle `enabled` when the context changes.
