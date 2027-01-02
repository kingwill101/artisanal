import 'package:artisanal/style.dart' show DotChars;
import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';

import '../site.dart';

/// Branded 404 page. `tool/build.dart` also copies the rendered `/404/`
/// document to `404.html` for Wrangler's `not_found_handling: 404-page`.
class NotFoundPage extends StatelessComponent {
  const NotFoundPage({super.key});

  @override
  Component build(BuildContext context) {
    return div(classes: 'not-found', [
      p(classes: 'not-found-code', [
        Component.text('404 ${DotChars.middle} NOT FOUND'),
      ]),
      h1([Component.text('This page wandered off.')]),
      p([
        Component.text(
          'The page you are looking for does not exist or has moved. Try the docs start page, the example gallery, or search.',
        ),
      ]),
      div(classes: 'home-cta-actions', [
        a(classes: 'home-pill', href: docsPath, [Component.text('Read the docs')]),
        a(classes: 'home-pill', href: galleryPath, [Component.text('Browse examples')]),
        a(classes: 'home-pill', href: '/search', [Component.text('Search')]),
      ]),
    ]);
  }
}
