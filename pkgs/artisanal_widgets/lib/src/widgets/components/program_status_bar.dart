import 'package:artisanal/terminal.dart'
    show ProgramStatusPresentation, ProgramStatusStore;
import 'package:artisanal/style.dart' show Color;

import '_component_foundation.dart';
import 'status_line.dart';

/// Compact status-bar summary of OSC 7501 program status records.
///
/// Pass either a [store] (recomputed on rebuild) or a prebuilt
/// [presentation]. The bar shows the effective state, primary record label,
/// progress, and message; it renders nothing when no records exist.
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
    return StatusLine(
      left: [StatusItem.text(_summary(current))],
      background: background,
      foreground: foreground,
      padding: padding,
    );
  }

  static String _summary(ProgramStatusPresentation presentation) {
    final primary = presentation.primary!;
    final parts = <String>[primary.state.name];
    final label = primary.title ?? primary.effectiveApp ?? primary.id;
    if (label != null && label.isNotEmpty) parts.add(label);
    final progress = primary.progress;
    if (progress != null) parts.add('$progress%');
    if (presentation.recordCount > 1) {
      parts.add('+${presentation.recordCount - 1}');
    }
    final msg = primary.msg;
    if (msg != null && msg.isNotEmpty) parts.add(msg);
    return parts.join(' · ');
  }
}
