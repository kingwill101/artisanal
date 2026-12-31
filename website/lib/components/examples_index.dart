import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';

import '../server/examples_registry.dart';

/// The generated example gallery (replacement for docs/examples/index.md).
class ExamplesIndex extends StatelessComponent {
  const ExamplesIndex({super.key});

  @override
  Component build(BuildContext context) {
    final registry = ExamplesRegistry.load();
    return div(classes: 'examples-index', [
      p(classes: 'home-statement', [
        Component.text(
          '${registry.entries.length} entries from website/scripts/examples.json — '
          '${registry.browserSupportedCount} with a live browser demo. '
          'Each example page embeds the real source and its run command.',
        ),
      ]),
      for (final category in registry.categories) ...[
        h2(id: category.id, [Component.text(category.label)]),
        if (category.description.isNotEmpty)
          p(classes: 'example-category-description', [Component.text(category.description)]),
        div(classes: 'example-grid', [
          for (final entry in registry.inCategory(category.id))
            a(classes: 'example-card', href: registry.routeFor(entry), [
              span(classes: 'example-card-head', [
                span(classes: 'example-card-title', [Component.text(entry.title)]),
                span(classes: entry.browserSupported ? 'pill pill-live' : 'pill', [
                  Component.text(
                    entry.browserSupported
                        ? 'browser-live'
                        : (entry.category == 'widgets' ? 'widgets' : 'TEA'),
                  ),
                ]),
              ]),
              span(classes: 'example-card-tagline', [Component.text(entry.tagline)]),
            ]),
        ]),
      ],
    ]);
  }
}
