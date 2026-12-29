import 'dart:math' as math;

import 'package:artisanal/runtime.dart' show Cmd;
import 'package:artisanal/style.dart' show Color;
import 'package:artisanal/terminal.dart' show KeyType;

import '_component_foundation.dart';
import 'sidebar.dart';

/// A slide-out panel that overlays content from the left or right.
///
/// The [Drawer] displays its [child] with an optional dimmed backdrop and
/// reveals the [drawer] widget from [side] when [open] is `true`.
///
/// The drawer is dismissible by clicking the backdrop when [dismissible] is true.
/// Use [width] to control the drawer's width in cells.
///
/// Example:
/// ```dart
/// Drawer(
///   open: _showSidebar,
///   side: SidebarSide.left,
///   drawer: ListView(
///     children: [Text('Menu Item 1'), Text('Menu Item 2')],
///   ),
///   child: MainContent(),
/// )

/// ```
class Drawer extends StatelessWidget {
  Drawer({
    required this.child,
    required this.drawer,
    this.open = false,
    this.width = 28,
    this.side = SidebarSide.left,
    this.onDismiss,
    this.dismissible = true,
    this.backdropColor,
    this.backdropOpacity = 0.6,
    super.key,
  });

  final Widget child;
  final Widget drawer;
  final bool open;
  final int width;
  final SidebarSide side;
  final CmdCallback? onDismiss;
  final bool dismissible;
  final Color? backdropColor;
  final double backdropOpacity;

  @override
  Widget build(BuildContext context) {
    if (!open) return child;
    final theme = ThemeScope.of(context);
    final dimmedChild = backdropOpacity > 0.0
        ? Tint(
            color: backdropColor ?? theme.background,
            opacity: backdropOpacity,
            child: child,
          )
        : child;

    final dismissLayer = dismissible
        ? GestureDetector(onTap: () => onDismiss?.call(), child: Container())
        : Container();

    // Never wider than the screen (minus a 1-cell backdrop strip so the
    // dismiss layer stays reachable when the requested width exceeds it).
    final screenW = MediaQuery.of(context).size.width.round();
    final effectiveWidth = screenW > 0
        ? math.min(width, math.max(1, screenW - 1))
        : width;
    final panel = SizedBox(width: effectiveWidth, child: drawer);
    final positioned = side == SidebarSide.left
        ? Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: effectiveWidth,
            child: panel,
          )
        : Positioned(
            right: 0,
            top: 0,
            bottom: 0,
            width: effectiveWidth,
            child: panel,
          );

    final stack = Stack(
      fit: StackFit.expand,
      children: [
        IgnorePointer(ignoring: true, child: dimmedChild),
        Positioned(left: 0, right: 0, top: 0, bottom: 0, child: dismissLayer),
        positioned,
      ],
    );

    if (!dismissible || onDismiss == null) return stack;
    return KeyboardListener(
      onKey: (msg) {
        if (msg.key.type == KeyType.escape) {
          onDismiss!();
          return Cmd.none();
        }
        return null;
      },
      child: stack,
    );
  }
}
