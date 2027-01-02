import 'package:artisanal/style.dart' show DotChars, EllipsisChars;
import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';

import 'hero_demo_browser_dom.dart';
import 'hero_demo_browser_tab.dart';
import 'demo_stage.dart';
import 'package:jaspr_docs_shell/code_highlight.dart';

/// Stage height for the homepage hero browser. Taller than the standard 480px
/// docs embed so the featured live program has presence.
const int heroDemoBrowserHeight = 580;

/// Client island for [HeroDemoBrowser].
///
/// Renders the window chrome (traffic-light dots, ARIA tablist, per-tab source
/// path + line count, Source link) and owns the single live-demo host. Jaspr
/// still renders this component during the static build, so the chrome and
/// initial host markup are present in the HTML and then hydrated on the client.
@client
final class HeroDemoBrowserClient extends StatefulComponent {
  const HeroDemoBrowserClient({
    required this.tabs,
    this.height = heroDemoBrowserHeight,
    super.key,
  });

  /// Featured demos in display order; index 0 is selected initially.
  final List<HeroDemoTab> tabs;

  /// Fixed stage height in CSS pixels.
  final int height;

  @override
  State<HeroDemoBrowserClient> createState() => _HeroDemoBrowserClientState();
}

class _HeroDemoBrowserClientState extends State<HeroDemoBrowserClient> {
  int _selected = 0;
  bool _source = false;
  final _sources = <String, String>{};

  Future<void> _toggleSource() async {
    final tab = _selectedTab;
    setState(() => _source = !_source);
    if (!_source || _sources.containsKey(tab.demoId)) return;
    final text = await fetchDemoSource(tab.sourceHref);
    if (mounted) setState(() => _sources[tab.demoId] = text);
  }

  HeroDemoTab get _selectedTab => component.tabs[_selected];

  void _select(int index) {
    if (index < 0 || index >= component.tabs.length || index == _selected) return;
    setState(() {
      _selected = index;
      _source = false;
    });
  }

  void _handleTabKey(int index, Object event) {
    final key = heroTabNavigationKey(event);
    if (key == null) return;
    final count = component.tabs.length;
    final target = switch (key) {
      'ArrowRight' => (index + 1) % count,
      'ArrowLeft' => (index - 1 + count) % count,
      'Home' => 0,
      'End' => count - 1,
      _ => index,
    };
    if (target == index) return;
    _select(target);
    focusHeroElement('hero-demo-tab-${component.tabs[target].demoId}');
  }

  Component _tabButton(HeroDemoTab tab, int index) {
    final selected = index == _selected;
    return button(
      id: 'hero-demo-tab-${tab.demoId}',
      classes: selected ? 'hero-demo-tab is-selected' : 'hero-demo-tab',
      type: ButtonType.button,
      attributes: {
        'role': 'tab',
        'aria-selected': selected ? 'true' : 'false',
        'aria-controls': 'hero-demo-panel',
        'tabindex': selected ? '0' : '-1',
        'data-hero-demo-tab': tab.demoId,
      },
      onClick: () => _select(index),
      events: {
        'keydown': (event) => _handleTabKey(index, event),
      },
      [Component.text(tab.label)],
    );
  }

  @override
  Component build(BuildContext context) {
    final tab = _selectedTab;
    return div(
      classes: 'hero-demo-browser',
      attributes: {
        'data-hero-demo-browser': '',
        'data-selected-demo': tab.demoId,
      },
      [
        div(classes: 'hero-demo-card window', [
          div(classes: 'hero-demo-chrome', [
            span(
              classes: 'window-dots hero-demo-dots',
              attributes: {'aria-hidden': 'true'},
              [
                span(classes: 'window-dot', []),
                span(classes: 'window-dot', []),
                span(classes: 'window-dot', []),
              ],
            ),
            div(
              classes: 'hero-demo-tabs',
              attributes: {
                'role': 'tablist',
                'aria-label': 'Featured live demos',
              },
              [
                for (var i = 0; i < component.tabs.length; i++) _tabButton(component.tabs[i], i),
              ],
            ),
            div(classes: 'hero-demo-meta', [
              span(
                classes: 'hero-demo-source',
                attributes: {'data-hero-demo-source': ''},
                [
                  Component.text(
                    '${tab.label} ${DotChars.middle} ${tab.lineCount} lines',
                  ),
                ],
              ),
              button(
                classes: 'hero-demo-source-link',
                type: ButtonType.button,
                attributes: {'aria-pressed': '$_source', 'data-hero-toggle': ''},
                onClick: _toggleSource,
                [Component.text(_source ? 'Preview' : 'Source')],
              ),
              a(
                classes: 'hero-demo-source-link',
                href: tab.sourceHref,
                attributes: {'data-hero-demo-source-link': ''},
                [Component.text('Open ↗')],
              ),
            ]),
          ]),
          div(
            id: 'hero-demo-panel',
            classes: _source ? 'hero-demo-panel showing-source' : 'hero-demo-panel',
            attributes: {
              'role': 'tabpanel',
              'aria-labelledby': 'hero-demo-tab-${tab.demoId}',
            },
            [
              DemoStage(
                demoId: tab.demoId,
                title: tab.title,
                height: component.height,
              ),
              if (_source)
                pre(
                  classes: 'snippet-code demo-source',
                  attributes: {'tabindex': '0'},
                  [
                    highlightedDartCode(
                      _sources[tab.demoId] ??
                          '// Loading source${EllipsisChars.horizontal}',
                    ),
                  ],
                ),
            ],
          ),
        ]),
        p(
          classes: 'hero-demo-caption',
          attributes: {
            'data-hero-demo-caption': '',
            'aria-live': 'polite',
          },
          [Component.text(tab.caption)],
        ),
      ],
    );
  }
}
