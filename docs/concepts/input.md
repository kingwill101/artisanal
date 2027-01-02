# Input


Input arrives in `update()` as messages. A `KeyMsg` is processed by the
model (and, in a widget tree, forwarded to children first); the callback
returns the next model and an optional `Cmd`. A terminal read can carry
several keys: they arrive in order, and a run that only moves a cursor, a
selection, or a viewport draws once.

## The Key value

A `Key` says what happened:

- `type` is the key kind: `KeyType.runes` for typed characters, `enter`,
  `tab`, `backspace`, `escape`, `space`, `up`/`down`/`left`/`right`, `f1`,
  and so on.
- `runes` holds the typed code points for `runes` keys (`[0x71]` is `q`).
- `ctrl`, `alt`, `shift`, `meta`, `hyper`, and `superKey` say which
  modifiers were held. A shifted letter arrives with its own rune plus the
  `shift` flag.
- `isRepeat` marks a repeating key on terminals that report it.
- `isRelease` marks a key-up event on terminals with the kitty keyboard
  protocol; other terminals never send releases.

```dart run model=InputModel id=input_keys
import 'package:artisanal/tui.dart';

class InputModel implements Model {
  const InputModel({this.last = 'nothing yet'});

  final String last;

  InputModel _seen(String what) => InputModel(last: what);

  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) {
    return switch (msg) {
      InterruptMsg() => (this, Cmd.quit()),
      KeyMsg(key: Key(type: KeyType.up)) => (_seen('up'), null),
      KeyMsg(key: Key(type: KeyType.runes, ctrl: true, runes: [0x63])) =>
        (_seen('ctrl+c as a key'), null),
      KeyMsg(key: Key(type: KeyType.runes, runes: [0x71])) =>
        (this, Cmd.quit()),
      KeyMsg(key: Key(type: KeyType.runes, :final runes)) =>
        (_seen('typed ${String.fromCharCodes(runes)}'), null),
      PasteMsg() => (_seen('pasted text'), null),
      MouseMsg() => (_seen('mouse'), null),
      _ => (this, null),
    };
  }

  @override
  String view() => 'Last input: $last\nq quits\n';
}

Future<void> main() async {
  await runProgram(const InputModel(), options: [.bracketedPaste(), .mouseCellMotion()]);
}
```

Two honest notes on that snippet. First, by default terminal Ctrl+C is
delivered as `InterruptMsg`, not as a `KeyMsg` with `ctrl: true`; the
`ctrl+c as a key` arm only fires with `.sendInterrupt(false)`. Second, text
typed in a runes key is not split into one message per character by your
pattern guard — the runtime delivers each read's keys in order, and
bracketed paste arrives whole as `PasteMsg` when bracketed paste is on, so
a pasted `y` never triggers a single-key shortcut in your model unless you
look for it.

There is no standalone key-reader object to drive yourself the way upstream
exposes one; decoding (including escape sequences split across reads) is
the runtime's job, via Ultraviolet's input decoder when enabled. If you
need the raw stream, host the program on a `TerminalBridge` and forward
host input with `addInputString`.

## Focus

In a widget tree, focus is a `FocusController` scoped by `FocusScope`:
widgets with a `focusId` register with the controller, clicking requests
focus by default, and Tab moves to the next focusable when the focused
widget does not consume Tab itself (Shift+Tab moves back). A scroll view
beside a field can take the focus as soon as it is drawn; keep keyboard
input on the field by drawing the field first, or by wrapping the scroll
view so it does not participate in focus (`BlockFocus`).

In a raw TEA model there is no focus registry — the model owns routing, and
"the focused field" is whichever child you forward the `KeyMsg` to. Handle
printable keys in the focused field before your own shortcuts, so typing a
word containing `q` does not quit the app. Routing surfaces like
`KeymapHub` (see [Keybindings](keybindings.md)) layer named actions on top
of the same messages.

## Mouse

The app chooses how much mouse it wants with program options:

| Option              | The app gets                          | Terminal selection on drag |
| ------------------- | ------------------------------------- | -------------------------- |
| `.mouseCellMotion()` | clicks, moves while pressed, drags, wheel | No — use the terminal's override key |
| `.mouseAllMotion()`  | clicks, all motion (hover), drags, wheel  | No — use the terminal's override key |
| `.noMouse()`         | nothing                               | Yes                        |

Mouse reporting is opt-in: ask for a mode when you want it, and do not ask
when the terminal's own selection should keep working. With mouse
on, a click focuses the widget under it in a widget tree, picks list items,
toggles checkboxes, and places a text cursor where it lands; `MouseMsg`
reports the action, button, and a column/row counted from 0 at the top
left. The wheel is its own input, not arrow keys: scrollable widgets under
the pointer consume it, and one already at an end lets the report bubble to
an outer scrollable.

While an app takes the mouse, use the terminal's override key to select
text across widgets (Shift in xterm, Ghostty, kitty, and WezTerm; Option
in iTerm2 and Terminal.app). With no mouse reporting, a plain drag selects
text natively.

## Paste and resize

Enable `.bracketedPaste()` so pasted text arrives as one `PasteMsg` instead
of a stream of typed keys. Size changes arrive as `WindowSizeMsg(width,
height)`; text fields and viewports built from bubbles already handle the
messages you forward to them.

## Held keys

Honest limit: there is no `frame.held("w")` query. Track held state in
your model instead: on terminals with the kitty keyboard protocol a
release arrives as a `KeyMsg` with `isRelease`, so set the key down on
press/repeat and clear it on release; on other terminals no release ever
arrives, so the game demos renew a short hold window (350 ms) on each
press/repeat and expire it when frame ticks pass — see `game_model.dart`
in the examples. Losing terminal focus clears held keys in that pattern,
mirroring what kitty-protocol terminals report natively.
