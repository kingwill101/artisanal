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

class _DrawerState extends State<Drawer> with AnimationMixin {
  late final AnimationController _slide;

  @override
  void initState() {
    super.initState();
    // Start open drawers fully slid in; only closed->open transitions animate.
    _slide = createAnimationController(
      value: widget.open ? 1.0 : 0.0,
      duration: const Duration(milliseconds: 150),
    );
    _slide.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  Cmd? didUpdateWidget(covariant Drawer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.open && widget.open) {
      final cmd = _slide.forward(from: 0.0);
      if (_slide.isAnimating) schedule(cmd);
    } else if (oldWidget.open && !widget.open) {
      // Keep the overlay mounted through the reverse segment (build
      // unmounts at value 0); under reduced motion reverse() snaps to 0
      // synchronously, so the close is immediate there.
      final cmd = _slide.reverse();
      if (_slide.isAnimating) schedule(cmd);
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.open && _slide.value <= 0.0) return widget.child;
    final theme = ThemeScope.of(context);
    final slideProgress = _slide.value.clamp(0.0, 1.0);
    final dimmedChild = widget.backdropOpacity > 0.0
        ? Tint(
            color: widget.backdropColor ?? theme.background,
            opacity: widget.backdropOpacity * slideProgress,
            child: widget.child,
          )
        : widget.child;

    final dismissLayer = widget.dismissible && widget.open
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
        final fullWidth = math.min(widget.width, math.max(1, availW - 1));
        final effectiveWidth = (fullWidth * slideProgress).round().clamp(
          0,
          fullWidth,
        );
        // The Escape guard wraps only the panel subtree: nested
        // panel content gets first claim, an unconsumed Escape
        // dismisses this drawer, and covered drawers in the
        // background branch are never reached.
        final panel = _DrawerEscapeGuard(
          enabled:
              widget.open && widget.dismissible && widget.onDismiss != null,
          onDismiss: widget.onDismiss,
          child: SizedBox(width: effectiveWidth, child: widget.drawer),
        );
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

/// Post-child Escape fallback for a drawer panel.
///
/// Runs after the panel subtree declines Escape, before dispatch
/// reaches the dismiss layer or the covered background, so one
/// Escape dismisses only the visible drawer.
class _DrawerEscapeGuard extends StatefulWidget {
  _DrawerEscapeGuard({
    required this.enabled,
    required this.onDismiss,
    required this.child,
  });

  final bool enabled;
  final CmdCallback? onDismiss;
  final Widget child;

  @override
  State createState() => _DrawerEscapeGuardState();
}

class _DrawerEscapeGuardState extends State<_DrawerEscapeGuard> {
  @override
  Cmd? handleUpdate(Msg msg) {
    if (widget.enabled && msg is KeyMsg && msg.key.type == KeyType.escape) {
      return widget.onDismiss?.call() ?? Cmd.none();
    }
    return null;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
