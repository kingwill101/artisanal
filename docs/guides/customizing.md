# Customize components


A component carries the behavior: its keys, focus, selection, scrolling, and
clicks. How it looks is yours to change, and the lightest change is usually
enough. Artisanal has no single theme/glyphs/spacing table that every
component reads, so the four upstream ways in map to Artisanal idioms like
this:

| What to change       | Upstream                      | Artisanal equivalent                                                        |
| -------------------- | ----------------------------- | --------------------------------------------------------------------------- |
| Colors and attributes | `theme` role on the app or instance | `Theme.copyWith(...)` on `ThemeScope` for widgets; a `Style` you pass to the widget or apply in a bubble's `view()` |
| Characters           | `glyphs` table                | No shared table — most glyphs are fixed per component; see the honest notes below |
| Cells between parts  | `spacing` table               | `Style.padding(...)`, `Container` padding, `Row`/`Column` `gap`             |
| Layout and content   | A body that draws the parts itself | A custom `view()` (bubbles) or `build()` (widgets) that draws the items itself |

The rest of this guide walks the upstream examples and shows the Artisanal
shape for each. Where Artisanal has no equivalent, it says so in one line
rather than inventing API.

## Colors: one theme for the app, styles per instance

For widget apps, the app-wide palette is a `Theme`. Start from a built-in
theme and override only the roles you need:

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
  print(theme.primary);
}
```

Pass that theme with `ArtisanalApp(theme: ..., darkTheme: ...)` and every
widget that reads `ThemeScope.of(context)` follows it. Per instance, wrap or
style the one widget: a `Container` takes `color:`/`decoration:`, a `Text`
takes `style:`, and a `Checkbox`/`Switch`/`Slider` takes its own colors.
For bubbles (the `package:artisanal/bubbles.dart` models), there is no theme
parameter; the bubble renders a `String`, so you style the result — or fork
the bubble's `view()` — at the composition site.

To set a background that stays readable on any terminal, keep the two
surfaces derived from the terminal's own background instead of fixing hex
values: widgets already do this through `AdaptiveColor` and the adaptive
theme. See [Design](design.md).

## List

Upstream draws each list item on two rows through an `Item` body, keeping the
component's click handling and highlight style. Artisanal's `ListModel`
takes an item delegate instead of a body:

```dart
final list = ListModel(
  items: ['Ada', 'Lin'].map(StringItem.new).toList(),
  delegate: DefaultItemDelegate(),
  height: 6,
  showFilter: true,
);
```

`DefaultItemDelegate` renders one row per item with the highlight already
applied. A two-row item needs a custom delegate whose `render` returns the
two styled lines — that is the Artisanal equivalent of an item body, and the
keys, scrolling, and filtering keep working because they never depended on
the layout. There is no per-instance `theme`/`glyphs`/`spacing` prop on
`ListModel`; the delegate owns the look.

## Checkbox and radio groups

Artisanal widgets give you `Checkbox`, `Radio<T>`, `CheckboxListTile`, and
`RadioListTile<T>` instead of group components with glyph tables:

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

Honest limit: the check mark glyph and the gap beside it are not configurable
through a glyphs table. If you need other marks (for example `✓`/`·`), draw
the rows yourself with `Text` and a `GestureDetector`, and keep the checked
set in your model — the keys work as before because you handle them.

For the TEA side, `MultiSelectModel` and `SelectModel` from
`package:artisanal/bubbles.dart` cover the same ground as string-rendered
models; their marks are fixed too.

## Tabs down the side

`Tabs` in `artisanal_widgets` draws a tab row you then lay out wherever you
like; the tab strip itself is horizontal. A vertical tab column is your own
`Column` of selectable rows with a bar beside the open one:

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

There is no `Item` body part with a ready-made `item.style`; you apply the
theme styles yourself, as above.

## Table

`DataTable` aligns rows and columns and handles the keyboard. Column widths
and right-alignment for numbers are properties of the table you build; there
is no `spacing.columnGap` or header/highlight role table. Style the header
row with theme styles on the header cells, and the highlighted row with the
table's own selection styling.

## Tree

`TreeView<T>` draws nested nodes and expands/collapses with the arrow keys.
The fold markers and the indent per level are fixed by the widget; there is
no `glyphs: { expanded: '−', collapsed: '+' }` or `spacing.indent` override.
Honest limit: for custom markers or a deeper indent, render the visible rows
from your own model — `TreeViewNode` gives you the data, and right/left arrow
handling is a few lines in `handleUpdate`.

## Select

`Select<T>` and `DropdownButton<T>` cover the dropdown. The open/closed
arrows and the chosen-item check are part of the widget's drawing; there is
no glyphs table to swap them. Style the field and the open list with theme
roles, and size the open list with its own constraints.

## Button

`ElevatedButton` and its siblings take a `style:` (or theme button styles)
for colors and padding. A filled button with no brackets is the default
look for a styled button — bracket glyphs are not a setting to clear:

```dart
Container(
  padding: const EdgeInsets.symmetric(horizontal: 2),
  color: theme.primary,
  child: Text('Save', style: Style().foreground(theme.onPrimary)),
)
```

## Switch

`Switch` toggles a boolean with its own styling hooks. Honest limit: the
track-and-knob glyphs (`━━●` / `●──`) are not configurable; a switch drawn
that way is a `GestureDetector` around two `Text` rows in your own view.

## Slider

`Slider` steps a value in a range with arrow keys and clicks, and its
characters are constructor parameters (`activeTrackChar`, `inactiveTrackChar`,
`thumbChar`) — the one component here whose glyphs are yours to set. To put
the value above the track, lay out a `Column` with your value `Text` over
the `Slider` — the slider keeps its keys and drags because they live in the
widget, not the layout.

## Input and textarea

`TextField` and `TextArea` take `prompt:`, `placeholder:`, width/height, and
theme editor tokens. Draw a prompt beside the field yourself, as upstream
does:

```dart
Row(
  children: [
    Text('› ', style: Style().foreground(theme.primary)),
    Expanded(child: TextField(placeholder: 'Search')),
  ],
)
```

An italic placeholder is a theme edit: set the editor placeholder style in
your `Theme.copyWith(...)` rather than a per-instance `theme` map. A raised
surface behind a textarea is a `Container` with `color: theme.surface`
around it — the instance `style: { bg: ... }` prop maps to that container.

## Dialog

`Dialog`, `DialogAlert`, and `DialogConfirm` draw a bordered box over the
screen and trap focus inside it. Border style comes from the theme and the
`Style` you apply; there is no `glyphs.border: 'double'` or
`theme.border` role per instance. Center it with `Align`/`Center` inside a
`Stack`, and put one cell of padding inside the border so the title does
not touch it.

## Scroll areas

`ScrollArea` and `Scrollbar` handle scrolling and the bar. The thumb/track
glyphs are fixed; honest limit: a block thumb (`█` on `░`) is not a setting.
`Scrollbar` can be omitted to give the content every column, which is the
equivalent of `scrollbar: false`.

## Terminals without the default glyphs

There is no `asciiGlyphs` full-set table in Artisanal, and no app-wide
glyphs option to switch by `TERM`. Honest limit: if a terminal or font
cannot draw box-drawing or block characters, the affected widgets still draw
them. The practical workaround today is to avoid those widgets on that
terminal, or draw the affected rows as plain text yourself. `Style` also
renders with a reduced profile on terminals that report fewer colors — see
[color profiles](../behaviors/colorprofile.md).
