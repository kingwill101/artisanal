# Input

Artisanal delivers input to `update` as messages. Your model decides
whether a key inserts text, runs a shortcut or leaves the screen unchanged.

Click the preview and type `cat`. Press **←**: the log shows `left`, but
the draft still reads `cat`. **Backspace** removes the `t`, and **Enter**
clears the draft without clearing the log.

<ExampleEmbed category="tui" slug="keys" />

## The Key value

Read `msg.key` on a `KeyMsg`. Start with `key.type`:

- `KeyType.runes` carries Unicode code points in `key.runes`. Decode the
  whole list with `String.fromCharCodes(key.runes)`.
- Named keys have their own types, including `KeyType.space`,
  `KeyType.enter`, `KeyType.backspace` and `KeyType.left`.
- Check modifiers such as `ctrl`, `alt` and `shift` separately. Terminals
  can send an uppercase letter without a separate Shift flag.

This model shows the last input it recognized. Try **↑**, a letter and
**Space**. Drag across the preview to watch the column and row change.
In a terminal with bracketed paste, compare pasting `q` with typing it:
only the typed shortcut quits.

```dart run model=InputModel id=input_keys
import 'package:artisanal/tui.dart';

List<ProgramOption> programOptions() => [.bracketedPaste(), .mouseCellMotion()];

class InputModel implements Model {
  const InputModel({this.last = 'nothing yet'});

  final String last;

  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) {
    if (msg is InterruptMsg) return (this, Cmd.quit());
    if (msg is KeyMsg) {
      final key = msg.key;
      if (key.isRelease) return (this, null);
      if (key.type == KeyType.runes) {
        final text = String.fromCharCodes(key.runes);
        if (!key.hasModifier && text == 'q') return (this, Cmd.quit());
        return (InputModel(last: 'typed $text'), null);
      }
      return (InputModel(last: key.type.name), null);
    }
    if (msg is PasteMsg) return (const InputModel(last: 'paste'), null);
    if (msg is MouseMsg) {
      return (InputModel(last: 'mouse at ${msg.x}, ${msg.y}'), null);
    }
    return (this, null);
  }

  @override
  String view() => 'Last input: $last\nq quits\n';
}

Future<void> main() async {
  await runProgram(const InputModel(), options: programOptions());
}
```

By default, terminal **Ctrl+C** arrives as `InterruptMsg`. Use
`.sendInterrupt(false)` if you need to handle it as a key instead.
Browsers and terminals can reserve shortcuts before the app sees them.

## Focus

In a model with multiple fields, forward printable keys to the focused
field before checking app shortcuts. Otherwise typing `query` could quit
the app on its first letter. Use [keybindings](keybindings.md) to group
shortcuts by action.

In a widget tree, `FocusController` tracks focus within a `FocusScope`.
**Tab** moves forward and **Shift+Tab** moves back unless the focused
widget handles the key itself. Wrap a secondary pane in `BlockFocus` to
keep it out of keyboard traversal.

## Mouse

Choose a reporting mode in `runProgram` options. The example uses
`.mouseCellMotion()` so a click or drag updates the coordinates.

| Option | Events |
| --- | --- |
| `.noMouse()` | No mouse reports; the terminal handles selection |
| `.mouseCellMotion()` | Button presses and releases, drags and wheel events |
| `.mouseAllMotion()` | All of the above plus movement with no button pressed |

`MouseMsg.x` and `y` count columns and rows from zero at the top left.
Subtract the pane's origin to get local coordinates. Check `action` and
`button` to distinguish a click from a wheel event. While reporting is
active, use your terminal's selection modifier (often **Shift**) to copy text.

## Paste and resize

Enable `.bracketedPaste()` on supporting terminals to receive a paste as
one `PasteMsg`. Insert `msg.content` directly into the draft rather than
running each character through your shortcuts.

`WindowSizeMsg` carries the new `width` and `height` in cells. Recalculate
the space available to fields and viewports when those dimensions change.
For a `FrameView`, use the current [frame area](layout.md#frame-areas).

## Held keys

For a one-shot action, ignore `isRelease` and, when reported, `isRepeat`.
For continuous movement, track pressed keys in your model and remove
them on release. Clear the set when the terminal loses focus.

Some terminals only send presses. On those terminals, give each press or
repeat a short expiry time, such as 350 ms. Check it on each
[frame tick](rendering-model.md#when-frames-are-drawn) so movement stops
even if a release never arrives.
