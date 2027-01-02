# Text, images and selection

Use `Text` for a string, spans for emphasis within a sentence, and
`MarkdownText` for a document. If readers need to copy part of the output,
choose a [selection scope](#selecting-and-copying-text) as well.

## Labels and long lines

`Label('Branch')` is a short form of `Text` for a caption. It accepts
`style`; `Label.styled` requires one. Use `Text` when you need `textAlign`,
`maxWidth`, `softWrap` or `overflow`.

For a description, leave wrapping on. For a path in a single-row list,
turn it off and use `TextOverflow.ellipsis` to signal missing content.
`TextOverflow.clip` cuts at the boundary without a marker. Measure the
available width in terminal columns, not the string's length.

In a local copy, change `maxWidth` on both lines to compare how much of
the same path fits.

```dart run widget=buildDemo id=text_path_width
import 'package:artisanal_widgets/app.dart';
import 'package:artisanal_widgets/widgets.dart';

ArtisanalApp buildDemo() {
  const path = 'reports/weekly/releases/linux/results.txt';
  return ArtisanalApp(
    title: 'Report path',
    home: Column(
      children: [
        SizedBox(height: 3),
        Label('List row'),
        Text(path, maxWidth: 24, softWrap: false, overflow: TextOverflow.ellipsis),
        SizedBox(height: 1),
        Label('Details'),
        Text(path, maxWidth: 24),
      ],
    ),
  );
}

Future<void> main() async {
  await runWidgetApp(buildDemo());
}
```

## Styled spans and icons

Use `Text.rich` to keep a sentence together while styling individual words.
Each `TextSpan` can have its own text and nested `children`. `RichText`
takes the same tree as a named `text:` argument. With `Text.rich` you can
also supply a base style on the widget itself.

`style` takes an Artisanal `Style`. `textStyle` applies immutable text
settings after that style. Create a fresh `Style()` for a local change
rather than mutating a shared theme style.

Here the check mark and the word **Passed** convey the same result. Even
if the terminal font lacks the glyph, the line still makes sense.

```dart run widget=buildDemo id=text_result_spans
import 'package:artisanal/style.dart' show Style;
import 'package:artisanal_widgets/app.dart';
import 'package:artisanal_widgets/widgets.dart';

ArtisanalApp buildDemo() => ArtisanalApp(
  title: 'Test result',
  home: Row(
    gap: 1,
    children: [
      Icon(Icons.check),
      Text.rich(
        TextSpan(
          children: [
            TextSpan(text: 'Passed', style: Style()..bold()),
            const TextSpan(text: ' in 12 seconds'),
          ],
        ),
      ),
    ],
  ),
);

Future<void> main() async {
  await runWidgetApp(buildDemo());
}
```

`Icon` renders a Unicode glyph. Pick a constant such as `Icons.arrowRight`
or pass a code point with `Icon(const IconData(0x2192))`. For a large
multi-line heading, use `AsciiText(data: 'OK')`. `StyledAsciiText` adds a
`style` argument. Both default to `StandardFont` and can wrap words at
`maxWidth`.

Press **a** to cycle alignment and **o** to compare overflow settings
on styled spans. Press **q** to quit.

<ExampleEmbed category="widgets" slug="rich_text" />

## Markdown and links

`MarkdownText(data: source, maxWidth: 60)` renders headings, lists,
tables and code blocks from one string. Use `options` for
`AnsiRendererOptions`. Unlike `Text`, the Markdown widget's `textStyle`
takes a `Style` for paragraphs and list items.

Markdown links open in the system browser by default. Set `openLinksOnTap`
to `false` to disable automatic opening, or handle URLs yourself with
`onLinkTap`. For an individual link, `HyperlinkText` uses the terminal's
OSC 8 hyperlink support. Set `showUrl: true` to print the address alongside
a distinct label so readers can use it even without that support.

Compare the Markdown list with the separate link below it. The URL stays
visible without needing to hover.

```dart run widget=buildDemo id=text_release_notes
import 'package:artisanal_widgets/app.dart';
import 'package:artisanal_widgets/widgets.dart';

ArtisanalApp buildDemo() => ArtisanalApp(
  title: 'Release notes',
  home: Column(
    gap: 1,
    children: [
      MarkdownText(
        data: '## Changes\n\n- **New:** CSV export\n- Fixed empty reports',
        maxWidth: 40,
      ),
      HyperlinkText(
        label: 'Dart docs',
        url: 'https://dart.dev',
        showUrl: true,
      ),
    ],
  ),
);

Future<void> main() async {
  await runWidgetApp(buildDemo());
}
```

Press **t** to cycle through Markdown samples and compare how headings,
tables and code use the available width. Press **q** to quit.

<ExampleEmbed category="widgets" slug="markdown_text" />

## Images

`Image(image: FileImage('preview.png'), width: 24, height: 8)` requests a
24-column, 8-row preview. Swap in `MemoryImage(bytes)` for encoded
`Uint8List` data or `NetworkImage(url)` for a remote image. Set
`maximumBytes` on the provider to limit encoded input. Supply `placeholder`
and `errorWidget` so loading and failure are distinguishable.

`BoxFit.contain` keeps the whole image visible. `BoxFit.cover` fills the
box by cropping; `BoxFit.fill` can distort the proportions. The default
`ImageRenderMode.unicodeBlocks` works without a graphics protocol. Choose
`ImageRenderMode.auto` to let terminal capabilities guide the choice of
Kitty, iTerm2, Sixel or block rendering.

## Selecting and copying text

Import `package:artisanal_widgets/selection.dart` for selection widgets.
It also exports `widgets.dart`. By default, selection is scoped: a
`SelectableText` works on its own, and a `SelectionArea` lets a drag
continue across multiple selectable children.

Drag from the first line into the second. With text selected, press
**Ctrl+C** to copy the combined text.

```dart run widget=buildDemo id=text_copy_report
import 'package:artisanal_widgets/app.dart';
import 'package:artisanal_widgets/selection.dart';

ArtisanalApp buildDemo() => ArtisanalApp(
  title: 'Copy report',
  home: SelectionArea(
    child: Column(
      children: [
        SelectableText('Build 1042'),
        SelectableMarkdownText(data: '**Result:** passed'),
        SelectableView('Duration: 12 seconds'),
      ],
    ),
  ),
);

Future<void> main() async {
  await runWidgetApp(buildDemo());
}
```

- `SelectableRichText(text: span)` preserves a `TextSpan` tree.
  Set `selectionHighlightStyle` on a span to customize its highlight.
- `SelectableMarkdownText(data: source)` makes rendered Markdown selectable.
  `SelectableView` accepts an existing string or runtime `View` without
  requiring you to rebuild it as spans.
- `SelectionArea` creates a `SelectionController` unless you pass one.
  Keep your own controller to call `clearSelection()`. Use
  `onSelectionChanged` for live updates, including clearing, or
  `onSelectionEnd` for a completed, nonempty user selection.

To include ordinary `Text` in a screen-wide drag, set `textSelectionMode`
on `ArtisanalApp` to `TextSelectionMode.global`. The app installs
`GlobalSelectionScope`; read `modeOf(context)` on that class for the
active mode or `maybeOf(context)` for the global controller. The controller
is null in `scopedOnly` and `disabled` modes.

Drag across the same lines in each mode: **1** selects globally, **2**
limits selection to selectable regions and **3** disables selection.
Press **m** to cycle modes or **q** to quit.

<ExampleEmbed category="widgets" slug="selection" />
