import 'package:artisanal/style.dart'
    show DotChars, EllipsisChars, StatusChars;
import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';

import 'live_demo_platform.dart';
import 'live_demo_types.dart';

/// One mounted terminal, shared by the homepage, gallery and documentation.
class DemoStage extends StatefulComponent {
  const DemoStage({
    required this.demoId,
    required this.title,
    required this.height,
    this.caption = '',
    this.recycle = false,
  });

  final String demoId;
  final String title;
  final int height;
  final String caption;
  final bool recycle;

  @override
  State<DemoStage> createState() => _DemoStageState();
}

enum _StageStatus { idle, loading, ready, error }

class _DemoStageState extends State<DemoStage> {
  _StageStatus _status = _StageStatus.idle;
  String? _error;
  bool _focused = false;
  bool _fullscreen = false;
  bool _started = false;
  LiveDemoBackend _backend = LiveDemoBackend.canvas;
  LiveDemoWarmHandle? _warmth;
  LiveDemoSessionHandle? _session;

  String get _safeId => component.demoId.toLowerCase().replaceAll(RegExp(r'[^a-z0-9_-]'), '_');
  String get _figureId => 'live-demo-card-$_safeId';
  String get _containerId => 'live-demo-$_safeId';

  @override
  void initState() {
    super.initState();
    if (!kIsWeb) return;
    _backend = readLiveDemoBackendPreference();
    context.binding.addPostFrameCallback(_setup);
  }

  @override
  void didUpdateComponent(covariant DemoStage oldComponent) {
    super.didUpdateComponent(oldComponent);
    if (oldComponent.demoId == component.demoId) return;
    // Tab switch: stop the previous program (handle.stop via dispose) before
    // the rebuilt DOM exposes the new figure/container ids, then start the new
    // demo once that DOM is in place. The registry lazy-loads the new demo's
    // deferred chunk on first activation inside startLiveDemoSession.
    _stopSession();
    _warmth?.dispose();
    _warmth = null;
    _started = false;
    _status = _StageStatus.idle;
    _error = null;
    _focused = false;
    if (!kIsWeb) return;
    context.binding.addPostFrameCallback(() {
      if (!mounted) return;
      _setup();
    });
  }

  void _setup() {
    if (!mounted || _warmth != null) return;
    _warmth = watchLiveDemoWarmth(_figureId, _warm, onCold: component.recycle ? _cool : null);
  }

  void _cool() {
    if (!mounted || !_started || _fullscreen || _focused) return;
    _stopSession();
    _started = false;
    setState(() => _status = _StageStatus.idle);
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
        _status = _StageStatus.loading;
        _error = null;
        _focused = false;
      });
    }
    _session = startLiveDemoSession(
      demoId: component.demoId,
      containerId: _containerId,
      figureId: _figureId,
      backend: _backend,
      hooks: LiveDemoHooks(
        onReady: () {
          if (mounted) setState(() => _status = _StageStatus.ready);
        },
        onError: (message) {
          if (mounted) {
            setState(() {
              _status = _StageStatus.error;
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
    clearLiveDemoRuntimeCache();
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
        'data-live-demo-backend': _backend.name,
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
            if (_status != _StageStatus.ready)
              div(
                classes: _status == _StageStatus.error
                    ? 'live-demo-overlay live-demo-overlay-error'
                    : 'live-demo-overlay',
                attributes: {'role': _status == _StageStatus.error ? 'alert' : 'status'},
                [
                  if (_status == _StageStatus.error) ...[
                    span([Component.text('Live demo failed to load: ${_error ?? 'unknown error'}')]),
                    button(
                      classes: 'live-demo-retry',
                      attributes: {'type': 'button'},
                      onClick: _retry,
                      [Component.text('Retry')],
                    ),
                  ] else
                    Component.text(
                      'Loading live demo${EllipsisChars.horizontal}',
                    ),
                ],
              ),
            if (_status == _StageStatus.ready) ...[
              button(
                classes: 'live-demo-expand live-demo-backend',
                attributes: {
                  'type': 'button',
                  'aria-label': 'Switch rendering backend',
                  'title': _backend == LiveDemoBackend.canvas
                      ? 'Rendering backend: Canvas. Click to switch to DOM.'
                      : 'Rendering backend: DOM. Click to switch to Canvas.',
                },
                onClick: () {
                  _backend = _backend == LiveDemoBackend.canvas ? LiveDemoBackend.dom : LiveDemoBackend.canvas;
                  writeLiveDemoBackendPreference(_backend);
                  setState(() {});
                  _stopSession();
                  _startSession();
                },
                [Component.text(_backend == LiveDemoBackend.canvas ? 'Canvas' : 'DOM')],
              ),
              button(
                classes: 'live-demo-expand live-demo-restart',
                attributes: const {
                  'type': 'button',
                  'aria-label': 'Restart demo',
                  'title': 'Restart demo',
                },
                onClick: () {
                  _stopSession();
                  _startSession();
                },
                [Component.text('↻')],
              ),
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
                [
                  Component.text(
                    _fullscreen ? StatusChars.x : '⛶',
                  ),
                ],
              ),
              div(
                classes: 'live-demo-focus-badge',
                attributes: {'aria-hidden': 'true'},
                [
                  Component.text(
                    _focused
                        ? 'Focused ${DotChars.middle} keys captured'
                        : 'Click to focus',
                  ),
                ],
              ),
            ],
          ],
        ),
        if (component.caption.isNotEmpty) figcaption(classes: 'live-demo-caption', [Component.text(component.caption)]),
      ],
    );
  }
}
