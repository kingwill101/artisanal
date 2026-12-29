import 'dart:math' as math;

import 'package:artisanal/runtime.dart' show Cmd, KeyMsg, Msg;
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
class Drawer extends StatefulWidget {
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
  State<Drawer> createState() => _DrawerState();
}

class _DrawerState extends State<Drawer> {
  @override
  Cmd? handleUpdate(Msg msg) {
    // Post-child: nested content (e.g. a TextEditor search bar) gets
    // first claim on Escape; only an unconsumed Escape dismisses.
    if (widget.open &&
        widget.dismissible &&
        widget.onDismiss != null &&
        msg is KeyMsg &&
        msg.key.type == KeyType.escape) {
      return widget.onDismiss!() ?? Cmd.none();
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.open) return widget.child;
    final theme = ThemeScope.of(context);
    final dimmedChild = widget.backdropOpacity > 0.0
        ? Tint(
            color: widget.backdropColor ?? theme.background,
            opacity: widget.backdropOpacity,
            child: widget.child,
          )
        : widget.child;

    final dismissLayer = widget.dismissible
        ? GestureDetector(
            onTap: () => widget.onDismiss?.call(),
            child: Container(),
          )
        : Container();

    return LayoutBuilder(
      builder: (context, constraints) {
        // Never wider than the available width (minus a 1-cell
        // backdrop strip so the dismiss layer stays reachable when
        // the requested width exceeds it). Falls back to the
        // requested width with neither constraints nor a MediaQuery.
        final availW = constraints.maxWidth.isFinite
            ? constraints.maxWidth.toInt()
            : (MediaQuery.maybeOf(context)?.size.width.toInt() ??
                  widget.width + 1);
        final effectiveWidth = math.min(widget.width, math.max(1, availW - 1));
        final panel = SizedBox(width: effectiveWidth, child: widget.drawer);
        final positioned = widget.side == SidebarSide.left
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

        return Stack(
          fit: StackFit.expand,
          children: [
            IgnorePointer(ignoring: true, child: dimmedChild),
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              bottom: 0,
              child: dismissLayer,
            ),
            positioned,
          ],
        );
      },
    );
  }
}
