import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';

import 'widgets_pilot_host.dart';
import 'widgets_pilot_host_types.dart';

/// Proof page for running `artisanal_widgets` apps natively inside a Jaspr
/// `@client` component (no wasm dispatcher).
///
/// Hosts two registry demos from `website/scripts/examples.json` stacked:
/// `buttons` (ButtonShowcase) and `implicitly_animated`
/// (ImplicitlyAnimatedDemo). Each stage mounts a `WidgetApp` through
/// `startBrowserProgram` with the same browser options the wasm dispatcher
/// uses, inside a container sized by the page CSS/ResizeObserver.
@client
final class WidgetsPilotDemo extends StatefulComponent {
  const WidgetsPilotDemo({super.key});

  @override
  State<WidgetsPilotDemo> createState() => _WidgetsPilotDemoState();
}

enum _PilotStatus { loading, ready, error }

class _PilotSpec {
  const _PilotSpec({
    required this.id,
    required this.title,
    required this.caption,
    required this.exampleHref,
  });

  final String id;
  final String title;
  final String caption;
  final String exampleHref;
}

class _PilotEntry {
  _PilotEntry(this.spec);

  final _PilotSpec spec;
  _PilotStatus status = _PilotStatus.loading;
  String? error;
  bool focused = false;
  WidgetsPilotHandle? handle;
}

class _WidgetsPilotDemoState extends State<WidgetsPilotDemo> {
  static const int _stageHeight = 480;

  static const List<_PilotSpec> _specs = [
    _PilotSpec(
      id: 'buttons',
      title: 'Native widgets pilot: Buttons & badges',
      caption:
          'WidgetApp(ButtonShowcase) hosted natively via startBrowserProgram.'
          ' Click a button to focus and see it react.',
      exampleHref: '/docs/examples/widgets/buttons',
    ),
    _PilotSpec(
      id: 'implicitly_animated',
      title: 'Native widgets pilot: ImplicitlyAnimatedWidget',
      caption:
          'WidgetApp(ImplicitlyAnimatedDemo) hosted natively via'
          ' startBrowserProgram. Press +/- or up/down to animate the box.',
      exampleHref: '/docs/examples/widgets/implicitly_animated',
    ),
  ];

  late final List<_PilotEntry> _entries = [
    for (final spec in _specs) _PilotEntry(spec),
  ];

  @override
  void initState() {
    super.initState();
    if (!kIsWeb) return;
    context.binding.addPostFrameCallback(_startAll);
  }

  void _startAll() {
    if (!mounted) return;
    for (final entry in _entries) {
      _start(entry);
    }
  }

  void _start(_PilotEntry entry) {
    entry.handle?.dispose();
    entry.handle = null;
    entry.handle = startWidgetsPilotHost(
      demoId: entry.spec.id,
      containerId: _hostId(entry.spec.id),
      hooks: WidgetsPilotHooks(
        onReady: () {
          if (!mounted) return;
          setState(() => entry.status = _PilotStatus.ready);
        },
        onError: (message) {
          if (!mounted) return;
          setState(() {
            entry.status = _PilotStatus.error;
            entry.error = message;
          });
        },
        onFocusChange: (focused) {
          if (!mounted) return;
          setState(() => entry.focused = focused);
        },
      ),
    );
  }

  void _retry(_PilotEntry entry) {
    setState(() {
      entry.status = _PilotStatus.loading;
      entry.error = null;
      entry.focused = false;
    });
    _start(entry);
  }

  @override
  void dispose() {
    for (final entry in _entries) {
      entry.handle?.dispose();
      entry.handle = null;
    }
    super.dispose();
  }

  String _hostId(String id) => 'widgets-pilot-$id-host';

  @override
  Component build(BuildContext context) {
    return div(
      classes: 'widgets-pilot-stack',
      attributes: {'data-widgets-pilot-stack': ''},
      [for (final entry in _entries) _buildPilot(entry)],
    );
  }

  Component _buildPilot(_PilotEntry entry) {
    final spec = entry.spec;
    final statusName = entry.status.name;
    return figure(
      id: 'widgets-pilot-card-${spec.id}',
      classes: 'live-demo widgets-pilot',
      attributes: {
        'aria-label': spec.title,
        'data-widgets-pilot': spec.id,
        'data-widgets-pilot-state': statusName,
        'data-widgets-pilot-demo': spec.id,
      },
      [
        div(
          id: 'widgets-pilot-stage-${spec.id}',
          classes: 'live-demo-stage',
          styles: Styles(height: _stageHeight.px),
          [
            div(
              id: _hostId(spec.id),
              classes: 'live-demo-host',
              attributes: {
                'data-widgets-pilot-host': spec.id,
                'data-demo': spec.id,
                'role': 'application',
              },
              [],
            ),
            if (entry.status != _PilotStatus.ready)
              div(
                classes: entry.status == _PilotStatus.error
                    ? 'live-demo-overlay live-demo-overlay-error'
                    : 'live-demo-overlay',
                attributes: {
                  'role': entry.status == _PilotStatus.error ? 'alert' : 'status',
                },
                [
                  if (entry.status == _PilotStatus.error) ...[
                    span([
                      Component.text(
                        'Native widgets pilot failed: ${entry.error ?? 'unknown error'}',
                      ),
                    ]),
                    button(
                      classes: 'live-demo-retry',
                      attributes: {'type': 'button'},
                      onClick: () => _retry(entry),
                      [Component.text('Retry')],
                    ),
                  ] else
                    Component.text('Loading native widgets demo…'),
                ],
              ),
            if (entry.status == _PilotStatus.ready)
              div(
                classes: 'live-demo-focus-badge',
                attributes: {
                  'aria-hidden': 'true',
                  'data-widgets-pilot-focus': spec.id,
                },
                [
                  Component.text(
                    entry.focused ? 'Focused · keys captured' : 'Click to focus',
                  ),
                ],
              ),
          ],
        ),
        figcaption(classes: 'live-demo-caption', [
          span([Component.text(spec.caption)]),
          Component.text(' '),
          a(
            href: spec.exampleHref,
            attributes: {'data-widgets-pilot-link': spec.id},
            [Component.text('Open example →')],
          ),
        ]),
      ],
    );
  }
}
