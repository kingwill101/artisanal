import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';

import '../server/live_demos.dart';
import '../server/repo_files.dart';

import 'package:jaspr_docs_shell/code_highlight.dart';

import 'live_demo.dart';
import 'live_demo_types.dart';

/// Render static fences, runnable inline examples and file embeds.
Component snippetFromAttributes(Map<String, String> attributes) {
  final file = attributes['src'];
  final source = file == null
      ? decodeDartFenceSource(attributes['data-source'])
      : readRepoText(file).replaceFirst(RegExp(r'\n$'), '');
  final id = attributes['data-snippet-id'];
  if (id == null) return SnippetCodeView(source: source, previewLines: 15, title: 'Dart');
  final demo = liveDemoMetaIndex()[id];
  if (demo == null) {
    throw StateError('Missing preview $id. Restart the development server or rebuild the site.');
  }
  final console = demo.kind == 'console';
  final filename = file?.split('/').last;
  return DemoWindow(
    source: source,
    split: file == null && (demo.kind == 'widgets' || (console && source.trim().split('\n').length <= 12)),
    title: filename ?? (console ? 'Console playback' : 'Dart'),
    preview: LiveDemo(
      demoId: id,
      title: filename ?? (console ? 'Live console playback' : 'Live Dart example'),
      caption: console ? consolePlaybackCaption : defaultLiveDemoCaption,
      height: demo.height ?? (file == null ? 400 : 360),
    ),
  );
}

/// Server-rendered switch. Keeping the canvas mounted preserves app state,
/// scroll position and the terminal's measured size while reading source.
class DemoWindow extends StatelessComponent {
  DemoWindow({required this.title, required this.source, required LiveDemo preview, this.split = false, super.key})
    : preview = preview,
      viewId = preview.demoId;

  const DemoWindow.html({
    required this.title,
    required this.source,
    required this.preview,
    required this.viewId,
    this.split = false,
    super.key,
  });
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

/// Dart source is syntax-highlighted server-side and each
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
