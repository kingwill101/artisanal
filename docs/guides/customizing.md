# Customize components

Color, spacing and borders tell users which control has focus and what
they’ve selected. Look for those cues in the deployment browser:

1. Click a project and use **↑** and **↓** to change the selection.
2. Click **Preview**, then click the filter and type `fix`.
3. Click a deployment and press **Enter**. Move the highlight with **↓**,
   then press **Enter** to run the selected action or **Esc** to cancel.

<ExampleEmbed category="tui" slug="components" />

In a terminal, **Tab** moves between panes. In the browser it also moves
focus out of the preview, so click the pane you want to use.

## Colors: theme roles, then instance styles

For widget apps the app-wide palette is a `Theme`. Override only the roles
you need with `copyWith`, and pass the result to `ArtisanalApp`:

```dart run main id=custom_theme
import 'package:artisanal/style.dart';
import 'package:artisanal_widgets/widgets.dart';

void main() {
  final theme = Theme.dark().copyWith(
    primary: BasicColor('#58a6ff'),
    success: BasicColor('#3fb950'),
    error: BasicColor('#f85149'),
    muted: BasicColor('#8b949e'),
    titleLarge: Style().bold().foreground(BasicColor('#58a6ff')),
  );
  final lines = [
    theme.titleLarge.render('Deploys'),
    Style().foreground(theme.success).bold().render('All checks passed'),
    Style().foreground(theme.error).bold().render('1 check failed'),
    Style().foreground(theme.muted).render('Queued: docs'),
    Style().foreground(theme.primary).render('3 running'),
  ];
  print(lines.join('\n'));
}
```

Per instance, style the one widget: `Text(style:)`, `Container(color:)` or
`decoration:`, control colors on `Checkbox`/`Switch`/`Slider`. Bubbles from
`package:artisanal/bubbles.dart` render strings and take no theme parameter;
style the returned string where you compose it, or customize the delegate
(see the list below). Prefer `AdaptiveColor` slots and the adaptive theme
over fixed hex for surfaces, so backgrounds stay readable on light and dark
terminals — see [Design](design.md#three-surfaces).

## Lists: the delegate owns the look

`ListModel` takes an item delegate, which is where per-item rendering lives:

```dart
final list = ListModel(
  items: ['Ada', 'Lin'].map(StringItem.new).toList(),
  delegate: DefaultItemDelegate(),
  height: 6,
  showFilter: true,
);
```

`DefaultItemDelegate` renders one styled row per item, highlight included.
For a two-row item (name plus a muted role line, say), write a delegate
whose render returns both lines with the styles you choose; arrows,
filtering, and scrolling keep working because they never depended on the
layout. Run `dart run pkgs/artisanal/example/tui/examples/list-fancy/main.dart` from the repo root to see the
pattern taken further: `s` toggles the spinner, `T`/`S` the title and
status bars, `H` the help menu, `a` adds an item, `x` deletes the chosen
one — each toggle visibly restyles the same list.

## Controls: checkboxes, radios, switches, sliders

Settings controls are widgets with value props and `Cmd?`-returning
callbacks:

```dart
Checkbox(
  value: basilChecked,
  onChanged: (value) {
    basilChecked = value;
    return null;
  },
  label: Text('Basil'),
)
```

`Radio<T>`, `Switch`, and `Slider` follow the same shape (`value:` +
`onChanged:`); `enabled: false` dims the control, removes it from Tab
order, and makes it ignore keys and clicks. The slider's characters are
constructor parameters (`activeTrackChar`, `inactiveTrackChar`,
`thumbChar`) — set them if the default track is not your look:

```dart
Slider(value: volume, min: 0, max: 100, thumbChar: '◆', onChanged: (v) => null)
```

The check mark, radio dot, and switch glyphs are fixed per widget; there is
no shared glyph table. If you need different marks, draw the rows with
`Text` and a `GestureDetector` and keep the checked set in your state.

## Layout and spacing: padding, gaps, containers

Spacing is ordinary layout, not a component table: `Style.padding(...)`,
`Container` padding, `Row`/`Column` `gap:`, and `Expanded` shares. A raised
field or a filled button is a `Container` around the control:

```dart
Container(
  padding: const EdgeInsets.symmetric(horizontal: 2),
  color: theme.primary,
  child: Text('Save', style: Style().foreground(theme.onPrimary)),
)
```

Tabs that run down the side of a screen are a `Column` of selectable rows
with a bar beside the open one — apply the theme styles yourself:

```dart
Column(
  children: [
    for (final page in pages)
      Text(
        '${page.value == open ? '▌' : ' '} ${page.label}',
        style: page.value == open ? theme.titleSmall : theme.bodyMedium,
      ),
  ],
)
```

The same goes for a prompt drawn beside a field: a `Row` with your label
`Text` and an `Expanded` `TextField` does it, and an italic placeholder is
a theme edit rather than a per-instance map.

## Panels, dialogs, scroll areas

`Dialog` (via `Dialog.showAlert` / `Dialog.showConfirm`) draws a bordered box and traps focus
inside it; center one with `Align` inside a `Stack` and keep one cell of
padding inside the border. `DataTable` aligns rows and columns and handles
the keyboard — right-align numeric columns in your column definitions.
`ScrollArea`/`Scrollbar` own scrolling; omit the `Scrollbar` to give the
content every column. `TreeView<T>` draws nested nodes with fixed markers
and indent — for custom markers, render the visible rows from
`TreeViewNode` data in your own widget and handle Right/Left expansion
yourself.

If a terminal or font cannot draw box-drawing or block
characters, widgets that use them still draw them — there is no ASCII glyph
set to switch the app over. Avoid those widgets on such a terminal, or draw
the affected rows as plain text. Color output itself degrades more
gracefully: see [color profiles](../behaviors/colorprofile.md).
