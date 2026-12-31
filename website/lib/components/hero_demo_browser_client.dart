import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';

import 'hero_demo_browser_dom.dart';
import 'hero_demo_browser_tab.dart';
import 'live_demo_platform.dart';
import 'live_demo_types.dart';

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

  HeroDemoTab get _selectedTab => component.tabs[_selected];

  void _select(int index) {
    if (index < 0 || index >= component.tabs.length || index == _selected) return;
    setState(() => _selected = index);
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
                [Component.text('${tab.sourcePath} · ${tab.lineCount} lines')],
              ),
              a(
                classes: 'hero-demo-source-link',
                href: tab.sourceHref,
                attributes: {'data-hero-demo-source-link': ''},
                [Component.text('Source')],
              ),
            ]),
          ]),
          div(
            id: 'hero-demo-panel',
            classes: 'hero-demo-panel',
            attributes: {
              'role': 'tabpanel',
              'aria-labelledby': 'hero-demo-tab-${tab.demoId}',
            },
            [
              _HeroLiveDemoStage(
                demoId: tab.demoId,
                title: tab.title,
                height: component.height,
                frameTick: tab.frameTick,
                mouse: tab.mouse,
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

/// Single live-demo host for the hero browser.
///
/// Jaspr does not allow nested `@client` boundaries, so the hero island cannot
/// embed the standalone `LiveDemo` component. This mirrors its platform
/// session/warmth wiring (`startLiveDemoSession`, `watchLiveDemoWarmth`),
/// markup/classes, focus badge, fullscreen expand, retry, and registry hints,
/// and adds prop-change teardown/restart for tab switches: a new `demoId`
/// disposes the previous session (calling `handle.stop()`), then starts the
/// new demo after the new figure/container ids are in the DOM.
class _HeroLiveDemoStage extends StatefulComponent {
  const _HeroLiveDemoStage({
    required this.demoId,
    required this.title,
    required this.height,
    required this.frameTick,
    required this.mouse,
  });

  final String demoId;
  final String title;
  final int height;
  final bool frameTick;
  final bool mouse;

  @override
  State<_HeroLiveDemoStage> createState() => _HeroLiveDemoStageState();
}

enum _HeroLiveDemoStatus { idle, loading, ready, error }

class _HeroLiveDemoStageState extends State<_HeroLiveDemoStage> {
  _HeroLiveDemoStatus _status = _HeroLiveDemoStatus.idle;
  String? _error;
  bool _focused = false;
  bool _fullscreen = false;
  bool _started = false;
  LiveDemoWarmHandle? _warmth;
  LiveDemoSessionHandle? _session;

  static const _basePath = '/live-demos/';

  String get _safeId => component.demoId.toLowerCase().replaceAll(RegExp(r'[^a-z0-9_-]'), '_');
  String get _figureId => 'live-demo-card-$_safeId';
  String get _containerId => 'live-demo-$_safeId';

  @override
  void initState() {
    super.initState();
    if (!kIsWeb) return;
    context.binding.addPostFrameCallback(_setup);
  }

  @override
  void didUpdateComponent(covariant _HeroLiveDemoStage oldComponent) {
    super.didUpdateComponent(oldComponent);
    final changed =
        oldComponent.demoId != component.demoId ||
        oldComponent.frameTick != component.frameTick ||
        oldComponent.mouse != component.mouse;
    if (!changed) return;
    // Tab switch: stop the previous program (handle.stop via dispose) before
    // the rebuilt DOM exposes the new figure/container ids, then start the new
    // demo once that DOM is in place. The dispatcher lazy-loads the new demo's
    // deferred chunk on first activation inside startLiveDemoSession.
    _stopSession();
    _warmth?.dispose();
    _warmth = null;
    _started = false;
    _status = _HeroLiveDemoStatus.idle;
    _error = null;
    _focused = false;
    if (!kIsWeb) return;
    context.binding.addPostFrameCallback(() {
      if (!mounted) return;
      _setup();
      _warm();
    });
  }

  void _setup() {
    if (!mounted || _warmth != null) return;
    _warmth = watchLiveDemoWarmth(_figureId, _warm);
  }

  void _warm() {
    if (!mounted || _started) return;
    _started = true;
    _startSession();
  }

  void _startSession() {
    _session?.dispose();
    _session = null;
    if (mounted) {
      setState(() {
        _status = _HeroLiveDemoStatus.loading;
        _error = null;
        _focused = false;
      });
    }
    _session = startLiveDemoSession(
      basePath: _basePath,
      demoId: component.demoId,
      containerId: _containerId,
      figureId: _figureId,
      hooks: LiveDemoHooks(
        onReady: () {
          if (mounted) setState(() => _status = _HeroLiveDemoStatus.ready);
        },
        onError: (message) {
          if (mounted) {
            setState(() {
              _status = _HeroLiveDemoStatus.error;
              _error = message;
            });
          }
        },
        onFocusChange: (focused) {
          if (mounted) setState(() => _focused = focused);
        },
        onFullscreenChange: (fullscreen) {
          if (mounted) setState(() => _fullscreen = fullscreen);
        },
      ),
    );
  }

  void _stopSession() {
    _session?.dispose();
    _session = null;
  }

  void _retry() {
    clearLiveDemoRuntimeCache(_basePath);
    _stopSession();
    _started = true;
    _startSession();
  }

  @override
  void dispose() {
    _warmth?.dispose();
    _warmth = null;
    _stopSession();
    super.dispose();
  }

  @override
  Component build(BuildContext context) {
    final label = component.title.isEmpty ? 'Live demo: ${component.demoId}' : component.title;
    final statusName = _status.name;
    return figure(
      id: _figureId,
      classes: 'live-demo',
      attributes: {
        'aria-label': label,
        'data-live-demo': component.demoId,
        'data-live-demo-state': statusName,
        'data-frame-tick': component.frameTick ? 'true' : 'false',
        'data-mouse': component.mouse ? 'true' : 'false',
      },
      [
        div(
          id: 'live-demo-stage-$_safeId',
          classes: 'live-demo-stage',
          styles: Styles(height: component.height.px),
          [
            div(
              id: _containerId,
              classes: 'live-demo-host',
              attributes: {
                'data-demo': component.demoId,
                'data-demo-state': statusName,
                'role': 'application',
              },
              [],
            ),
            if (_status != _HeroLiveDemoStatus.ready)
              div(
                classes: _status == _HeroLiveDemoStatus.error
                    ? 'live-demo-overlay live-demo-overlay-error'
                    : 'live-demo-overlay',
                attributes: {'role': _status == _HeroLiveDemoStatus.error ? 'alert' : 'status'},
                [
                  if (_status == _HeroLiveDemoStatus.error) ...[
                    span([Component.text('Live demo failed to load: ${_error ?? 'unknown error'}')]),
                    button(
                      classes: 'live-demo-retry',
                      attributes: {'type': 'button'},
                      onClick: _retry,
                      [Component.text('Retry')],
                    ),
                  ] else
                    Component.text('Loading live demo…'),
                ],
              ),
            if (_status == _HeroLiveDemoStatus.ready) ...[
              button(
                classes: 'live-demo-expand',
                attributes: {
                  'type': 'button',
                  'aria-label': _fullscreen ? 'Exit fullscreen' : 'Expand demo fullscreen',
                  'title': _fullscreen ? 'Exit fullscreen' : 'Expand demo fullscreen',
                },
                onClick: () {
                  _session?.toggleFullscreen();
                },
                [Component.text(_fullscreen ? '✕' : '⛶')],
              ),
              div(
                classes: 'live-demo-focus-badge',
                attributes: {'aria-hidden': 'true'},
                [Component.text(_focused ? 'Focused · keys captured' : 'Click to focus')],
              ),
            ],
          ],
        ),
      ],
    );
  }
}
