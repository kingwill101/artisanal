import 'package:jaspr/jaspr.dart';

/// One featured tab in the homepage hero demo browser.
///
/// The model is built on the server (where source paths and line counts are
/// resolved from the repository) and serialized into the hydration marker for
/// the client island via the `@encoder` / `@decoder` codec pair below.
class HeroDemoTab {
  const HeroDemoTab({
    required this.demoId,
    required this.label,
    required this.title,
    required this.caption,
    required this.sourcePath,
    required this.lineCount,
    required this.sourceHref,
    required this.frameTick,
    required this.mouse,
  });

  /// Demo id from `examples.json` `browser.entryId` and the live-demos manifest.
  final String demoId;

  /// Short label shown in the tab strip.
  final String label;

  /// Registry title, used as the live demo's accessible label.
  final String title;

  /// Per-demo instruction line shown under the card.
  final String caption;

  /// Repo-relative browser entry source path.
  final String sourcePath;

  /// Number of lines in [sourcePath], computed from the file at build time.
  final int lineCount;

  /// Example page route, e.g. `/docs/examples/tui/earth`.
  final String sourceHref;

  /// Registry hints retained for markup parity with [LiveDemo].
  final bool frameTick;
  final bool mouse;

  @encoder
  Map<String, dynamic> toRaw() => {
    'demoId': demoId,
    'label': label,
    'title': title,
    'caption': caption,
    'sourcePath': sourcePath,
    'lineCount': lineCount,
    'sourceHref': sourceHref,
    'frameTick': frameTick,
    'mouse': mouse,
  };

  @decoder
  factory HeroDemoTab.fromRaw(Map<String, dynamic> raw) => HeroDemoTab(
    demoId: raw['demoId'] as String,
    label: raw['label'] as String,
    title: raw['title'] as String,
    caption: raw['caption'] as String,
    sourcePath: raw['sourcePath'] as String,
    lineCount: raw['lineCount'] as int,
    sourceHref: raw['sourceHref'] as String,
    frameTick: raw['frameTick'] as bool,
    mouse: raw['mouse'] as bool,
  );
}
