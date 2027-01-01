// NavigationList Custom Row Showcase
import 'package:artisanal_widgets/artisanal_widgets.dart';
//
// Demonstrates replacing the row body of NavigationList with itemBuilder
// while keeping the behavior-owned keyboard navigation, typeahead, focus,
// and disabled skipping. Two usages are shown:
//   1. A rich row (icon + two-line text + trailing badge).
//   2. A mixed builder that delegates plain rows to defaultItemBuilder.
//
// Run with: dart run example/navigation_list_custom/main.dart

import 'package:artisanal/tui.dart' as tui;
import 'package:artisanal_widgets/widgets.dart' as w;

void main() async {
  final app = WidgetApp(NavigationListCustomShowcase());
  await tui.runProgram(
    app,
    legacyOptions: const tui.ProgramOptions(
      altScreen: true,
      mouse: true,
      mouseMode: tui.MouseMode.allMotion,
    ),
  );
}

class _Service {
  const _Service({
    required this.name,
    required this.summary,
    required this.icon,
    required this.badge,
    this.enabled = true,
  });

  final String name;
  final String summary;
  final String icon;
  final String badge;
  final bool enabled;
}

class NavigationListCustomShowcase extends w.StatefulWidget {
  NavigationListCustomShowcase({super.key});

  @override
  w.State createState() => _NavigationListCustomShowcaseState();
}

class _NavigationListCustomShowcaseState
    extends w.State<NavigationListCustomShowcase> {
  final w.WidgetScrollController _scrollController = w.WidgetScrollController();

  static const _services = <_Service>[
    _Service(
      name: 'gateway',
      summary: 'Public HTTP entry point',
      icon: '◆',
      badge: 'live',
    ),
    _Service(
      name: 'worker',
      summary: 'Background job runner',
      icon: '▣',
      badge: '2 jobs',
    ),
    _Service(
      name: 'legacy',
      summary: 'Retired batch runner',
      icon: '⊘',
      badge: 'offline',
      enabled: false,
    ),
    _Service(
      name: 'cache',
      summary: 'Warm read cache',
      icon: '●',
      badge: 'healthy',
    ),
  ];

  static const _pages = <String>['Overview', 'Metrics', 'Logs'];
  static const _featuredPage = 'Metrics';

  _Service _service = _services.first;
  String _page = _pages.first;

  @override
  w.Widget build(w.BuildContext context) {
    final theme = widget.theme;
    final hint = theme.labelSmall.copy()..foreground(theme.muted);

    return w.Container(
      padding: const w.EdgeInsets.all(1),
      color: theme.background,
      child: w.Scrollbar(
        controller: _scrollController,
        thickness: 1,
        gap: 1,
        child: w.ScrollView(
          controller: _scrollController,
          child: w.Column(
            gap: 1,
            crossAxisAlignment: w.CrossAxisAlignment.start,
            children: [
              w.Text('NavigationList custom rows', style: theme.titleLarge),
              w.Text(
                'up/down/typeahead: move • enter: activate • q: quit',
                style: hint,
              ),
              w.Divider(width: 60),

              // 1. Rich custom rows: icon + two-line text + trailing badge.
              w.Text('Rich itemBuilder rows', style: theme.titleMedium),
              w.NavigationList<_Service>(
                items: _services,
                value: _service,
                keyOf: (item) => item.name,
                labelOf: (item) => item.name,
                enabledOf: (item) => item.enabled,
                autofocus: true,
                focusId: 'service-list',
                itemBuilder: (context, spec) {
                  final item = spec.item;
                  final cursor = spec.highlighted
                      ? (spec.focused ? '»' : '>')
                      : ' ';
                  final selection = spec.selected ? '*' : ' ';
                  final titleStyle = theme.bodyMedium.copy()
                    ..foreground(
                      spec.enabled
                          ? (spec.selected ? theme.primary : theme.onSurface)
                          : theme.muted,
                    );
                  if (spec.highlighted) titleStyle.bold();
                  final subtitleStyle = theme.bodySmall.copy()
                    ..foreground(theme.muted);
                  return w.Row(
                    gap: 1,
                    crossAxisAlignment: w.CrossAxisAlignment.start,
                    children: [
                      w.Text(
                        '$cursor$selection${item.icon}',
                        style: titleStyle,
                      ),
                      w.Expanded(
                        child: w.Column(
                          crossAxisAlignment: w.CrossAxisAlignment.start,
                          children: [
                            w.Text(item.name, style: titleStyle),
                            w.Text(item.summary, style: subtitleStyle),
                          ],
                        ),
                      ),
                      w.Badge(spec.selected ? 'selected' : item.badge),
                    ],
                  );
                },
                onChanged: (item) {
                  setState(() => _service = item);
                  return null;
                },
              ),
              w.Text('Active service: ${_service.name}', style: hint),
              w.Divider(width: 60),

              // 2. Mixed builder: delegate plain items to the default row.
              w.Text(
                'Mixed builder (default delegate)',
                style: theme.titleMedium,
              ),
              w.NavigationList<String>(
                items: _pages,
                value: _page,
                focusId: 'page-list',
                itemBuilder: (context, spec) {
                  if (spec.item != _featuredPage) {
                    return w.NavigationList.defaultItemBuilder(context, spec);
                  }
                  return w.Text(
                    '${spec.highlighted ? '>' : ' '}'
                    '${spec.selected ? '*' : ' '}★ ${spec.label}',
                    style: theme.bodyMedium.copy()..bold(),
                  );
                },
                onChanged: (page) {
                  setState(() => _page = page);
                  return null;
                },
              ),
              w.Text('Active page: $_page', style: hint),
            ],
          ),
        ),
      ),
    );
  }
}
