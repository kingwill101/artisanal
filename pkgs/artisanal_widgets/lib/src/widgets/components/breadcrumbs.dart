import 'package:artisanal/style.dart';
import 'package:artisanal_widgets/src/widgets/components/button.dart';
import 'package:artisanal_widgets/src/widgets/core/widget.dart';

import '../core/framework.dart';

import 'package:artisanal_widgets/src/widgets/layout/_layout_core.dart';

import '../theme/theme_scope.dart';

import 'package:artisanal_widgets/src/widgets/components/component_style.dart';

/// An item in a breadcrumb navigation trail.
class BreadcrumbItem {
  const BreadcrumbItem(this.label, {this.onTap, this.enabled = true});

  final String label;
  final CmdCallback? onTap;
  final bool enabled;
}

/// A horizontal breadcrumb trail showing navigation hierarchy.
///
/// The [Breadcrumbs] widget displays a list of [items] separated by [separator].
/// Clicking a breadcrumb invokes its [BreadcrumbItem.onTap] callback.
///
/// Set [interactiveLast] to `true` to make the last item clickable as well.
///
/// Example:
/// ```dart
/// Breadcrumbs(
///   items: [
///     BreadcrumbItem('Home', onTap: () => navigate('/')),
///     BreadcrumbItem('Settings', onTap: () => navigate('/settings')),
///     BreadcrumbItem('Theme', onTap: () => navigate('/settings/theme')),
///   ],
/// )
/// ```
class Breadcrumbs extends StatelessWidget {
  Breadcrumbs({
    required this.items,
    this.separator = '/',
    this.gap = 1,
    this.interactiveLast = false,
    super.key,
  });

  final List<BreadcrumbItem> items;
  final String separator;
  final int gap;
  final bool interactiveLast;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final activeStyle =
        copyStyle(theme.labelMedium, hasDarkBackground: theme.hasDarkBackground)
          ..foreground(theme.onSurface)
          ..bold();
    final inactiveStyle = copyStyle(
      theme.labelMedium,
      hasDarkBackground: theme.hasDarkBackground,
    )..foreground(theme.muted);

    return LayoutBuilder(
      builder: (context, constraints) {
        final available = constraints.maxWidth.isFinite
            ? constraints.maxWidth.round()
            : 1 << 20;
        final visible = _visibleItems(available);
        return Row(
          gap: gap,
          children: [
            for (var i = 0; i < visible.length; i++) ...[
              _crumb(
                visible[i],
                i == visible.length - 1,
                activeStyle,
                inactiveStyle,
              ),
              if (i < visible.length - 1) Text(separator, style: inactiveStyle),
            ],
          ],
        );
      },
    );
  }

  bool _clickable(BreadcrumbItem item, bool isLast) =>
      item.onTap != null && item.enabled && (!isLast || interactiveLast);

  int _totalWidth(List<BreadcrumbItem> trail) {
    if (trail.isEmpty) return 0;
    var width =
        Layout.visibleLength(separator) * (trail.length - 1) +
        gap * (2 * trail.length - 2);
    for (var i = 0; i < trail.length; i++) {
      width += Layout.visibleLength(trail[i].label);
      // Clickable crumbs are small ghost buttons (1 cell of padding per side).
      if (_clickable(trail[i], i == trail.length - 1)) width += 2;
    }
    return width;
  }

  /// Collapse middle crumbs behind an ellipsis when the trail is wider
  /// than its constraints, then ellipsize the surviving end labels if the
  /// collapsed trail still does not fit.
  List<BreadcrumbItem> _visibleItems(int available) {
    if (items.length <= 2 || _totalWidth(items) <= available) {
      return items;
    }
    final collapsed = <BreadcrumbItem>[
      items.first,
      const BreadcrumbItem(EllipsisChars.horizontal),
      items.last,
    ];
    if (_totalWidth(collapsed) <= available) return collapsed;
    final fixed =
        _totalWidth(collapsed) -
        Layout.visibleLength(items.first.label) -
        Layout.visibleLength(items.last.label);
    final budget = available - fixed;
    final cap = budget < 2 ? 1 : budget ~/ 2;
    BreadcrumbItem truncated(BreadcrumbItem item) => BreadcrumbItem(
      Layout.truncate(item.label, cap),
      onTap: item.onTap,
      enabled: item.enabled,
    );
    return [truncated(items.first), collapsed[1], truncated(items.last)];
  }

  Widget _crumb(
    BreadcrumbItem item,
    bool isLast,
    Style activeStyle,
    Style inactiveStyle,
  ) {
    final clickable =
        item.onTap != null && item.enabled && (!isLast || interactiveLast);
    if (clickable) {
      return Button(
        label: item.label,
        size: ButtonSize.small,
        variant: ButtonVariant.ghost,
        onPressed: item.onTap,
      );
    }
    final baseStyle = isLast ? activeStyle : inactiveStyle;
    final style = item.enabled
        ? baseStyle
        : (copyStyle(baseStyle, hasDarkBackground: baseStyle.hasDarkBackground)
            ..dim());
    return Text(item.label, style: style);
  }
}
