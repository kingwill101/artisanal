library;

import '../core/framework.dart' show BuildContext, InheritedWidget;
import '../media/media_query.dart' show MediaQuery;
import 'theme.dart' show Theme;

/// Provides a theme to descendant widgets via the build context.
class ThemeScope extends InheritedWidget {
  ThemeScope({required this.theme, required super.child, super.key});

  final Theme theme;

  // Minted once: Theme.adaptive() builds a new Theme per call, which
  // defeated identical() caches in consumers on every build. The
  // brightness variants are memoized on this instance by
  // withHasDarkBackground, so both resolutions stay stable.
  static final Theme _adaptiveFallback = Theme.adaptive();

  /// Returns the nearest theme from the context, or an adaptive theme.
  ///
  /// The ambient [MediaQuery] brightness, when present, overrides the
  /// theme's own [Theme.hasDarkBackground].
  static Theme of(BuildContext context) {
    final resolved = maybeOf(context) ?? _adaptiveFallback;
    final dark = MediaQuery.maybeOf(context)?.hasDarkBackground;
    return dark == null ? resolved : resolved.withHasDarkBackground(dark);
  }

  /// Returns the nearest theme from the context, if any.
  static Theme? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<ThemeScope>()?.theme;
  }

  @override
  bool updateShouldNotify(covariant ThemeScope oldWidget) {
    return theme != oldWidget.theme;
  }
}
