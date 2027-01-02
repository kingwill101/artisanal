import 'package:artisanal_widgets/src/widgets/core/widget.dart';
import 'package:artisanal_widgets/src/widgets/focus/focus.dart';

import '../core/framework.dart';

import 'package:artisanal_widgets/src/widgets/layout/_layout_core.dart';
import 'package:artisanal_widgets/src/widgets/components/component_style.dart';

import 'expandable.dart';

/// An expandable/collapsible section with a header.
///
/// The [Accordion] widget shows a [title] and expands to reveal its [child]
/// when [expanded] is `true`. Clicking the header toggles the expanded state
/// if [onChanged] is provided; with no [onChanged] the header is neither
/// tappable nor focusable.
///
/// Use [leading] to add an icon or indicator before the title.
///
/// Example:
/// ```dart
/// Accordion(
///   title: 'Advanced Settings',
///   leading: Icon('⚙'),
///   expanded: _expanded,
///   onChanged: (v) => setState(() => _expanded = v),
///   child: Column(children: [Toggle('Option 1'), Toggle('Option 2')]),
/// )
/// ```
///
/// This is a controlled-only widget delegating to [Expandable]; use
/// [Expandable] directly for uncontrolled or initially-expanded state.
class Accordion extends StatelessWidget {
  Accordion({
    required this.title,
    required this.child,
    this.expanded = false,
    this.onChanged,
    this.enabled = true,
    this.leading,
    this.padding,
    this.autofocus = false,
    this.focusId,
    this.focusController,
    super.key,
  });

  final String title;
  final Widget child;
  final bool expanded;
  final ValueCmdCallback<bool>? onChanged;
  final bool enabled;
  final Widget? leading;
  final EdgeInsets? padding;

  /// Whether to request keyboard focus on first build.
  final bool autofocus;

  /// Optional identifier used by the focus controller.
  final String? focusId;

  /// Optional controller to manage focus across accordions.
  final FocusController? focusController;

  @override
  Widget build(BuildContext context) {
    return Expandable(
      title: title,
      child: child,
      expanded: expanded,
      onChanged: onChanged,
      enabled: enabled,
      leading: leading,
      padding: padding,
      autofocus: autofocus,
      focusId: focusId,
      focusController: focusController,
    );
  }
}
