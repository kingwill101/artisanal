# Collections and scrolling

Choose a scroll surface by what you already have: a string, a widget subtree,
or a sequence of rows. Give it a finite height, either explicitly or with
`Expanded` inside a bounded `Column`. Otherwise the content can grow to its
full height and leave nothing to scroll.

## Viewport: browse rendered text

Use `Viewport` for a log or source listing that's already a string. Turn on
`softWrap` for prose, or keep lines intact and use `showLineNumbers` for
source. A `ViewportController` lets other controls move the view.

Scroll with the wheel or arrow keys. The numbers belong to the viewport,
not the log messages.

```dart run widget=buildDemo id=collections_log
import 'package:artisanal_widgets/app.dart';
import 'package:artisanal_widgets/widgets.dart';

ArtisanalApp buildDemo() => ArtisanalApp(
  home: Viewport(
    height: 8,
    content: List.generate(80, (i) => 'Processed batch ${i + 1}').join('\n'),
    showLineNumbers: true,
    showScrollbar: true,
  ),
);

Future<void> main() async {
  await runWidgetApp(buildDemo());
}
```

## SingleChildScrollView, ScrollView and ScrollArea

Use `SingleChildScrollView` around a form or a `Column` of controls. The
child stays mounted and gets unconstrained height, so put vertical `Expanded`
**outside** the scroll view. `ScrollView` is the compatibility alternative;
it also offers `autoCopySelectionOnMouseUp` for selectable content.

`ScrollArea` bundles `SingleChildScrollView`, optional `width`, `height` and
`padding`, and a scrollbar. For a growing transcript, `stickToEnd: true`
follows new output only if the reader was already at the bottom. This needs
the default controller or another `WidgetScrollController`.

## Scrollbar and ScrollBehaviorScope

For a custom `Scrollbar`, keep one controller in state and pass it to **both**
the bar and its scrollable child. Use `WidgetScrollController` for ordinary
widget content or `ListViewController` for a virtual list. The bar reserves
columns by default; `overlay: true` draws over the content instead.

Wrap several panes in `ScrollBehaviorScope` to share a wheel policy, not
their offsets. For example, `const ScrollBehavior(wheelStep: 1)` moves one
row per pulse. A pane's explicit `scrollBehavior` wins over the scope.

Drag the thumb, then use the wheel over the list. Both update the same offset.

<ExampleEmbed category="widgets" slug="scrollbar" />

## ListView and VirtualListView

`ListView(children: ...)` keeps every row mounted. `ListView.builder` creates
rows by index and `ListView.separated` inserts widgets between them. Both
still lay out the full list. For thousands of items, `VirtualListView.builder`
builds the visible range plus any `cacheExtentItems` you request.

Try **End**, **Home** and **Page Down**. Here `itemExtent` is the height of
one row in terminal cells. For wrapping rows, use `variableHeight: true`
and give `estimatedItemExtent` a typical height.

```dart run widget=buildDemo id=collections_jobs
import 'package:artisanal_widgets/app.dart';
import 'package:artisanal_widgets/widgets.dart';

ArtisanalApp buildDemo() => ArtisanalApp(
  home: VirtualListView.builder(
    height: 10,
    itemCount: 10000,
    itemExtent: 1,
    itemBuilder: (context, i) => Text('Job ${i + 1}'),
  ),
);

Future<void> main() async {
  await runWidgetApp(buildDemo());
}
```

## ListTile, ExpansionTile and Accordion

`ListTile` puts a `title` and optional `subtitle` between `leading` and
`trailing` widgets. Use `onTap` for an action; `selected` only describes
the current appearance. For settings, use `CheckboxListTile`, `SwitchListTile`
or `RadioListTile` and update the value in `onChanged`.

`ExpansionTile` can remember whether its `children` are visible. Seed it with
`initiallyExpanded`, or supply `expanded` and `onExpansionChanged` to control
it. `Accordion` always takes its `expanded` flag from you and reveals one
`child`. To keep only one section open, store the open section's ID and
compare it with each accordion's ID.

Click a section header to expand it, then toggle a setting inside the tile.

<ExampleEmbed category="widgets" slug="list_accordion" />

## DataTable and Pagination

`DataTable` takes string column labels and rows. Use `DataTable.cells` with
`DataTableCell` for per-cell alignment, styling or `columnSpan`. `Pagination`
reports a **one-based** page number; it doesn't fetch or slice the rows.

Click **Next** (**›** in compact mode) to see the last, shorter page.
The offset subtracts one before multiplying by the page size.

```dart run widget=buildDemo id=collections_pages
import 'package:artisanal_widgets/app.dart';
import 'package:artisanal_widgets/widgets.dart';

class Builds extends StatefulWidget {
  @override
  State<Builds> createState() => _BuildsState();
}

class _BuildsState extends State<Builds> {
  static const rows = [
    ['Linux', 'Passed'],
    ['Windows', 'Running'],
    ['macOS', 'Queued'],
  ];
  static const size = 2;
  int page = 1;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      DataTable(
        columns: const ['Target', 'Status'],
        rows: rows.skip((page - 1) * size).take(size).toList(),
      ),
      Pagination(
        page: page,
        pageCount: (rows.length / size).ceil(),
        onChanged: (next) {
          setState(() => page = next);
          return null;
        },
      ),
    ],
  );
}

ArtisanalApp buildDemo() => ArtisanalApp(home: Builds());

Future<void> main() async {
  await runWidgetApp(buildDemo());
}
```

## TreeView

Use `TreeView.model` with a `bubbles.TreeModel`. For concise entries, build
the model from nested `TreeViewNode<T>` values with `treeModelFromNodes`:
keep display text in `label` and the underlying object in `value` (required
in typed models unless `T` accepts the node itself). `TreeView.model`
defaults `showSelection` and `showExpandIndicators` to `true`; pass `false`
to render a plain list. Use `onSelected` for a preview and `onActivated` to
open the item.

Move with the arrows, press **Space** to toggle a branch and **Enter** to
activate a row.

<ExampleEmbed category="widgets" slug="tree-view" />

## FilePicker

For a real filesystem, start `FilePicker` at a directory path such as `'.'`.
Use **Up/Down** to highlight an entry, **Right** to enter a directory,
**Left** to go up and **Enter** to choose. `onSelected` receives a path
string. For a folder chooser, set `directoryAllowed: true` and
`fileAllowed: false`. `allowedExtensions` limits file choices, not directory
navigation. The starting directory isn't a sandbox.

## MonthlyCalendar

`MonthlyCalendar` displays the month containing the supplied `DateTime`.
It doesn't change dates on its own. Keep `selectedDate` in your screen and
change `month` when navigating. Use `markers: {DateTime(2027, 1, 15): '*'}`
to flag a deadline and `firstDayOfWeek: DateTime.sunday` for a Sunday start.
