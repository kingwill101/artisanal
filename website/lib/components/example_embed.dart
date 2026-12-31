import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';

import '../server/examples_registry.dart';
import '../server/repo_files.dart';
import 'live_demo.dart';
import 'live_demo_types.dart';
import 'run_snippet.dart';

/// Renders one registry entry: metadata, live embed (when the native client
/// path has a browser demo), the real source file, and the run command.
///
/// GIFs are deliberately not rendered anywhere in this site (the old
/// Docusaurus pages already retired them; no `/gifs/` references remain).
class ExampleEmbed extends StatelessComponent {
  const ExampleEmbed({required this.slug, this.category, super.key});

  final String slug;
  final String? category;

  @override
  Component build(BuildContext context) {
    final registry = ExamplesRegistry.load();
    final entry = category == null ? registry.bySlug(slug) : registry.byCategorySlug(category!, slug);
    if (entry == null) {
      return p([Component.text('Unknown example entry: ${category ?? ''}/$slug')]);
    }
    final sourcePath = entry.displaySource;
    final sourceTitle = sourcePath.split('/').last;
    final source = _safeRead(sourcePath);
    final height = entry.browserHeight ?? defaultLiveDemoHeight;

    return div(classes: 'example-embed', [
      div(classes: 'example-meta', [
        span(classes: 'pill', [Component.text(registry.categoryLabel(entry.category))]),
        span(
          classes: entry.browserSupported ? 'pill pill-live' : 'pill',
          [
            Component.text(
              entry.browserSupported
                  ? 'browser-live'
                  : (entry.category == 'widgets' ? 'widgets' : 'TEA'),
            ),
          ],
        ),
        if (entry.browserKind != null) span(classes: 'pill', [Component.text(entry.browserKind!)]),
        if (entry.order != 0) span(classes: 'pill', [Component.text('order ${entry.order}')]),
      ]),
      p(classes: 'example-source-note', [
        Component.text('Source file: '),
        code([Component.text(entry.source)]),
        if (entry.entrySource != null && entry.entrySource != entry.source) ...[
          Component.text(' · browser entry: '),
          code([Component.text(entry.entrySource!)]),
        ],
      ]),
      if (entry.browserSupported && entry.liveDemoId != null)
        LiveDemo(
          demoId: entry.liveDemoId!,
          title: entry.title,
          caption: defaultLiveDemoCaption,
          height: height,
          frameTick: entry.frameTick,
          mouse: entry.mouse,
        ),
      SnippetCodeView(
        source: source,
        previewLines: 25,
        title: sourceTitle,
      ),
      if (entry.run != null && entry.run!.isNotEmpty) ...[
        h2([Component.text('Run it')]),
        pre(classes: 'snippet-code example-run-code', [
          code(classes: 'language-bash', [Component.text(entry.run!)]),
        ]),
      ],
      if (!entry.browserSupported)
        p(classes: 'example-note', [
          Component.text('No browser demo is registered for this entry; the real source is shown above.'),
        ]),
    ]);
  }

  static String _safeRead(String path) {
    try {
      return readRepoText(path);
    } catch (_) {
      return '// Source file not found: $path';
    }
  }
}
