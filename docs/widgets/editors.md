# Editors and diff review

Use an editor to change a document. To inspect a patch without changing
the source, pass unified diff text to a viewer instead. The examples use
`widgets.dart`; `editors.dart` also exports the three editors and their
input controllers.

## TextEditor: edit a draft

`TextEditor` adds line numbers, find and go-to-line to a multiline input.
Type a few lines, press **Ctrl+F** to search, then use
**Enter** and **Shift+Enter** to move between matches. Press **Esc** to
close search and **Ctrl+G** to jump to a line.

```dart run widget=buildDemo id=editor_draft
import 'package:artisanal_widgets/app.dart';
import 'package:artisanal_widgets/widgets.dart';

ArtisanalApp buildDemo() => ArtisanalApp(
  title: 'Draft',
  home: TextEditor(
    title: 'Release notes',
    autofocus: true,
    height: 5,
    showHelpBar: false,
    controller: TextAreaController(
      text: 'Added a search bar.\nFixed search in long files.',
    ),
  ),
);

Future<void> main() async {
  await runWidgetApp(buildDemo());
}
```

Keep the `TextAreaController` in your state if the parent rebuilds. Use
`onChanged` for live updates and `onSave` for **Ctrl+S**. The latter
receives the full text and returns a command or `null`; your app handles
persistence. The draft above stays in memory.

## CodeEditor: inspect source

`CodeEditor` adds syntax highlighting and a source preview. Set `language`
to match the file (the default is `dart`). For a narrow terminal, set
`showPreview: false` to keep just the editable source. Use `onGutterTap`
for line actions such as toggling a breakpoint.

In the example, type `TODO` to trigger a warning, then remove it and
press **Ctrl+S** to see the save status change.

<ExampleEmbed category="widgets" slug="code-editor" />

## MarkdownEditor: preview formatted text

Use `MarkdownEditor` when the reader should see the rendered document
rather than highlighted source. `height` sizes the input and
`previewHeight` sizes the preview, both in rows. Set `previewMaxWidth`
to check how paragraphs wrap at a particular reading width.

Change `#` to `##` and add a list item. Compare the source with the
preview as you type.

```dart run widget=buildDemo id=editor_markdown_preview
import 'package:artisanal_widgets/app.dart';
import 'package:artisanal_widgets/widgets.dart';

ArtisanalApp buildDemo() => ArtisanalApp(
  title: 'Checklist',
  home: MarkdownEditor(
    autofocus: true,
    controller: TextAreaController(text: '# Release\n\n- Run **tests**'),
    height: 4,
    previewHeight: 5,
    showHelpBar: false,
  ),
);

Future<void> main() async {
  await runWidgetApp(buildDemo());
}
```

## GitDiffViewer: read a patch

Pass the patch string to `GitDiffViewer(diff: patch)`. Leave `viewMode`
unset to let **v** cycle between unified, side-by-side and pretty views.
Setting a mode forces it again on rebuild. If a parent handles scrolling,
use `scrollable: false` and `fitContentHeight: true` for an inline patch.

Try **j** and **k** to scroll the sample patch, then switch views with
**v** and compare how the changed lines align.

<ExampleEmbed category="widgets" slug="git-diff" />

## DiffReviewPane: choose a file

Give `DiffReviewPane` a `files` list with one `DiffReviewFile` per path.
Supply `diff` for the patch and `additions` and `deletions` for the counts.
Use **Up** and **Down** to change files. Below `narrowBreakpoint` (90
columns by default), the list moves above the patch.

The pane tracks selection locally unless you supply
`onSelectedIndexChanged`. In that case, store the reported index and pass
it back as `selectedIndex` on rebuild.

## DiffReviewViewport: read inline discussions

For a patch with expandable comment threads, wrap a loaded `DiffReviewModel`
in a `DiffReviewController`. Pass it to `DiffReviewViewport` and build each
expanded thread with `threadBuilder(context, placement)`. Send selection
and expansion messages through `controller.update`; use
`controller.scrollController` to scroll code and comments together.

The viewport only mounts visible thread bodies. Keep unfinished replies
outside the builder, keyed by document, revision and thread ID, so scrolling
away and back doesn't discard a draft.
