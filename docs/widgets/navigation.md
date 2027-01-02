# Navigation and multi-step screens

Use `Tabs` or `NavigationList` to change what's visible within a screen.
Use a `Navigator` when opening a detail should add a Back action. For a
sequence of questions with shared answers, use `Wizard`.

## Tabs and Breadcrumbs

`Tabs` draws the bar, not the panel below it. Keep the zero-based `index`
in the parent and use it to choose both the active tab and its content.
Disabled `TabItem`s are skipped during keyboard navigation.

Press **Left** or **Right** to switch panels. With `wrap: true`, moving past
the last tab returns to the first.

```dart run widget=buildDemo id=navigation_tabs
import 'package:artisanal_widgets/app.dart';
import 'package:artisanal_widgets/widgets.dart';

class Inbox extends StatefulWidget {
  @override
  State<Inbox> createState() => _InboxState();
}

class _InboxState extends State<Inbox> {
  int index = 0;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Tabs(
        tabs: const [TabItem('Unread'), TabItem('Archive')],
        index: index,
        autofocus: true,
        wrap: true,
        onChanged: (next) {
          setState(() => index = next);
          return null;
        },
      ),
      Text(index == 0 ? 'Review the release notes' : 'No archived mail'),
    ],
  );
}

ArtisanalApp buildDemo() => ArtisanalApp(home: Inbox());

Future<void> main() async {
  await runWidgetApp(buildDemo());
}
```

`Breadcrumbs` shows a path rather than peer views. Give each ancestor a
`BreadcrumbItem('Projects', onTap: ...)` that returns to that level. The last
item identifies the current location and stays noninteractive unless you set
`interactiveLast: true`.

## NavigationList

Use `NavigationList<T>` for a menu users can search by typing. Set `labelOf`
for display and `keyOf` to preserve identity when the items reorder. Arrows
move the highlight; **Enter** activates through `onChanged`. Supply `value`
to control the active item or `defaultValue` to seed it once.

For batch actions, set `selectionMode: NavigationSelectionMode.multiple`.
**Space** toggles membership and **Shift+Space** extends a range. Read
`onSelectionChanged` separately from activation so opening one item doesn't
discard a selection.

## Sidebar, SplitView and ResizableSplitView

Use `Sidebar` for a persistent menu with a fixed `width` in columns. Its
`sidebar` can be a `NavigationList` and its `child` the active view.
`SplitView` instead divides the available space by `firstFlex` and
`secondFlex`. Set `axis: Axis.vertical` to stack panes.

Use `ResizableSplitView` when readers should adjust the divider. Start with
`initialFirstExtent`, or store `firstExtent` and update it in `onChanged`.
Set `minFirstExtent` and `minSecondExtent` to keep both panes usable.
Drag the separator or focus it and use arrows along the split axis.

Compare the pane widths in the examples below: the sidebar keeps its column
count while the split panes share the remaining space by ratio.

<ExampleEmbed category="widgets" slug="splitview_sidebar" />

## Drawer

Choose `Drawer` when a persistent sidebar would squeeze the content.
Keep the main screen in `child` and the temporary menu in `drawer`. Set
`open` to show it and reset that flag in `onDismiss`. With `dismissible`
enabled, **Escape** or a click on the backdrop requests dismissal. Close it
in the menu's activation callback too.

## Navigator, PageRoute and RouteScope

`ArtisanalApp(home: ...)` installs a `Navigator`. Look it up with a context
**below** the app, as the `Builder` does here. `pushNamed` first checks exact
names, then patterns. The navigator installs `RouteScope` so descendants can
read `Route.of(context)?.settings`, including captured `pathParameters`
and any separate `arguments` passed by the caller.

Press **Enter** to open build 42, then **Escape** to pop back. The detail
reads the build number from the route rather than from the button.

```dart run widget=buildDemo id=navigation_build
import 'package:artisanal_widgets/app.dart';
import 'package:artisanal_widgets/widgets.dart';

ArtisanalApp buildDemo() => ArtisanalApp(
  home: Builder(
    builder: (context) => Center(
      child: Button(
        label: 'Open build 42',
        autofocus: true,
        onPressed: () {
          Navigator.of(context).pushNamed('/builds/42');
          return null;
        },
      ),
    ),
  ),
  routes: {
    '/builds/:id': (_) => Builder(
      builder: (context) {
        final id = Route.of(context)?.settings.pathParameters['id'];
        return Center(child: Text('Build $id passed.\nEsc to return.'));
      },
    ),
  },
);

Future<void> main() async {
  await runWidgetApp(buildDemo());
}
```

For a one-off screen use `pushWidget`, or `push` a `PageRoute<T>` for custom
settings and transitions. The returned future completes with the result of
`pop(result)`. Use `DialogRoute` for a dialog with a barrier, or `PageRoute`
for a full-screen blocking page. `PopBehavior` configures keyboard Back; by default
**Escape** pops when there's a previous route and **Backspace** doesn't.
Attach a `NavigatorObserver` to track stack changes.

Select the counter example with **Up/Down** and **Enter**. Change its value
with **+** or **-**, then press **Enter** to return a result.

<ExampleEmbed category="widgets" slug="navigator" />

## Navigator.pages and restoration scopes

When app state determines the whole stack, pass `pages` to `Navigator`
instead of `home` or `routes`. Build a bottom-first list of `TerminalPage`
objects with stable keys. A retained key preserves the route's state.
Use `onPopPage` to decide whether to accept a pop and keep the backing list
in sync so a removed detail doesn't reappear on rebuild.

To remember a field after a page leaves the stack, give the page a
`restorationId`. `PageRoute` then installs a `RestorationScope` to namespace
its values. Use `RestorableStateMixin` and call `registerRestorable` in
`initState` with save and restore callbacks. `Navigator` supplies an in-memory
bucket; put `RestorationBucketScope` above it with a retained map to survive
replacing the navigator. This doesn't persist data across process restarts.

## Router and MemoryRouteInformationProvider

Use `Router<T>` when a location such as `/builds/42` must drive the screen.
Wrap it in `MemoryRouteInformationProvider` with `initialRouteInformation`
and call `updateRouteInformation` on the provider state to simulate a new
deep link. `RouteInformationParser<T>` converts the location to a configuration;
`RouterDelegate<T>` applies it in `setNewRoutePath` and builds the view.
Implement `restoreRouteInformation` to report changes back to the provider.

Pass a `RootBackButtonDispatcher` to offer **Escape** to `popRoute` before
the inner navigator handles it. A nested router can use a
`ChildBackButtonDispatcher` to take priority while its pane is active.

## StepIndicator and Wizard

`StepIndicator` only reports progress. Supply `StepItem`s with individual
`StepStatus` values for errors or skipped work, or set `current` to a
zero-based index to mark earlier steps complete and that step active.

`Wizard` collects answers. Give each `WizardFormStep` a distinct key and
choose `textInput`, `password`, `confirm`, `select` or `multiSelect`.
Use `conditional` for follow-up questions based on earlier answers and
`group` for related prompts. `onCompleted` receives the answers by key;
handle cancellation separately in `onCancelled`.

Enter a project name, press **Enter** to advance and use arrows to choose an
option. **Space** toggles a multi-select choice; **Escape** cancels.

<ExampleEmbed category="widgets" slug="wizard" />
