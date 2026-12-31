import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';

import '../server/repo_files.dart';
import 'live_demo.dart';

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

bool boolAttr(Map<String, String> attributes, String key) {
  final value = attr(attributes, key)?.toLowerCase();
  return value == 'true' || value == '1' || value == 'yes' || value == '';
}

/// Builds the client [LiveDemo] from markdown component attributes.
LiveDemo liveDemoFromAttributes(Map<String, String> attributes) {
  final demoId = attr(attributes, 'demo') ?? attr(attributes, 'demoid') ?? '';
  return LiveDemo(
    demoId: demoId,
    frameTick: boolAttr(attributes, 'frametick') || boolAttr(attributes, 'frame-tick'),
    mouse: boolAttr(attributes, 'mouse'),
    height: int.tryParse(attr(attributes, 'height') ?? '') ?? 320,
    label: attr(attributes, 'label') ?? attr(attributes, 'title') ?? demoId,
  );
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
    this.frameTick = false,
    this.mouse = false,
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
  final bool frameTick;
  final bool mouse;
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

    return figure(classes: 'run-snippet', [
      div(classes: 'window snippet-window', [
        div(classes: 'window-bar', [
          span(classes: 'window-dots', [
            span(classes: 'window-dot', []),
            span(classes: 'window-dot', []),
            span(classes: 'window-dot', []),
          ]),
          span(classes: 'window-title', [Component.text(displayTitle)]),
          span(classes: 'window-meta', [
            Component.text(isPartial ? 'lines $start-$end of $total' : '$total lines'),
          ]),
        ]),
        pre(classes: 'snippet-code', [
          code(classes: 'language-dart', [Component.text(partial)]),
        ]),
        if (isPartial)
          details(classes: 'snippet-more', [
            summary([Component.text('Show full source ($total lines)')]),
            pre(classes: 'snippet-code snippet-full', [
              code(classes: 'language-dart', [Component.text(full)]),
            ]),
          ]),
      ]),
      if (demoId != null && demoId!.isNotEmpty)
        LiveDemo(
          demoId: demoId!,
          frameTick: frameTick,
          mouse: mouse,
          height: height,
          label: displayTitle,
        ),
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
    frameTick: boolAttr(attributes, 'frametick') || boolAttr(attributes, 'frame-tick'),
    mouse: boolAttr(attributes, 'mouse'),
    height: int.tryParse(attr(attributes, 'height') ?? '') ?? 360,
    title: attr(attributes, 'title'),
    caption: attr(attributes, 'caption'),
  );
}
