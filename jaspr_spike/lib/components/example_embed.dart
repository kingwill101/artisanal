import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';

import '../server/examples_registry.dart';
import 'run_snippet.dart';

/// Renders one registry entry: metadata, its real source file, and a live
/// embed when the spike compiled a model for that entry.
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
    final demoId = registry.liveDemoIdFor(entry);
    final source = entry.displaySource;
    final browserNote = entry.browserSupported
        ? (demoId == null
              ? 'Browser demo "${entry.entryId ?? entry.slug}" is declared in examples.json; this spike compiled only the counter and logs models into Jaspr client components.'
              : 'Live browser demo compiled from the same entry source.')
        : 'No browser demo is registered for this entry; the real source is shown below.';

    return div(classes: 'example-embed', [
      div(classes: 'example-meta', [
        span(classes: 'pill', [Component.text(registry.categoryLabel(entry.category))]),
        span(
          classes: entry.browserSupported ? 'pill pill-live' : 'pill',
          [Component.text(entry.browserSupported ? 'browser-live' : (entry.category == 'widgets' ? 'widgets' : 'TEA'))],
        ),
        if (entry.gif != null) span(classes: 'pill', [Component.text('gif')]),
        if (entry.order != 0) span(classes: 'pill', [Component.text('order ${entry.order}')]),
      ]),
      if (entry.run != null)
        p(classes: 'example-command', [
          span(classes: 'prompt-dollar', [Component.text(r'$ ')]),
          code([Component.text(entry.run!)]),
        ]),
      p(classes: 'example-source-note', [
        Component.text('Source file: '),
        code([Component.text(entry.source)]),
        if (entry.entrySource != null && entry.entrySource != entry.source) ...[
          Component.text(' · browser entry: '),
          code([Component.text(entry.entrySource!)]),
        ],
      ]),
      p(classes: 'example-note', [Component.text(browserNote)]),
      SnippetView(
        src: source,
        lines: 'full',
        demoId: demoId,
        frameTick: entry.frameTick,
        mouse: entry.mouse,
        height: 360,
        title: source.split('/').last,
        caption: demoId != null
            ? 'Running in your browser from the real entry source. Click the terminal to focus it, then type. Press q to quit.'
            : null,
      ),
    ]);
  }
}
