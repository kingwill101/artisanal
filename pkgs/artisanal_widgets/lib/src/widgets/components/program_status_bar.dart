import 'package:artisanal/layout.dart' show Layout;
import 'package:artisanal/style.dart' show Color, DotChars;
import 'package:artisanal/terminal.dart'
    show ProgramStatusPresentation, ProgramStatusStore;

import '_component_foundation.dart';
import 'status_line.dart';

/// Compact status-bar summary of OSC 7501 program status records.
///
/// Pass either a [store] (recomputed on rebuild) or a prebuilt
/// [presentation]. The bar shows the effective state, primary record label,
/// progress, and message; it renders nothing when no records exist. In narrow
/// panes the state and whole percentage take priority over the label and message.
class ProgramStatusBar extends StatelessWidget {
  ProgramStatusBar({
    this.store,
    this.presentation,
    this.background,
    this.foreground,
    this.padding,
    super.key,
  }) : assert(
         (store != null) != (presentation != null),
         'Provide exactly one of store or presentation.',
       );

  /// Store inspected during build when [presentation] is omitted.
  final ProgramStatusStore? store;

  /// Precomputed presentation snapshot.
  final ProgramStatusPresentation? presentation;

  /// Background color override.
  final Color? background;

  /// Foreground color override.
  final Color? foreground;

  /// Padding override.
  final EdgeInsets? padding;

  @override
  Widget build(BuildContext context) {
    final current = presentation ?? ProgramStatusPresentation.fromStore(store!);
    if (current.isEmpty) return SizedBox.shrink();
    final insets = padding ?? const EdgeInsets.symmetric(horizontal: 1);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth - roundClamp(insets.left) - roundClamp(insets.right);
        return StatusLine(
          left: [StatusItem.text(_summary(current, width))],
          background: background,
          foreground: foreground,
          padding: insets,
        );
      },
    );
  }

  static String _summary(ProgramStatusPresentation presentation, double width) {
    if (width < 1) return '';
    const separator = ' ${DotChars.middle} ';
    final primary = presentation.primary!;
    final state = primary.state.name;
    final progress = primary.progress == null ? null : '${primary.progress}%';

    // Reserve the state and the complete percentage before spending cells
    // on optional text. Never clip a count or a percentage mid-number.
    var remaining = width - Layout.visibleLength([state, ?progress].join(separator));
    if (remaining < 0) {
      final compact = [state, ?progress].join(' ');
      return Layout.visibleLength(compact) <= width
          ? compact
          : Layout.truncate(state, width.floor());
    }

    final parts = [state];
    void addDetail(String? value, {bool truncate = true}) {
      if (value == null || value.isEmpty) return;
      final available = remaining - Layout.visibleLength(separator);
      final cells = Layout.visibleLength(value);
      if (cells <= available) {
        parts.add(value);
        remaining = available - cells;
      } else if (truncate && available >= 2) {
        parts.add(Layout.stripAnsi(Layout.truncate(value, available.floor())));
        remaining = 0;
      }
    }

    addDetail(primary.title ?? primary.effectiveApp ?? primary.id);
    if (progress != null) parts.add(progress);
    if (presentation.recordCount > 1) {
      addDetail('+${presentation.recordCount - 1}', truncate: false);
    }
    addDetail(primary.msg);
    return parts.join(separator);
  }
}
