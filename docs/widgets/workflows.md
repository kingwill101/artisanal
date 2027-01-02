# Prompts, actions and history

Build a prompt workflow around state your app owns: the current input,
saved drafts, pending requests and completed actions. The widgets below
display that state and report user choices.

## AutocompleteOverlay: suggest commands and mentions

`detectAutocompleteQuery` reads the token ending at the cursor. A leading
`/` identifies a command and `@` identifies a mention. Choose candidates
for that trigger before calling `filterAutocompleteItems`.

Type `/` to list commands, then add `re` to narrow the list. Delete the slash
to hide the panel. This example filters at the end of the input.

```dart run widget=buildDemo id=workflow_suggestions
import 'package:artisanal_widgets/app.dart';
import 'package:artisanal_widgets/widgets.dart';

class CommandPrompt extends StatefulWidget {
  CommandPrompt({super.key});

  @override
  State<CommandPrompt> createState() => _CommandPromptState();
}

class _CommandPromptState extends State<CommandPrompt> {
  AutocompleteQuery? query;

  @override
  Widget build(BuildContext context) {
    final active = query;
    return Column(
      children: [
        TextField(
          autofocus: true,
          placeholder: 'Type / for commands',
          onChanged: (text) => setState(() {
            query = detectAutocompleteQuery(text);
          }),
        ),
        if (active != null && active.trigger == AutocompleteTrigger.slash)
          AutocompleteOverlay(
            items: filterAutocompleteItems(const [
              AutocompleteItem(id: 'help', label: '/help'),
              AutocompleteItem(id: 'review', label: '/review'),
            ], active.query),
          ),
      ],
    );
  }
}

ArtisanalApp buildDemo() => ArtisanalApp(
  title: 'Commands',
  home: CommandPrompt(),
);

Future<void> main() async {
  await runWidgetApp(buildDemo());
}
```

The overlay displays `selectedIndex`; the host handles navigation and
acceptance. On acceptance, write the result of
`applyAutocompleteInsertion(text, query, item.textToInsert)` back to the
field. For mid-line edits, pass the same `cursor` offset to detection and
insertion. To favor frequent and recent choices, keep a `FrecencyStore`,
call `store.touch(item.id)` on acceptance and pass `frecency: store`
when filtering.

## PromptHistory and PromptStash: recall or resume

Keep a `PromptHistory` and call `history.push(input)` on submission. Bind **Up** to
`history.move(-1, currentInput)` and **Down** to `history.move(1, currentInput)`.
Replace the field only for a non-null result. Moving past the newest entry
restores the draft you were typing.

For unfinished work, call `stash.push(input, label: 'Release')` on a
`PromptStash` and render `stash.entries` yourself, newest first. Restore
`entry.input` or call `stash.removeAt(storageIndex)` and rebuild. Both
stores are in memory.

## Prompt footer: show available actions

Place your action `Button`s on the left of a footer row and shortcut
hints such as `(key: 'enter', description: 'confirm')` as text on the
right. Wire the advertised keys in the parent; a hint alone doesn't
register a shortcut.

## Tool progress

Report a tool invocation with your app's own state: a one-line `Text`
label for the call, expanding to detail such as a
[`GitDiffViewer`](editors.md#gitdiffviewer-read-a-patch) in a `Card` or
`Frame` once a result exists. The presentation does not execute the tool.

## Request approval with buttons and keys

Build the prompt from `Button`s and a `KeyboardListener`: the host owns
the choice type, the keyboard hints, and enforcing the decision. The demo
below defines its own choice enum.

Click an action or press **y** to allow, **a** to always allow, or **n**
to reject. This demo only displays your choice. It reads no files and
doesn't save permissions, even if you choose **always**.

```dart run widget=buildDemo id=workflow_permission
import 'package:artisanal_widgets/app.dart';
import 'package:artisanal_widgets/widgets.dart';

enum ApprovalChoice { allow, always, reject }

class Approval extends StatefulWidget {
  Approval({super.key});

  @override
  State<Approval> createState() => _ApprovalState();
}

class _ApprovalState extends State<Approval> {
  ApprovalChoice? choice;

  void choose(ApprovalChoice value) => setState(() => choice = value);

  @override
  Widget build(BuildContext context) {
    final result = choice;
    if (result != null) return Text('Decision: ${result.name}');
    return KeyboardListener(
      onKey: (msg) {
        switch (msg.key.char) {
          case 'y': choose(ApprovalChoice.allow);
          case 'a': choose(ApprovalChoice.always);
          case 'n': choose(ApprovalChoice.reject);
        }
        return null;
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Read CHANGELOG.md?'),
          Text('Demo only. No permissions saved.'),
          Row(children: [
            Button(label: 'Allow (y)', onPressed: () { choose(ApprovalChoice.allow); return null; }),
            Button(label: 'Always (a)', onPressed: () { choose(ApprovalChoice.always); return null; }),
            Button(label: 'Reject (n)', onPressed: () { choose(ApprovalChoice.reject); return null; }),
          ]),
        ],
      ),
    );
  }
}

ArtisanalApp buildDemo() => ArtisanalApp(
  title: 'Approval',
  home: Padding(
    padding: const EdgeInsets.only(top: 3),
    child: Approval(),
  ),
);

Future<void> main() async {
  await runWidgetApp(buildDemo());
}
```

Show what would change above the buttons. Only offer an **always** action
if your app can remember and enforce the intended scope of approval.

## Explain a recommendation

Explain a recommendation with your own disclosure state:
a summary line first, then supporting detail revealed by a level or
toggle your app controls. Compare what a reader learns from the summary
alone versus the full breakdown.

## ReplayEventPanel: inspect one event

Pass one `ReplayEventPresentation` as `presentation` to show a selected
event. Use `maxDetailLines` to keep a long event from crowding out the
history beside it.

## ReplayEventHistoryBrowser and ReplayEventHistoryPanel: browse events

Use `ReplayEventHistoryBrowser` when filter, grouping and expansion belong
together. Pass `events` and a `ReplayEventHistoryState` as `state`. In
`onStateChanged`, store the new state, rebuild and return `null` if no
command is needed.

Use `ReplayEventHistoryPanel` if you already manage those controls
separately. Pair `filter`, `mode` and `expanded` with `onFilterSelected`,
`onModeSelected` and `onExpandedChanged`. For example, filter to
`ReplayEventHistoryFilter.renderCaptures` and switch between flat and
grouped views without changing the underlying event list.

## HistoryPanel: show undo and redo

Use `HistoryPanel` for reversible edits rather than replay events.
Populate `undoItems` and `redoItems` with `HistoryEntry` descriptions
from your command stacks. The marker shows the current position; your
app performs undo and redo and refreshes both lists.

Compare compact and full modes below. Look for the overflow indicators
that appear when entries exceed `compactLimit`.

<ExampleEmbed category="widgets" slug="history_panel" />
