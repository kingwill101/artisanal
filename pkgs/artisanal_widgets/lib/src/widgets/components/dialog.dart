/// General-purpose modal dialog panel and presentation helper.
///
/// {@category Widgets}
library;

import 'package:artisanal/style.dart' show Color;

import '_component_foundation.dart';
import '../navigation/animation_style.dart' show AnimationStyle;
import '../navigation/dialog_route.dart' show showDialog;
import 'dialog_alert.dart' show DialogAlert;
import 'dialog_confirm.dart' show DialogConfirm;
import 'dialog_prompt.dart' show DialogPrompt;

import '../navigation/route_settings.dart' show RouteSettings;
import 'frame.dart' as widget_frame;

/// Builds one section of a [Dialog] using the dialog's [BuildContext].
///
/// The context is inside the dialog route: use it for theme lookups, and use
/// `Navigator.of(context).pop(result)` in actions to close with a result.
typedef DialogBuilder = Widget Function(BuildContext context);

/// Builds the action row widgets for a [Dialog].
typedef DialogActionsBuilder = List<Widget> Function(BuildContext context);

/// A centered modal dialog panel with title/content/actions builders or a
/// custom [child].
///
/// [Dialog] renders the panel surface and layout only. Present it with
/// [Dialog.show] (a thin wrapper over `showDialog` / `DialogRoute`) to get:
///
/// * a modal barrier that blocks pointer input to content below, dismissible
///   by tapping the backdrop when `barrierDismissible` is true and optionally
///   painted with `barrierColor`;
/// * `Escape` dismissal routed through the dialog route (only the topmost
///   dialog receives it when routes are stacked);
/// * focus trapping via the widgets focus system (`FocusScope(isTrapped:
///   true)`); closing the dialog restores focus to the previously focused
///   node, including when dialogs are stacked;
/// * stacked dialog management and a result future completed by
///   `Navigator.of(context).pop(result)` from action buttons.
///
/// ## Why not host `PopupBehavior`?
///
/// The TEA-side `PopupBehavior`/`LayerHost` stack owns placement, dismissal,
/// and focus trapping for models that have no widget focus system. Modal
/// widgets already host equivalent mechanics natively: `DialogRoute` traps
/// focus with `FocusScope(isTrapped: true)`, the shared [FocusController]
/// saves/restores focus across nested traps, and `Navigator` owns stacking
/// plus the barrier gesture and Escape handling. Hosting `PopupBehavior`
/// through a `WidgetBehaviorContext` would duplicate all three mechanisms and
/// force a synthetic layer/focus registry onto the widget tree, so it is
/// deliberately not used here.
///
/// ## Animation
///
/// [Dialog.show] reuses the existing `DialogRoute` animation: its
/// `AnimationController` fades the barrier between transparent and full
/// `barrierColor` using [AnimationStyle]. There is no separate scale/fade on
/// the panel itself because terminal cells have no alpha compositing and the
/// dialog must remain readable immediately on input.
///
/// ```dart
/// final confirmed = await Dialog.show<bool>(
///   context,
///   titleBuilder: (ctx) => Text(
///     'Delete session?',
///     style: ThemeScope.of(ctx).titleMedium,
///   ),
///   contentBuilder: (ctx) => Text(
///     'This cannot be undone.',
///     style: ThemeScope.of(ctx).bodyMedium,
///   ),
///   actionsBuilder: (ctx) => [
///     Button(
///       label: 'Cancel',
///       onPressed: () {
///         Navigator.of(ctx).pop(false);
///         return null;
///       },
///     ),
///     Button(
///       label: 'Delete',
///       variant: ButtonVariant.danger,
///       onPressed: () {
///         Navigator.of(ctx).pop(true);
///         return null;
///       },
///     ),
///   ],
/// );
/// ```
class Dialog extends StatelessWidget {
  Dialog({
    this.child,
    this.titleBuilder,
    this.contentBuilder,
    this.actionsBuilder,
    this.width,
    this.height,
    this.padding,
    super.key,
  }) : assert(
         child == null ||
             (titleBuilder == null &&
                 contentBuilder == null &&
                 actionsBuilder == null),
         'Dialog takes either child or title/content/actions builders, not '
         'both.',
       );

  /// Full custom dialog body, replacing the built-in title/content/actions
  /// layout.
  final Widget? child;

  /// Builds the optional title section above the content.
  final DialogBuilder? titleBuilder;

  /// Builds the optional body content.
  final DialogBuilder? contentBuilder;

  /// Builds optional action widgets rendered in a right-aligned footer row.
  final DialogActionsBuilder? actionsBuilder;

  /// Panel width in columns.
  ///
  /// Defaults to `DialogThemeData.width` or 60.
  final int? width;

  /// Optional panel height in rows.
  ///
  /// When null the panel sizes to its content.
  final int? height;

  /// Inner padding of the panel.
  ///
  /// Defaults to 2 columns horizontally and 1 row vertically.
  final EdgeInsets? padding;

  /// Shows a modal [Dialog] and returns a future that completes with the
  /// result passed to `Navigator.of(dialogContext).pop(result)`.
  ///
  /// [barrierDismissible] controls both backdrop taps and Escape dismissal.
  /// [barrierColor] paints the barrier behind the panel; pass an opaque dim
  /// color from the theme (for example `theme.background`) for a covered
  /// backdrop, or leave it null for a transparent barrier that still blocks
  /// input. Terminal cells have no alpha compositing, so the barrier color
  /// is either fully painted or absent.
  ///
  /// The returned future completes with `null` when the dialog is dismissed
  /// by Escape, a backdrop tap, or route removal without a result.
  static Future<T?> show<T>(
    BuildContext context, {
    Widget? child,
    DialogBuilder? titleBuilder,
    DialogBuilder? contentBuilder,
    DialogActionsBuilder? actionsBuilder,
    bool barrierDismissible = true,
    Color? barrierColor,
    String? barrierLabel,
    bool useSafeArea = true,
    Alignment alignment = Alignment.center,
    num? width,
    num? height,
    RouteSettings? routeSettings,
    AnimationStyle? animationStyle,
  }) {
    return showDialog<T>(
      context: context,
      barrierDismissible: barrierDismissible,
      barrierColor: barrierColor,
      barrierLabel: barrierLabel,
      useSafeArea: useSafeArea,
      alignment: alignment,
      routeSettings: routeSettings,
      animationStyle: animationStyle,
      builder: (dialogContext) => Dialog(
        child: child,
        titleBuilder: titleBuilder,
        contentBuilder: contentBuilder,
        actionsBuilder: actionsBuilder,
        width: width?.toInt(),
        height: height?.toInt(),
      ),
    );
  }

  /// Shows an alert dialog; completes when dismissed. See [DialogAlert.show].
  static Future<void> showAlert(
    BuildContext context, {
    required String title,
    String? message,
    String buttonLabel = 'OK',
  }) => DialogAlert.show(
    context,
    title: title,
    message: message,
    buttonLabel: buttonLabel,
  );

  /// Shows a confirmation dialog; completes `true` on confirm, `false` on
  /// cancel, and `null` on barrier/Escape dismissal. See [DialogConfirm.show].
  static Future<bool?> showConfirm(
    BuildContext context, {
    required String title,
    String? message,
    String confirmLabel = 'Confirm',
    String cancelLabel = 'Cancel',
  }) => DialogConfirm.show(
    context,
    title: title,
    message: message,
    confirmLabel: confirmLabel,
    cancelLabel: cancelLabel,
  );

  /// Shows a text prompt dialog; completes with the submitted text or
  /// `null` when cancelled. See [DialogPrompt.show].
  static Future<String?> showPrompt(
    BuildContext context, {
    required String title,
    Widget? description,
    String? placeholder,
    String? initialValue,
  }) => DialogPrompt.show(
    context,
    title: title,
    description: description,
    placeholder: placeholder,
    initialValue: initialValue,
  );

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final dialogTheme = theme.dialogTheme;
    final background = dialogTheme?.background ?? theme.surface;
    final resolvedWidth = width ?? dialogTheme?.width ?? 60;
    final resolvedPadding =
        padding ?? const EdgeInsets.symmetric(horizontal: 2, vertical: 1);

    Widget body;
    if (child != null) {
      body = child!;
    } else {
      final title = titleBuilder?.call(context);
      final content = contentBuilder?.call(context);
      final actions = actionsBuilder?.call(context) ?? const <Widget>[];
      body = Column(
        gap: 1,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          ?title,
          ?content,
          if (actions.isNotEmpty)
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              gap: 1,
              children: actions,
            ),
        ],
      );
    }

    return SizedBox(
      width: resolvedWidth,
      height: height,
      child: widget_frame.Frame(
        background: background,
        padding: resolvedPadding,
        child: body,
      ),
    );
  }
}
