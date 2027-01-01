import 'package:artisanal/style.dart' show DotChars;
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
            li([a(href: '/search', [Component.text('Search')])]),
          ]),
        ]),
        div(classes: 'site-footer-col', [
          h3([Component.text('Guides')]),
          ul([
            li([a(href: '/docs/guides/tui', [Component.text('Use the TEA runtime')])]),
            li([a(href: '/docs/guides/widgets', [Component.text('Build with widgets')])]),
            li([a(href: '/docs/guides/testing', [Component.text('Test widget apps')])]),
            li([
              a(
                href: 'https://github.com/kingwill101/artisanal',
                attributes: {'target': '_blank', 'rel': 'noreferrer'},
                [Component.text('GitHub')],
              ),
            ]),
          ]),
        ]),
      ]),
      div(classes: 'site-footer-bottom', [
        Component.text(
          'Artisanal ${DotChars.middle} Built with Jaspr ${DotChars.middle} '
          'generated from the repository with jaspr_content',
        ),
      ]),
    ]);
  }
}
