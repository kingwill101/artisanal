import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';

/// Compact footer following the geistdocs footer grid.
class SiteFooter extends StatelessComponent {
  const SiteFooter({super.key});

  @override
  Component build(BuildContext context) {
    return footer(classes: 'site-footer', [
      div(classes: 'site-footer-inner', [
        div(classes: 'site-footer-brand', [
          a(classes: 'site-brand', href: '/', [span([Component.text('artisanal')])]),
          p(classes: 'site-footer-tagline', [
            Component.text(
              'A full-stack terminal toolkit for Dart: TEA runtime, widget framework, and Ultraviolet cell renderer.',
            ),
          ]),
        ]),
        div(classes: 'site-footer-col', [
          h3([Component.text('Docs')]),
          ul([
            li([a(href: '/docs/docs_index', [Component.text('Documentation')])]),
            li([a(href: '/docs/concepts/architecture', [Component.text('Architecture')])]),
            li([a(href: '/docs/examples', [Component.text('Examples')])]),
          ]),
        ]),
        div(classes: 'site-footer-col', [
          h3([Component.text('Spike proofs')]),
          ul([
            li([a(href: '/proof/counter', [Component.text('B — Live counter')])]),
            li([a(href: '/proof/snippet', [Component.text('C — Partial snippet')])]),
            li([a(href: '/docs/examples/tui/logs', [Component.text('D — Registry example')])]),
          ]),
        ]),
      ]),
      div(classes: 'site-footer-bottom', [
        Component.text('Jaspr docs-site spike · generated from the repository with jaspr_content'),
      ]),
    ]);
  }
}
