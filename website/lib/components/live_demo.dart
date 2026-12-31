import 'package:jaspr/jaspr.dart';

import 'demo_stage.dart';
import 'live_demo_types.dart';

/// Native live demo wrapper: a Jaspr `@client` component that runs every
/// browser demo in-process through the generated deferred TEA/widgets
/// registries — visibility warm-up, focus badge, keep-alive while mounted,
/// fullscreen expand, and Retry on error.
///
/// Every parameter is a primitive so jaspr_builder can serialize it into the
/// hydration marker and reconstruct the component on the client.
@client
final class LiveDemo extends StatelessComponent {
  const LiveDemo({
    required this.demoId,
    this.title = '',
    this.caption = defaultLiveDemoCaption,
    this.height = defaultLiveDemoHeight,
    this.frameTick = false,
    this.mouse = false,
    this.recycle = false,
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

  /// Registry hint retained for markup/config parity. The native client path
  /// bakes frameTick/mouse behavior into `BrowserRunOptions`.
  final bool frameTick;
  final bool mouse;

  /// Gallery entries release their program while far outside the viewport.
  final bool recycle;

  @override
  Component build(BuildContext context) => DemoStage(
    demoId: demoId,
    title: title,
    height: height,
    frameTick: frameTick,
    mouse: mouse,
    caption: caption,
    recycle: recycle,
  );
}
