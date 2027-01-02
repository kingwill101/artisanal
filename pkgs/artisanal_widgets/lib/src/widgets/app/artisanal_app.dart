/// High-level app shell for artisanal widgets.
library;

import 'package:artisanal/runtime.dart' show View;

import '../components/debug_console.dart'
    show DebugConsoleController, DebugConsoleHost;
import '../core/framework.dart' show BuildContext, StatelessWidget;
import '../core/widget.dart';
import '../layout/image.dart' show ImageAutoMode;
import '../navigation/navigation.dart'
    show
        Navigator,
        NavigatorObserver,
        PopBehavior,
        RouteFactory,
        RouteWidgetBuilder;
import '../media/media_query.dart' show MediaQuery;
import '../theme/theme.dart' show Theme;
import '../theme/theme_scope.dart' show ThemeScope;
import 'widget_app.dart';

/// Controls how [ArtisanalApp] resolves its shell theme.
enum ThemeMode {
  /// Follow the terminal background when possible.
  system,

  /// Always use the light/base theme.
  light,

  /// Always use the dark theme.
  dark,
}

/// A high-level root shell for artisanal widget applications.
///
/// [ArtisanalApp] configures theming, terminal background publication,
/// navigation, and window title handling on top of [WidgetApp].
///
/// For simple apps, pass a [home] widget and optional named [routes]:
///
/// ```dart
/// final app = ArtisanalApp(
///   title: 'Demo',
///   themeMode: ThemeMode.system,
///   home: HomeScreen(),
/// );
/// ```
///
/// If you already have a fully composed widget tree, pass [child] instead.
final class ArtisanalApp extends WidgetApp {
  ArtisanalApp({
    this.title,
    this.theme,
    this.darkTheme,
    this.themeMode = ThemeMode.system,
    this.themeBuilder,
    super.imageAutoMode = ImageAutoMode.environment,
    this.child,
    this.home,
    this.routes,
    this.initialRoute,
    this.onGenerateRoute,
    this.onUnknownRoute,
    this.popBehavior = PopBehavior.defaultBehavior,
    this.observers = const [],
    this.debugConsoleController,
    this.debugConsoleHeight = 8,
    this.debugConsoleCapturePrint = false,
    this.debugConsoleCaptureErrors = false,
    super.useHitTesting = true,
    super.handleFrameTick = false,
    super.quitOnCtrlC = true,
    super.disableAnimations = false,
    super.initialHasDarkBackground = true,
    super.enableRenderMetrics = true,
    super.enableRenderMetricsInjection = true,
    super.textSelectionMode = TextSelectionMode.scopedOnly,
    super.copySelectionOnRelease = false,
    super.debugRebuilds = false,
  }) : assert(
         child != null ||
             home != null ||
             routes != null ||
             onGenerateRoute != null,
         'Provide child, home, routes, or onGenerateRoute.',
       ),
       assert(
         child == null ||
             (home == null &&
                 routes == null &&
                 initialRoute == null &&
                 onGenerateRoute == null &&
                 onUnknownRoute == null),
         'child cannot be combined with navigation parameters.',
       ),
       super(
         _ArtisanalAppRoot(
           appTheme: theme,
           darkTheme: darkTheme,
           themeMode: themeMode,
           themeBuilder: themeBuilder,
           child: child,
           home: home,
           routes: routes,
           initialRoute: initialRoute,
           onGenerateRoute: onGenerateRoute,
           onUnknownRoute: onUnknownRoute,
           popBehavior: popBehavior,
           observers: observers,
           debugConsoleController: debugConsoleController,
           debugConsoleHeight: debugConsoleHeight,
         ),
         backgroundColorBuilder: (dark) => _resolveArtisanalTheme(
           theme: theme,
           darkTheme: darkTheme,
           themeMode: themeMode,
           themeBuilder: themeBuilder,
           hasDarkBackground: dark,
         ).background,
       );

  /// Terminal window title published via [View.windowTitle].
  final String? title;

  /// Explicit theme for the app shell.
  ///
  /// When omitted, [Theme.adaptive] is used.
  final Theme? theme;

  /// Explicit dark theme used when [themeMode] resolves to [ThemeMode.dark] or
  /// a terminal-driven dark system theme.
  final Theme? darkTheme;

  /// Controls whether the shell follows the terminal background or forces a
  /// specific light/dark theme choice.
  final ThemeMode themeMode;

  /// Optional dynamic theme callback evaluated during each view build.
  ///
  /// This allows the app shell to follow external theme state while still
  /// publishing the correct terminal background color.
  final Theme Function()? themeBuilder;

  /// Fully composed widget tree to render directly.
  final Widget? child;

  /// Root widget for the navigator's default `'/'` route.
  final Widget? home;

  /// Named routes for the app shell navigator.
  final Map<String, RouteWidgetBuilder>? routes;

  /// Initial named route to display.
  final String? initialRoute;

  /// Route factory used when [routes] cannot resolve a route.
  final RouteFactory? onGenerateRoute;

  /// Fallback route factory for unknown routes.
  final RouteFactory? onUnknownRoute;

  /// Keyboard pop behavior for the navigator.
  final PopBehavior popBehavior;

  /// Navigation observers attached to the shell navigator.
  final List<NavigatorObserver> observers;

  /// Optional developer console controller exposed to the app subtree.
  ///
  /// When provided, [ArtisanalApp] mounts a built-in bottom console pane that
  /// can be toggled with `F10`.
  final DebugConsoleController? debugConsoleController;

  /// Number of visible log rows in the built-in debug console.
  final int debugConsoleHeight;

  /// Whether `runWidgetApp` should capture `print()` output into the
  /// attached [debugConsoleController].
  final bool debugConsoleCapturePrint;

  /// Whether `runWidgetApp` should capture uncaught zone errors into the
  /// attached [debugConsoleController].
  final bool debugConsoleCaptureErrors;

  // Wrapper View cache keyed on the base view identity. [title] is final,
  // so a base identity hit never needs a title re-check. Returning the same
  // wrapper instance lets Program's identity-based render skip fire.
  Object? _cachedBaseView;
  View? _cachedWrapperView;

  @override
  Object view() {
    final base = super.view();
    if (title == null || title!.isEmpty) return base;

    final cachedWrapper = _cachedWrapperView;
    if (cachedWrapper != null && identical(base, _cachedBaseView)) {
      return cachedWrapper;
    }

    View? wrapper;
    if (base is View) {
      wrapper = View(
        content: base.content,
        onMouse: base.onMouse,
        cursor: base.cursor,
        backgroundColor: base.backgroundColor,
        foregroundColor: base.foregroundColor,
        windowTitle: title,
        progressBar: base.progressBar,
        altScreen: base.altScreen,
        reportFocus: base.reportFocus,
        bracketedPaste: base.bracketedPaste,
        mouseMode: base.mouseMode,
        keyboardEnhancements: base.keyboardEnhancements,
      );
    } else if (base is String) {
      wrapper = View(content: base, windowTitle: title);
    }

    if (wrapper == null) return base;
    _cachedBaseView = base;
    _cachedWrapperView = wrapper;
    return wrapper;
  }
}

final class _ArtisanalAppRoot extends StatelessWidget {
  _ArtisanalAppRoot({
    this.appTheme,
    this.darkTheme,
    required this.themeMode,
    this.themeBuilder,
    this.child,
    this.home,
    this.routes,
    this.initialRoute,
    this.onGenerateRoute,
    this.onUnknownRoute,
    required this.popBehavior,
    required this.observers,
    this.debugConsoleController,
    required this.debugConsoleHeight,
  });

  final Theme? appTheme;
  final Theme? darkTheme;
  final ThemeMode themeMode;
  final Theme Function()? themeBuilder;
  final Widget? child;
  final Widget? home;
  final Map<String, RouteWidgetBuilder>? routes;
  final String? initialRoute;
  final RouteFactory? onGenerateRoute;
  final RouteFactory? onUnknownRoute;
  final PopBehavior popBehavior;
  final List<NavigatorObserver> observers;
  final DebugConsoleController? debugConsoleController;
  final int debugConsoleHeight;

  @override
  Widget build(BuildContext context) {
    final resolvedTheme = _resolveArtisanalTheme(
      theme: appTheme,
      darkTheme: darkTheme,
      themeMode: themeMode,
      themeBuilder: themeBuilder,
      hasDarkBackground: MediaQuery.maybeOf(context)?.hasDarkBackground ?? true,
    );
    var root =
        child ??
        Navigator(
          home: home,
          routes: routes,
          initialRoute: initialRoute,
          onGenerateRoute: onGenerateRoute,
          onUnknownRoute: onUnknownRoute,
          popBehavior: popBehavior,
          observers: observers,
        );

    final consoleController = debugConsoleController;
    if (consoleController != null) {
      root = DebugConsoleHost(
        controller: consoleController,
        consoleHeight: debugConsoleHeight,
        child: root,
      );
    }

    return ThemeScope(theme: resolvedTheme, child: root);
  }
}

Theme _resolveArtisanalTheme({
  Theme? theme,
  Theme? darkTheme,
  required ThemeMode themeMode,
  Theme Function()? themeBuilder,
  required bool hasDarkBackground,
}) {
  final builtTheme = themeBuilder?.call();
  if (builtTheme != null) return builtTheme;

  return switch (themeMode) {
    ThemeMode.light => theme ?? darkTheme ?? Theme.light(),
    ThemeMode.dark => darkTheme ?? theme ?? Theme.dark(),
    ThemeMode.system => switch ((theme, darkTheme)) {
      (null, null) => Theme.adaptive(hasDarkBackground: hasDarkBackground),
      _ =>
        hasDarkBackground
            ? darkTheme ?? theme ?? Theme.dark()
            : theme ?? darkTheme ?? Theme.light(),
    },
  };
}
