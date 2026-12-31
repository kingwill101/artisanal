import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';

import 'live_demo_host.dart';

/// A live artisanal demo hosted in a Jaspr client component.
///
/// Every parameter is a primitive so jaspr_builder can serialize it into the
/// hydration marker and reconstruct the component on the client.
@client
final class LiveDemo extends StatefulComponent {
  const LiveDemo({
    required this.demoId,
    this.frameTick = false,
    this.mouse = false,
    this.height = 320,
    this.label = '',
    super.key,
  });

  /// Which demo model to run: `counter` or `logs` in this spike.
  final String demoId;

  /// Forwarded to artisanal's [BrowserRunOptions.frameTick].
  final bool frameTick;

  /// Forwarded to artisanal's [BrowserRunOptions.mouse].
  final bool mouse;

  /// Fixed container height in CSS pixels. Width follows the column.
  final int height;

  /// Title shown in the window chrome.
  final String label;

  @override
  State<LiveDemo> createState() => _LiveDemoState();
}

class _LiveDemoState extends State<LiveDemo> {
  bool _running = true;

  @override
  Component build(BuildContext context) {
    final label = component.label.isEmpty ? component.demoId : component.label;
    return div(classes: 'live-demo', attributes: {'data-demo': component.demoId}, [
      div(classes: 'live-demo-bar', [
        span(classes: 'window-dots', [
          span(classes: 'window-dot', []),
          span(classes: 'window-dot', []),
          span(classes: 'window-dot', []),
        ]),
        span(classes: 'live-demo-title', [Component.text(label)]),
        span(classes: 'live-demo-controls', [
          button(
            classes: 'live-demo-button',
            attributes: {'type': 'button', 'data-live-demo-toggle': component.demoId},
            onClick: () {
              setState(() => _running = !_running);
            },
            [Component.text(_running ? 'Stop' : 'Run')],
          ),
        ]),
      ]),
      if (_running)
        _DemoSurface(
          key: ValueKey('live-demo-surface-${component.demoId}'),
          demoId: component.demoId,
          frameTick: component.frameTick,
          mouse: component.mouse,
          height: component.height,
        )
      else
        div(classes: 'live-demo-idle', [
          span([Component.text('Demo stopped. ')]),
        ]),
    ]);
  }
}

/// Mounts the real artisanal browser host into a sized container.
///
/// This is a plain (non-@client) child so toggling **Stop** unmounts it and
/// exercises the same `State.dispose()` cleanup path as removing a component
/// from the tree.
class _DemoSurface extends StatefulComponent {
  const _DemoSurface({
    required this.demoId,
    required this.frameTick,
    required this.mouse,
    required this.height,
    super.key,
  });

  final String demoId;
  final bool frameTick;
  final bool mouse;
  final int height;

  @override
  State<_DemoSurface> createState() => _DemoSurfaceState();
}

class _DemoSurfaceState extends State<_DemoSurface> {
  DemoHandle? _handle;
  bool _failed = false;

  String get _containerId => 'live-demo-${component.demoId}';

  @override
  void initState() {
    super.initState();
    if (!kIsWeb) return;
    // Wait until the container element is attached and laid out, then start
    // the host so it can measure the container's content box.
    context.binding.addPostFrameCallback(_start);
  }

  void _start() {
    if (!mounted || _handle != null) return;
    final handle = startLiveDemo(
      demoId: component.demoId,
      containerId: _containerId,
      frameTick: component.frameTick,
      mouse: component.mouse,
    );
    if (handle == null) {
      if (mounted) setState(() => _failed = true);
      return;
    }
    _handle = handle;
  }

  @override
  void dispose() {
    _handle?.stop();
    _handle = null;
    super.dispose();
  }

  @override
  Component build(BuildContext context) {
    final container = div(
      id: _containerId,
      classes: 'live-demo-container',
      attributes: {
        'data-demo': component.demoId,
        'data-demo-state': _failed ? 'failed' : 'active',
        'aria-label': '${component.demoId} live terminal demo',
      },
      styles: Styles(height: component.height.px),
      [],
    );
    if (!_failed) return container;
    return div(classes: 'live-demo-idle', [
      Component.text('Could not start the "${component.demoId}" browser demo.'),
    ]);
  }
}
