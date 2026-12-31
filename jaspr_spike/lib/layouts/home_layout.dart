import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';
import 'package:jaspr_content/jaspr_content.dart';

import '../components/site_footer.dart';
import '../components/site_header.dart';

/// Top-level layout for the homepage: navbar, content, footer, no docs
/// sidebar — the GeistdocsHomeLayout analogue.
class HomeLayout extends PageLayoutBase {
  const HomeLayout();

  @override
  String get name => 'home';

  @override
  Component buildBody(Page page, Component child) {
    return div(classes: 'home-shell', [
      const SiteHeader(),
      main_(classes: 'home-main', [child]),
      const SiteFooter(),
    ]);
  }
}
