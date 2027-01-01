import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';
import 'package:jaspr_content/components/sidebar_toggle_button.dart';
import 'package:jaspr_content/components/theme_toggle.dart';

import 'package:jaspr_docs_shell/search_box.dart';
import 'site_styles.dart';

/// Site navbar modeled on the geistdocs header (64px high, 1448px frame).
class SiteHeader extends StatelessComponent {
  const SiteHeader({this.showSidebarToggle = false, super.key});

  final bool showSidebarToggle;

  @override
  Component build(BuildContext context) {
    return Component.fragment([
      const SiteStyles(),
      header(classes: 'site-header', [
        div(classes: 'site-header-inner', [
          if (showSidebarToggle) const SidebarToggleButton(),
          a(classes: 'site-brand', href: '/', [
            span([Component.text('artisanal')]),
            span(classes: 'site-brand-slash', []),
            span(classes: 'site-brand-product', [Component.text('docs')]),
          ]),
          nav(classes: 'site-nav', [
            a(classes: 'site-nav-link', href: '/docs/docs_index', [Component.text('Docs')]),
            a(classes: 'site-nav-link', href: '/docs/examples', [Component.text('Examples')]),
            a(
              classes: 'site-nav-link',
              href: 'https://github.com/kingwill101/artisanal',
              attributes: {'target': '_blank', 'rel': 'noreferrer'},
              [Component.text('GitHub')],
            ),
          ]),
          const SearchBox(),
          div(classes: 'site-header-actions', [const ThemeToggle()]),
        ]),
      ]),
    ]);
  }
}
