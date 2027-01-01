import 'dart:convert';

import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';

import '../server/live_demos.dart';
import '../server/repo_files.dart';
import 'package:jaspr_docs_shell/code_highlight.dart';
import 'live_demo.dart';
import 'live_demo_types.dart';

/// Reads `attributes[key]` case-insensitively: the HTML tokenizer lowercases
/// attribute names in markdown component blocks.
String? attr(Map<String, String> attributes, String key) {
  final direct = attributes[key];
  if (direct != null) return direct;
  final lower = key.toLowerCase();
  for (final entry in attributes.entries) {
    if (entry.key.toLowerCase() == lower) return entry.value;
  }
  return null;
}

/// Builds the client [LiveDemo] from markdown component attributes.
LiveDemo liveDemoFromAttributes(Map<String, String> attributes) {
  final demoId = attr(attributes, 'demo') ?? attr(attributes, 'demoid') ?? '';
  final title = attr(attributes, 'title') ?? attr(attributes, 'label') ?? demoId;
  return LiveDemo(
    demoId: demoId,
    title: title,
    caption: attr(attributes, 'caption') ?? defaultLiveDemoCaption,
    height: int.tryParse(attr(attributes, 'height') ?? '') ?? 320,
  );
}

String decodeFullSnippetSource(String? encoded) {
  if (encoded == null || encoded.isEmpty) return '';
  return utf8.decode(base64Url.decode(base64Url.normalize(encoded)));
}

/// Builds the server-rendered full-source snippet component produced by
/// [DartFenceSyntax] for explicitly marked Dart fences.
Component fullSnippetFromAttributes(Map<String, String> attributes) {
  final source = decodeFullSnippetSource(attr(attributes, 'data-source'));
  return FullSnippet(
    source: source,
    snippetId: attr(attributes, 'data-snippet-id'),
  );
}

const int _fullSnippetDemoHeight = 400;

/// Complete examples share a single preview/source window when runnable.
class FullSnippet extends StatelessComponent {
  const FullSnippet({required this.source, this.snippetId, super.key});

  final String source;

  /// Deterministic `snippet_<docslug>_<name>` id emitted by
  /// [DartFenceSyntax]; null for fences outside the published docs.
  final String? snippetId;

  @override
  Component build(BuildContext context) {
    final code = SnippetCodeView(
      source: source,
      previewLines: 15,
      title: 'Dart',
    );
    if (snippetId == null) return code;
    final demo = liveDemoMetaIndex()[snippetId];
    if (demo == null) {
      throw StateError('Missing preview $snippetId. Restart the development server or rebuild the site.');
    }
    final isConsole = demo.kind == 'console';
    return DemoWindow(
      source: source,
      split: demo.kind == 'widgets' || (isConsole && source.trim().split('\n').length <= 12),
      title: isConsole ? 'Console playback' : 'Dart',
      preview: LiveDemo(
        demoId: demo.id,
        title: isConsole ? 'Live console playback' : 'Live Dart example',
        caption: isConsole ? consolePlaybackCaption : defaultLiveDemoCaption,
        height: demo.height ?? _fullSnippetDemoHeight,
      ),
    );
  }
}

/// Server-rendered switch. Keeping the canvas mounted preserves app state,
/// scroll position and the terminal's measured size while reading source.
class DemoWindow extends StatelessComponent {
  DemoWindow({required this.title, required this.source, required LiveDemo preview, this.split = false, super.key})
      : preview = preview, viewId = preview.demoId;

  const DemoWindow.html({required this.title, required this.source, required this.preview, required this.viewId, this.split = false, super.key});
  final String title;
  final String source;
  final Component preview;
  final String viewId;
  final bool split;

  @override
  Component build(BuildContext context) {
    final name = 'view-$viewId';
    return figure(classes: 'run-snippet', [
      div(classes: split ? 'window snippet-window demo-window demo-split' : 'window snippet-window demo-window', [
        div(classes: 'demo-toolbar', [
          span(
            classes: 'window-dots',
            attributes: {'aria-hidden': 'true'},
            [
              for (var i = 0; i < 3; i++) span(classes: 'window-dot', []),
            ],
          ),
          span(classes: 'demo-filename', attributes: {'title': title}, [Component.text(title)]),
          div(
            classes: 'demo-switch',
            attributes: {'role': 'radiogroup', 'aria-label': 'View $title'},
            [
              for (final mode in ['Preview', 'Source', 'Split'])
                label([
                  input<bool>(
                    name: name,
                    type: InputType.radio,
                    checked: mode == (split ? 'Split' : 'Preview'),
                    attributes: {'data-view': mode},
                  ),
                  span([Component.text(mode)]),
                ]),
            ],
          ),
        ]),
        div(classes: 'demo-body', [
          preview,
          pre(
            classes: 'snippet-code snippet-scroll demo-source',
            attributes: {'tabindex': '0', 'aria-label': 'Dart source for $title'},
            [highlightedDartCode(source)],
          ),
        ]),
      ]),
    ]);
  }
}

/// Shared server code-window renderer used by [FullSnippet], [SnippetView],
/// and [ExampleEmbed]. Dart source is syntax-highlighted server-side and each
/// code pane is scroll-capped (`.snippet-scroll`) so long source never
/// stretches the page.
class SnippetCodeView extends StatelessComponent {
  const SnippetCodeView({
    required this.source,
    this.previewLines,
    this.title,
    this.extraMeta,
    super.key,
  });

  final String source;

  /// When non-null and the source is longer, show only these leading lines and
  /// put the full source inside `<details>`.
  final int? previewLines;

  final String? title;
  final String? extraMeta;

  @override
  Component build(BuildContext context) {
    final allLines = source.split('\n');
    if (allLines.isNotEmpty && allLines.last.isEmpty) allLines.removeLast();
    final total = allLines.length;
    final previewCount = previewLines;
    final isPartial = previewCount != null && total > previewCount;
    final visible = isPartial ? allLines.sublist(0, previewCount).join('\n') : allLines.join('\n');
    final full = allLines.join('\n');
    final displayTitle = title ?? 'Dart';
    final meta = isPartial ? 'lines 1-$previewCount of $total' : '$total lines';

    return figure(classes: 'run-snippet', [
      div(classes: 'window snippet-window', [
        div(classes: 'window-bar', [
          span(classes: 'window-dots', [
            span(classes: 'window-dot', []),
            span(classes: 'window-dot', []),
            span(classes: 'window-dot', []),
          ]),
          span(classes: 'window-title', [Component.text(displayTitle)]),
          span(classes: 'window-meta', [Component.text(extraMeta ?? meta)]),
        ]),
        pre(classes: 'snippet-code snippet-scroll', [
          highlightedDartCode(visible),
        ]),
        if (isPartial)
          details(classes: 'snippet-more', [
            summary([Component.text('Show full source ($total lines)')]),
            pre(classes: 'snippet-code snippet-full snippet-scroll', [
              highlightedDartCode(full),
            ]),
          ]),
      ]),
    ]);
  }
}

/// Server component shared by `<RunSnippet>` and the registry example pages.
///
/// The code shown is read from the repository source file at build time; the
/// [lines] argument narrows the visible slice without touching the source.
class SnippetView extends StatelessComponent {
  const SnippetView({
    required this.src,
    this.lines,
    this.demoId,
    this.height = 360,
    this.title,
    this.caption,
    super.key,
  });

  /// Repo-relative path, e.g. `pkgs/artisanal/example/tui/logs_demo.dart`.
  final String src;

  /// `full`/null for the whole file, or a 1-based `START-END` / `N` selector.
  final String? lines;

  /// Optional live demo to embed under the code.
  final String? demoId;
  final int height;
  final String? title;
  final String? caption;

  @override
  Component build(BuildContext context) {
    final source = readRepoText(src);
    final allLines = source.split('\n');
    if (allLines.isNotEmpty && allLines.last.isEmpty) allLines.removeLast();
    final total = allLines.length;

    var start = 1;
    var end = total;
    final spec = lines?.trim();
    if (spec != null && spec.isNotEmpty && spec.toLowerCase() != 'full') {
      final match = RegExp(r'^(\d+)(?:\s*-\s*(\d+))?$').firstMatch(spec);
      if (match == null) {
        throw ArgumentError.value(lines, 'lines', 'Expected "full", "N" or "START-END"');
      }
      start = int.parse(match.group(1)!);
      end = match.group(2) != null ? int.parse(match.group(2)!) : start;
      if (start < 1 || end < start || start > total) {
        throw RangeError('Invalid line range "$spec" for $src ($total lines)');
      }
      if (end > total) end = total;
    }

    final isPartial = start > 1 || end < total;
    final partial = allLines.sublist(start - 1, end).join('\n');
    final full = allLines.join('\n');
    final displayTitle = title ?? src.split('/').last;
    if (demoId != null && demoId!.isNotEmpty) {
      return DemoWindow(
        title: displayTitle,
        source: full,
        preview: LiveDemo(
          demoId: demoId!,
          title: displayTitle,
          caption: caption ?? defaultLiveDemoCaption,
          height: height,
        ),
      );
    }
    final meta = isPartial ? 'lines $start-$end of $total' : '$total lines';

    return figure(classes: 'run-snippet', [
      div(classes: 'window snippet-window', [
        div(classes: 'window-bar', [
          span(classes: 'window-dots', [
            span(classes: 'window-dot', []),
            span(classes: 'window-dot', []),
            span(classes: 'window-dot', []),
          ]),
          span(classes: 'window-title', [Component.text(displayTitle)]),
          span(classes: 'window-meta', [Component.text(meta)]),
        ]),
        pre(classes: 'snippet-code snippet-scroll', [
          highlightedDartCode(partial),
        ]),
        if (isPartial)
          details(classes: 'snippet-more', [
            summary([Component.text('Show full source ($total lines)')]),
            pre(classes: 'snippet-code snippet-full snippet-scroll', [
              highlightedDartCode(full),
            ]),
          ]),
      ]),
      if (caption != null && caption!.isNotEmpty) figcaption([Component.text(caption!)]),
    ]);
  }
}

/// Builds a [SnippetView] from markdown component attributes.
SnippetView snippetFromAttributes(Map<String, String> attributes) {
  final src = attr(attributes, 'src');
  if (src == null || src.isEmpty) {
    throw ArgumentError('RunSnippet requires a "src" attribute');
  }
  return SnippetView(
    src: src,
    lines: attr(attributes, 'lines'),
    demoId: attr(attributes, 'demo'),
    height: int.tryParse(attr(attributes, 'height') ?? '') ?? 360,
    title: attr(attributes, 'title'),
    caption: attr(attributes, 'caption'),
  );
}
