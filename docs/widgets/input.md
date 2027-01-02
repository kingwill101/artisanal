# Input, focus and shortcuts

Use a text field for typing, a focus target for keys that belong to one
control, and a shortcut surface for commands that belong to a whole screen.

## TextField and TextArea

Use `TextField` for a short value such as a name or filter. Set `charLimit`
to cap input or `suggestions` and `showSuggestions` to offer completions.
`TextArea` gives a longer draft a viewport with `height`, `softWrap` and
`showLineNumbers`. Both report the new text through `onChanged`.

Type a name, then erase it. The greeting below the field updates on each edit.

```dart run widget=buildDemo id=input_greeting
import 'package:artisanal_widgets/app.dart';
import 'package:artisanal_widgets/widgets.dart';

class Greeting extends StatefulWidget {
  Greeting({super.key});

  @override
  State<Greeting> createState() => _GreetingState();
}

class _GreetingState extends State<Greeting> {
  String name = '';

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      TextField(
        autofocus: true,
        placeholder: 'Your name',
        width: 24,
        onChanged: (value) => setState(() => name = value.trim()),
      ),
      Text(name.isEmpty ? 'Hello, stranger!' : 'Hello, $name!'),
    ],
  );
}

ArtisanalApp buildDemo() => ArtisanalApp(home: Greeting());

Future<void> main() async {
  await runWidgetApp(buildDemo());
}
```

## SelectableTextFieldView and SelectableTextAreaView

To show a selectable copy of the rendered input elsewhere, share a
`TextEditingController` between `TextField` and `SelectableTextFieldView`,
or a `TextAreaController` between `TextArea` and `SelectableTextAreaView`.
The views listen for changes and support selection without adding a second
editor. Create the controller once in state and dispose it when its owner
goes away.

## FocusScope, Focusable and KeyboardListener

`FocusScope` shares a `FocusController` with descendants. Give a custom
control a `Focusable` wrapper, a stable `focusId` and an `onKey` callback.
Use `onFocusChange` to draw a visible focus indicator. Set `autofocus` on
the initial target or call `controller.requestFocus(id)` later.

In a terminal, **Tab** moves forward and **Shift+Tab** moves back unless the focused
control handles the key itself. `FocusScope(isTrapped: true, child: …)`
keeps traversal inside a temporary panel.

`KeyboardListener` doesn't need focus. Its `onKey` receives a `KeyMsg`;
return `null` to let an unrelated key continue or `Cmd.none()` to consume
one without further work. `BlockFocus(blocking: true, child: …)` swallows
key messages for a whole subtree. It doesn't disable mouse input.

Press **b** to switch blocking on and off. Try another letter in each mode
and compare the events that reach the child.

<ExampleEmbed category="widgets" slug="block_focus" />

## GestureDetector, MouseRegion and Zone

Use `GestureDetector` for actions and `MouseRegion` for hover feedback.
Here the keyboard and mouse invoke the same action. Click the counter or
press **+** to increment it.

```dart run widget=buildDemo id=input_counter
import 'package:artisanal/runtime.dart' show Cmd;
import 'package:artisanal_widgets/app.dart';
import 'package:artisanal_widgets/widgets.dart';

class Counter extends StatefulWidget {
  Counter({super.key});

  @override
  State<Counter> createState() => _CounterState();
}

class _CounterState extends State<Counter> {
  int count = 0;

  Cmd increment() {
    setState(() => count++);
    return Cmd.none();
  }

  @override
  Widget build(BuildContext context) => KeyboardListener(
    onKey: (msg) => msg.key.char == '+' ? increment() : null,
    child: Center(
      child: GestureDetector(
        onTap: increment,
        child: Text('[ + ] Count: $count'),
      ),
    ),
  );
}

ArtisanalApp buildDemo() => ArtisanalApp(home: Counter());

Future<void> main() async {
  await runWidgetApp(buildDemo());
}
```

`GestureDetector` also handles `onDoubleTap`, `onLongPress`, `onWheel`
and the `onDragStart` / `onDragUpdate` / `onDragEnd` sequence. These use
the tap, double-tap, long-press and drag recognizers under the hood.
`MouseRegion` reports `onEnter` and `onExit` without requiring a click.
Use `Zone(zoneId: 'preview', child: …)` to name a region for bounds
tracking rather than attaching an action.

Wrap a decorative layer in `IgnorePointer(ignoring: true, child: …)` so
pointer hits pass through to controls underneath. This leaves keyboard
focus alone.

Move across the hover area, drag inside the drag target and scroll over the
wheel target. Watch which event details change.

<ExampleEmbed category="widgets" slug="gesture" />

## KeyHint, HelpView and WhichKeyPanel

- `KeyHint` pairs one `keyLabel` with a `description`. Supply `onTap` for
  a clickable hint; the label itself doesn't bind a key.
- `HelpView(keyMap: …)` summarizes a `KeyMap`. Set `showAll: true` for
  the full grouped reference.
- `WhichKeyPanel` lists possible **next** keys as `WhichKeyEntry` objects.
  Set `prefixLabel` to show the sequence already typed. Use `WhichKeySlot`
  instead when the available keys should follow live shortcut state.

## Shortcut surfaces and chords

For screen-specific shortcuts, use the same `KeymapHub` as the program
interceptor (`options: [.intercept(hub)]`) and in `KeymapHubScope` above
the routes. `KeymapHubInherited` is the inherited snapshot maintained by
that scope; read the hub with `KeymapHubScope.of(context)`.

1. Wrap each screen in `ShortcutSurfaceScope` with a `surfaceId` and
   `bindings`. The scope registers shortcuts while mounted. For a sequence,
   use `ShortcutBinding.chord` with a leader, second key and action ID.
2. Place `WhichKeySlot()` near the footer. It stays empty until a prefix
   is pending, then shows the matching continuations.
3. Use `ShortcutsSheet.forHub(hub)` for a reference built from the same
   bindings. `KeymapHubScope` can toggle this sheet for its `helpActionId`.

Create the hub once, pass it as the program interceptor, and host the app
with `KeymapHubScope`. Each route registers its own surface:

```dart
final hub = tui.KeymapHub();
// Program options: [.intercept(hub)]

KeymapHubScope(
  hub: hub,
  onAction: (id, surfaceId) { /* dispatch the resolved action id */ },
  child: ShortcutSurfaceScope(
    surfaceId: 'session',
    bindings: sessionBindings,
    child: SessionShell(),
  ),
)
```

`KeymapHubScope` reports resolved action IDs through `onAction` and
provides the hub to descendants, so they can read live pending state with
`KeymapHubScope.of(context)`. `WhichKeySlot` reads that same pending state.

## CommandPalette

Use `CommandPalette` when users know an action by name but not its shortcut.
Wrap the screen in `child`, supply `CommandPaletteItem` entries with labels
and optional tags, and control `open` from state. Close it in `onDismiss`
and after dispatching `onSelect`. A palette-level handler takes precedence
over item callbacks.

Press **p**, type part of an action name, move with **↑** or **↓**, then
press **Enter** to choose it or **Esc** to cancel.

<ExampleEmbed category="widgets" slug="command_palette" />
