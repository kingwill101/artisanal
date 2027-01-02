# Dialogs and overlays

Use a dialog when the user must answer before continuing. Use an overlay
for floating content that can coexist with the screen below. The dialog
helpers need a `BuildContext` below a `Navigator`; `ArtisanalApp(home: …)`
provides one for the home widget.

## DialogAlert and DialogConfirm

`DialogAlert.show(context, title: …, message: …)` waits for acknowledgement.
**Enter** and **Esc** both close it. Use `DialogConfirm.show` when the
answer changes what happens next. Only `true` means approval: a cancellation
or dismissal can return `false` or `null`.

Activate **Publish** with a click or **Enter**. Confirm is selected initially.
Use **←** or **→** to change the selection, then press **Enter**.
Try **Esc** on the next run and compare the status.

```dart run widget=buildDemo id=dialogs_confirm
import 'package:artisanal_widgets/app.dart';
import 'package:artisanal_widgets/widgets.dart';

class PublishDemo extends StatefulWidget {
  PublishDemo({super.key});

  @override
  State<PublishDemo> createState() => _PublishDemoState();
}

class _PublishDemoState extends State<PublishDemo> {
  String status = 'Ready';

  Future<void> confirm(BuildContext context) async {
    final approved = await DialogConfirm.show(
      context,
      title: 'Publish this draft?',
      confirmLabel: 'Publish',
    );
    if (!mounted) return;
    setState(() => status = approved == true ? 'Published' : 'Cancelled');
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Text('Last attempt: $status'),
      Button(
        label: 'Publish',
        autofocus: true,
        onPressed: () {
          confirm(context);
          return null;
        },
      ),
    ],
  );
}

ArtisanalApp buildDemo() => ArtisanalApp(home: PublishDemo());

Future<void> main() async {
  await runWidgetApp(buildDemo());
}
```

## DialogPrompt

Use `initialValue` for editable text and `placeholder` for the field's
prompt. `DialogPrompt.show` returns the submitted string or `null`
on cancellation. Decide separately what an empty answer means.

Click **Rename**, type a name and press **Enter**. Reopen the prompt to
edit it. **Esc** or a blank submission keeps the previous name in this demo.

```dart run widget=buildDemo id=dialogs_rename
import 'package:artisanal_widgets/app.dart';
import 'package:artisanal_widgets/widgets.dart';

class RenameDemo extends StatefulWidget {
  RenameDemo({super.key});

  @override
  State<RenameDemo> createState() => _RenameDemoState();
}

class _RenameDemoState extends State<RenameDemo> {
  String name = 'Untitled';

  Future<void> rename(BuildContext context) async {
    final answer = await DialogPrompt.show(
      context,
      title: 'Project name',
      initialValue: name,
    );
    final next = answer?.trim();
    if (!mounted || next == null || next.isEmpty) return;
    setState(() => name = next);
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Text('Project: $name'),
      Button(
        label: 'Rename',
        autofocus: true,
        onPressed: () {
          rename(context);
          return null;
        },
      ),
    ],
  );
}

ArtisanalApp buildDemo() => ArtisanalApp(home: RenameDemo());

Future<void> main() async {
  await runWidgetApp(buildDemo());
}
```

## DialogSelect

For a fixed set of valid answers, pass `DialogSelectItem<T>` entries to
`DialogSelect.show<T>`. Give each item a readable `label` and a domain
`value`, such as a project ID. Group related choices with `category`,
add aliases with `searchTerms` and mark the active choice with `isCurrent`.

Type to filter, use **↑** and **↓** to highlight an item, then press
**Enter** to select it. The result is the **item**, not its value. Check
for `null` on dismissal before reading `item.value`. Use `onHighlightChanged`
for a preview rather than committing changes as the cursor moves.

## Custom Dialog panels and stacked routes

`Dialog` draws a panel. `Dialog.show<T>` presents it as a `DialogRoute<T>`
with a backdrop, trapped focus and a result. Supply `titleBuilder`,
`contentBuilder` and `actionsBuilder` for the standard layout, or `child`
for a fully custom panel. In an action, call `Navigator.of(ctx).pop(result)`
using the builder's context. The caller receives that result from `await`.

Open another dialog from a dialog action to stack routes. **Esc** targets
the top dialog; closing it restores the previous focus. Pass
`barrierDismissible: false` to prevent dismissal by tapping the backdrop.
For a completely different surface, `Navigator.of(context).showDialog`
accepts a widget builder without requiring a `Dialog` panel.

## Overlay and OverlayEntry

Use `Overlay` for a tooltip, popup or other independently positioned layer.
Start with a base `OverlayEntry` in `initialEntries`. From a descendant,
call `Overlay.of(context).insert(entry)` to put another entry on top.
Its `builder` can return a `Positioned` widget. Keep the entry so you can
call `markNeedsBuild()` when its data changes and `remove()` when finished.
Unlike a dialog route, insertion doesn't ask for a result or trap focus.

Press **a** a few times to add layers, **r** to remove the last one and
**c** to clear the added entries.

<ExampleEmbed category="widgets" slug="overlay" />

## Legacy DialogStack, Modal and FadeModalBarrier

These three widgets are deprecated. Prefer dialog routes for new code.
When maintaining an existing screen, check which widget owns visibility:

- `DialogStack.of(context)` returns `DialogStackState`. `push` adds a
  dialog, `pop` removes the top one, `replace` replaces the **entire**
  stack with one dialog, and `clear` closes them all. Only the top dialog
  is shown.
- `Modal` places `dialog` over `child` while `open` is true. The parent
  must change `open` in `onDismiss` to close it.
- `FadeModalBarrier` animates the dimming of `child` when `visible` changes.
  It supplies the backdrop, not the dialog content. Set `duration` and
  `opacity` to control the fade.

Press **m** to toggle the barrier. Toggle `dismissible` with **d** and
compare what happens when you click the visible backdrop.

<ExampleEmbed category="widgets" slug="fade_modal_barrier" />
