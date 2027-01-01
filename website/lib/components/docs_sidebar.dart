import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';
import 'package:jaspr_content/components/sidebar.dart' show SidebarGroup;
import 'package:jaspr_content/jaspr_content.dart';

/// Docs sidebar with collapsible groups.
///
/// Mirrors jaspr_content's `Sidebar` markup and classes (so the mobile
/// toggle/close wiring in the layout keeps working), but titled groups
/// render as native `<details>` elements: the group containing the current
/// page starts open, others collapsed, and the summary toggles without any
/// client JS. The untitled landing group always renders expanded.
class DocsSidebar extends StatelessComponent {
  const DocsSidebar({required this.groups, super.key});

  /// Groups to render, in order (same data as jaspr_content's Sidebar).
  final List<SidebarGroup> groups;

  @override
  Component build(BuildContext context) {
    final currentRoute = context.page.url;
    return nav(classes: 'sidebar', [
      button(classes: 'sidebar-close', attributes: {'aria-label': 'Close sidebar'}, [
        const Component.text('×'),
      ]),
      div([
        for (final group in groups)
          if (group.title case final title?)
            details(
              classes: 'sidebar-group',
              attributes: {
                if (group.links.any((l) => l.href == currentRoute)) 'open': '',
              },
              [
                summary([Component.text(title)]),
                _links(group, currentRoute),
              ],
            )
          else
            div(classes: 'sidebar-group', [_links(group, currentRoute)]),
      ]),
    ]);
  }

  Component _links(SidebarGroup group, String currentRoute) {
    return ul([
      for (final item in group.links)
        li([
          div(classes: currentRoute == item.href ? 'active' : null, [
            a(href: item.href, attributes: {if (currentRoute == item.href) 'aria-current': 'page'}, [Component.text(item.text)]),
          ]),
        ]),
    ]);
  }
}
