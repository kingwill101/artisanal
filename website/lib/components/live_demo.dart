import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';

import 'live_demo_platform.dart';
import 'live_demo_types.dart';

/// Hybrid live demo wrapper: a Jaspr `@client` component that loads the
/// existing deferred-wasm dispatcher (159 demos) exactly like the previous
/// Docusaurus `LiveExample.tsx` — manifest-hash cache busting, streaming→bytes
/// wasm compile fallback, deferred chunks as ArrayBuffers, visibility warm-up,
/// focus badge, keep-alive while mounted, and Retry on error.
///
/// Every parameter is a primitive so jaspr_builder can serialize it into the
/// hydration marker and reconstruct the component on the client.
@client
final class LiveDemo extends StatefulComponent {
  const LiveDemo({
    required this.demoId,
    this.title = '',
    this.caption = defaultLiveDemoCaption,
    this.height = defaultLiveDemoHeight,
    this.frameTick = false,
    this.mouse = false,
    super.key,
  });

  /// Demo id from examples.json `browser.entryId`.
  final String demoId;

  /// Accessible title / aria-label; defaults to `Live demo: <demoId>`.
  final String title;

  /// Caption shown under the stage.
  final String caption;

  /// Fixed stage height in CSS pixels. Width follows the column.
  final int height;

  /// Registry hint retained for markup/config parity. The wasm dispatcher
  /// already bakes frameTick/mouse behavior into `BrowserRunOptions`.
  final bool frameTick;
  final bool mouse;

  @override
  State<LiveDemo> createState() => _LiveDemoState();
}

enum _LiveDemoStatus { idle, loading, ready, error }

class _LiveDemoState extends State<LiveDemo> {
  _LiveDemoStatus _status = _LiveDemoStatus.idle;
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
        _status = _LiveDemoStatus.loading;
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
          if (mounted) setState(() => _status = _LiveDemoStatus.ready);
        },
        onError: (message) {
          if (mounted) {
            setState(() {
              _status = _LiveDemoStatus.error;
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

  void _retry() {
    clearLiveDemoRuntimeCache(_basePath);
    _session?.dispose();
    _session = null;
    if (!_started) {
      _started = true;
    }
    _startSession();
  }

  @override
  void dispose() {
    _warmth?.dispose();
    _warmth = null;
    _session?.dispose();
    _session = null;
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
            if (_status != _LiveDemoStatus.ready)
              div(
                classes: _status == _LiveDemoStatus.error
                    ? 'live-demo-overlay live-demo-overlay-error'
                    : 'live-demo-overlay',
                attributes: {'role': _status == _LiveDemoStatus.error ? 'alert' : 'status'},
                [
                  if (_status == _LiveDemoStatus.error) ...[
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
            if (_status == _LiveDemoStatus.ready) ...[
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
        if (component.caption.isNotEmpty)
          figcaption(classes: 'live-demo-caption', [Component.text(component.caption)]),
      ],
    );
  }
}
