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
    final source = readRepoText(sourcePath);
    return div(classes: 'example-embed', [
      if (entry.liveDemoId != null)
        DemoWindow(
          title: sourcePath,
          source: source,
          preview: LiveDemo(
            demoId: entry.liveDemoId!,
            title: entry.title,
            caption: entry.answers == null
                ? defaultLiveDemoCaption
                : 'Scripted playback. Run locally to try your own input.',
            height: entry.browserHeight ?? defaultLiveDemoHeight,
            frameTick: entry.frameTick,
            mouse: entry.mouse,
          ),
        )
      else
        SnippetCodeView(source: source, title: sourcePath),
      if (entry.run != null && entry.run!.isNotEmpty) ...[
        h2([Component.text('Run locally')]),
        pre(classes: 'snippet-code example-run-code', [
          code(classes: 'language-bash', [Component.text(entry.run!)]),
        ]),
      ],
    ]);
  }
}
