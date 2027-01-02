/// Theme system for widgets.
///
/// Provides semantic color slots, text styles, and optional component-level
/// theme data that widgets can use for consistent theming.
///
/// The theme system is layered:
/// 1. **Semantic colors** — primary, surface, error, etc.
/// 2. **Extended colors** — surfaceVariant, highlight, info, etc.
/// 3. **Text styles** — title, body, label at multiple sizes.
/// 4. **Component themes** — optional per-widget theme overrides.
///
/// Extended colors and component themes are optional; widgets fall back to
/// deriving values from the core semantic colors when they are not set.
///
/// ```dart
/// // Read the ambient theme in build():
/// final theme = ThemeScope.of(context);
/// final color = theme.primary;
/// final style = theme.titleLarge;
///
/// // Provide a custom theme at the app root:
/// ThemeScope(theme: Theme.dark(), child: MyApp());
///
/// // Customize component themes:
/// Theme.dark().copyWith(
///   statusBarTheme: StatusBarThemeData(background: myColor),
/// );
/// ```
library;

export 'theme_data.dart';

import 'package:artisanal/style.dart'
    show Color, Style, AdaptiveColor, AnsiColor, isDarkColorRgb;

import 'theme_data.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Theme
// ─────────────────────────────────────────────────────────────────────────────

/// Theme containing semantic colors, text styles, and component themes.
///
/// Equality is identity: cache and share a `Theme` instance (e.g. a
/// `static final`) instead of constructing one per build. The adaptive
/// fallback used when no `ThemeScope` ancestor exists is memoized per
/// brightness, and [withHasDarkBackground] memoizes per-instance
/// variants, so `identical()` checks in dependents stay stable for
/// those paths. New instances notify all `ThemeScope` dependents.
class Theme {
  Theme({
    // Core semantic colors (required)
    required this._primary,
    required this._secondary,
    required this._surface,
    required this._background,
    required this._error,
    required this._success,
    required this._warning,
    required this._onPrimary,
    required this._onSecondary,
    required this._onSurface,
    required this._onBackground,
    required this._onError,
    required this._muted,
    required this._border,
    this._surfaceVariant,
    this._onSurfaceVariant,
    this._outline,
    this._info,
    this._onSuccess,
    this._onWarning,
    this._onInfo,
    this._highlight,
    this._onHighlight,
    this._shadow,
    // Text styles (required)
    required this.titleLarge,
    required this.titleMedium,
    required this.titleSmall,
    required this.bodyLarge,
    required this.bodyMedium,
    required this.bodySmall,
    required this.labelLarge,
    required this.labelMedium,
    required this.labelSmall,
    // Component themes (optional)
    this.statusBarTheme,
    this.accentPanelTheme,
    this.commandPaletteTheme,
    this.listRowTheme,
    this.dialogTheme,
    this.gitDiffTheme,
    this.editorTheme,
    this.hasDarkBackground = true,
  });

  /// Whether [AdaptiveColor] slots resolve as on a dark terminal background.
  final bool hasDarkBackground;

  Theme? _cachedDarkVariant;
  Theme? _cachedLightVariant;

  // ─────────────────────────────────────────────────────────────────────────────
  // Core Semantic Colors
  // ─────────────────────────────────────────────────────────────────────────────

  final Color _primary;

  /// Primary accent color for interactive elements.
  Color get primary => _resolve(_primary);

  final Color _secondary;

  /// Secondary accent color for less prominent elements.
  Color get secondary => _resolve(_secondary);

  final Color _surface;

  /// Surface color for cards, panels, etc.
  Color get surface => _resolve(_surface);

  final Color _background;

  /// Background color for the main area.
  Color get background => _resolve(_background);

  final Color _error;

  /// Error/danger color.
  Color get error => _resolve(_error);

  final Color _success;

  /// Success color.
  Color get success => _resolve(_success);

  final Color _warning;

  /// Warning color.
  Color get warning => _resolve(_warning);

  final Color _onPrimary;

  /// Text color on primary backgrounds.
  Color get onPrimary => _resolve(_onPrimary);

  final Color _onSecondary;

  /// Text color on secondary backgrounds.
  Color get onSecondary => _resolve(_onSecondary);

  final Color _onSurface;

  /// Text color on surface backgrounds.
  Color get onSurface => _resolve(_onSurface);

  final Color _onBackground;

  /// Text color on main background.
  Color get onBackground => _resolve(_onBackground);

  final Color _onError;

  /// Text color on error backgrounds.
  Color get onError => _resolve(_onError);

  final Color _muted;

  /// Muted/dimmed text color.
  Color get muted => _resolve(_muted);

  final Color _border;

  /// Border color.
  Color get border => _resolve(_border);

  // ─────────────────────────────────────────────────────────────────────────────
  // Extended Semantic Colors
  // ─────────────────────────────────────────────────────────────────────────────

  final Color? _surfaceVariant;

  /// Alternate surface color for visual differentiation (e.g., sidebar vs main).
  /// Falls back to [surface] when null.
  Color? get surfaceVariant => _resolveOrNull(_surfaceVariant);

  final Color? _onSurfaceVariant;

  /// Text color on [surfaceVariant] backgrounds.
  /// Falls back to [onSurface] when null.
  Color? get onSurfaceVariant => _resolveOrNull(_onSurfaceVariant);

  final Color? _outline;

  /// Subtle outline/divider color, lighter than [border].
  /// Falls back to [border] when null.
  Color? get outline => _resolveOrNull(_outline);

  final Color? _info;

  /// Informational color (e.g., help text, info badges).
  /// Falls back to [primary] when null.
  Color? get info => _resolveOrNull(_info);

  final Color? _onSuccess;

  /// Text color on [success] backgrounds.
  /// Falls back to [onPrimary] when null.
  Color? get onSuccess => _resolveOrNull(_onSuccess);

  final Color? _onWarning;

  /// Text color on [warning] backgrounds.
  /// Falls back to [onPrimary] when null.
  Color? get onWarning => _resolveOrNull(_onWarning);

  final Color? _onInfo;

  /// Text color on [info] backgrounds.
  /// Falls back to [onPrimary] when null.
  Color? get onInfo => _resolveOrNull(_onInfo);

  final Color? _highlight;

  /// Selection/highlight background color.
  /// Falls back to [primary] when null.
  Color? get highlight => _resolveOrNull(_highlight);

  final Color? _onHighlight;

  /// Text color on [highlight] backgrounds.
  /// Falls back to [onPrimary] when null.
  Color? get onHighlight => _resolveOrNull(_onHighlight);

  final Color? _shadow;

  /// Shadow/elevation hint color.
  /// Falls back to [muted] when null.
  Color? get shadow => _resolveOrNull(_shadow);

  /// Resolves [AdaptiveColor] to a concrete [Color] based on the current
  /// terminal background, or passes through other color types unchanged.
  Color _resolve(Color c) {
    if (c is AdaptiveColor) {
      return hasDarkBackground ? c.dark : c.light;
    }
    return c;
  }

  /// Like [_resolve] but preserves null.
  Color? _resolveOrNull(Color? c) {
    if (c == null) return null;
    return _resolve(c);
  }

  // ─────────────────────────────────────────────────────────────────────────────
  // Resolved Extended Colors (convenience getters)
  // ─────────────────────────────────────────────────────────────────────────────

  /// Resolved [surfaceVariant], falling back to [surface].
  Color get resolvedSurfaceVariant => surfaceVariant ?? surface;

  /// Resolved [onSurfaceVariant], falling back to [onSurface].
  Color get resolvedOnSurfaceVariant => onSurfaceVariant ?? onSurface;

  /// Resolved [outline], falling back to [border].
  Color get resolvedOutline => outline ?? border;

  /// Resolved [info], falling back to [primary].
  Color get resolvedInfo => info ?? primary;

  /// Resolved [onSuccess], falling back to [onPrimary].
  Color get resolvedOnSuccess => onSuccess ?? onPrimary;

  /// Resolved [onWarning], falling back to [onPrimary].
  Color get resolvedOnWarning => onWarning ?? onPrimary;

  /// Resolved [onInfo], falling back to [onPrimary].
  Color get resolvedOnInfo => onInfo ?? onPrimary;

  /// Resolved [highlight], falling back to [primary].
  Color get resolvedHighlight => highlight ?? primary;

  /// Resolved [onHighlight], falling back to [onPrimary].
  Color get resolvedOnHighlight => onHighlight ?? onPrimary;

  /// Resolved [shadow], falling back to [muted].
  Color get resolvedShadow => shadow ?? muted;

  /// Resolved default list row background.
  Color get listRowBackground => listRowTheme?.background ?? surface;

  /// Resolved alternating list row background.
  Color get listRowAlternateBackground =>
      listRowTheme?.alternateBackground ?? resolvedSurfaceVariant;

  /// Resolved default list row foreground.
  Color get listRowForeground => listRowTheme?.foreground ?? onSurface;

  /// Resolved muted list row foreground.
  Color get listRowMutedForeground => listRowTheme?.mutedForeground ?? muted;

  /// Resolved accent list row foreground.
  Color get listRowAccentForeground =>
      listRowTheme?.accentForeground ?? primary;

  /// Resolved marker list row foreground.
  Color get listRowMarkerForeground =>
      listRowTheme?.markerForeground ?? listRowAccentForeground;

  /// Resolved separator list row foreground.
  Color get listRowSeparatorForeground =>
      listRowTheme?.separatorForeground ?? resolvedOutline;

  /// Resolved selected list row background.
  Color get listRowSelectedBackground =>
      listRowTheme?.selectedBackground ?? resolvedHighlight;

  /// Resolved selected list row foreground.
  Color get listRowSelectedForeground =>
      listRowTheme?.selectedForeground ?? resolvedOnHighlight;

  /// Resolved selected list row muted foreground.
  Color get listRowSelectedMutedForeground =>
      listRowTheme?.selectedMutedForeground ?? listRowSelectedForeground;

  /// Resolved selected list row accent foreground.
  Color get listRowSelectedAccentForeground =>
      listRowTheme?.selectedAccentForeground ?? listRowSelectedForeground;

  /// Resolved selected list row marker foreground.
  Color get listRowSelectedMarkerForeground =>
      listRowTheme?.selectedMarkerForeground ?? listRowSelectedAccentForeground;

  /// Resolved selected list row separator foreground.
  Color get listRowSelectedSeparatorForeground =>
      listRowTheme?.selectedSeparatorForeground ??
      listRowSelectedMutedForeground;

  // ─────────────────────────────────────────────────────────────────────────────
  // Text Styles
  // ─────────────────────────────────────────────────────────────────────────────

  /// Large title style.
  final Style titleLarge;

  /// Medium title style.
  final Style titleMedium;

  /// Small title style.
  final Style titleSmall;

  /// Large body text style.
  final Style bodyLarge;

  /// Medium body text style.
  final Style bodyMedium;

  /// Small body text style.
  final Style bodySmall;

  /// Large label style.
  final Style labelLarge;

  /// Medium label style.
  final Style labelMedium;

  /// Small label style (dimmed).
  final Style labelSmall;

  // ─────────────────────────────────────────────────────────────────────────────
  // Component Themes
  // ─────────────────────────────────────────────────────────────────────────────

  /// Theme overrides for [StatusBar] widgets.
  final StatusBarThemeData? statusBarTheme;

  /// Theme overrides for [AccentPanel] widgets.
  final AccentPanelThemeData? accentPanelTheme;

  /// Theme overrides for [CommandPalette] widgets.
  final CommandPaletteThemeData? commandPaletteTheme;

  /// Theme overrides for selectable/highlighted list rows.
  final ListRowThemeData? listRowTheme;

  /// Theme overrides for dialog widgets.
  final DialogThemeData? dialogTheme;

  /// Theme overrides for [GitDiffViewer] widgets.
  final GitDiffThemeData? gitDiffTheme;

  /// Theme overrides for editable text surfaces.
  final EditorThemeData? editorTheme;

  // ─────────────────────────────────────────────────────────────────────────────
  // Built-in Themes
  // ─────────────────────────────────────────────────────────────────────────────

  /// Builds a theme from one palette, deriving the text styles and the
  /// list-row/editor themes that [dark], [light] and [adaptive] share.
  ///
  /// The `editor*` slots are the values that do not follow from the core
  /// palette: the inactive body/title greys, the constant 245 grey used for
  /// meta/prompt/placeholder/line numbers, and the blurred line-number and
  /// cursor-line colors. [listRowSelectedMuted] also serves as the selected
  /// separator foreground. Exact values are pinned in
  /// `test/theme/theme_scope_test.dart`.
  static Theme _build({
    required Color primary,
    required Color secondary,
    required Color surface,
    required Color background,
    required Color error,
    required Color success,
    required Color warning,
    required Color onPrimary,
    required Color onSecondary,
    required Color onSurface,
    required Color onBackground,
    required Color onError,
    required Color muted,
    required Color border,
    required Color surfaceVariant,
    required Color outline,
    required Color onWarning,
    required Color highlight,
    required Color onHighlight,
    required Color shadow,
    required Color listRowSelectedMuted,
    required Color editorInactiveBody,
    required Color editorInactiveTitle,
    required Color editorMeta245,
    required Color editorInactiveMeta,
    required Color editorBlurredLineNumber,
    required Color editorBlurredCursorLine,
    bool hasDarkBackground = true,
  }) {
    return Theme(
      hasDarkBackground: hasDarkBackground,
      primary: primary,
      secondary: secondary,
      surface: surface,
      background: background,
      error: error,
      success: success,
      warning: warning,
      onPrimary: onPrimary,
      onSecondary: onSecondary,
      onSurface: onSurface,
      onBackground: onBackground,
      onError: onError,
      muted: muted,
      border: border,
      surfaceVariant: surfaceVariant,
      onSurfaceVariant: onSurface,
      outline: outline,
      info: primary,
      onSuccess: onPrimary,
      onWarning: onWarning,
      onInfo: onPrimary,
      highlight: highlight,
      onHighlight: onHighlight,
      shadow: shadow,
      titleLarge: Style().bold().foreground(onBackground),
      titleMedium: Style().bold().foreground(onSurface),
      titleSmall: Style().bold().foreground(muted),
      bodyLarge: Style().foreground(onBackground),
      bodyMedium: Style().foreground(onSurface),
      bodySmall: Style().foreground(muted),
      labelLarge: Style().foreground(onSurface),
      labelMedium: Style().foreground(muted),
      labelSmall: Style().foreground(muted),
      listRowTheme: ListRowThemeData(
        background: surface,
        alternateBackground: surfaceVariant,
        foreground: onSurface,
        mutedForeground: muted,
        accentForeground: primary,
        markerForeground: primary,
        separatorForeground: outline,
        selectedBackground: highlight,
        selectedForeground: onHighlight,
        selectedMutedForeground: listRowSelectedMuted,
        selectedAccentForeground: primary,
        selectedMarkerForeground: primary,
        selectedSeparatorForeground: listRowSelectedMuted,
      ),
      editorTheme: EditorThemeData(
        shellBackground: surface,
        inactiveShellBackground: surfaceVariant,
        activeShellBorderColor: primary,
        inactiveShellBorderColor: border,
        bodyBackground: background,
        inactiveBodyBackground: editorInactiveBody,
        activeBodyBorderColor: outline,
        inactiveBodyBorderColor: border,
        utilityBackground: surfaceVariant,
        utilityBorderColor: outline,
        titleForeground: onSurface,
        inactiveTitleForeground: editorInactiveTitle,
        metaForeground: editorMeta245,
        inactiveMetaForeground: editorInactiveMeta,
        focusedPromptForeground: editorInactiveTitle,
        blurredPromptForeground: editorMeta245,
        focusedTextForeground: onSurface,
        blurredTextForeground: editorInactiveTitle,
        focusedPlaceholderForeground: editorMeta245,
        blurredPlaceholderForeground: editorInactiveMeta,
        focusedLineNumberForeground: editorMeta245,
        blurredLineNumberForeground: editorBlurredLineNumber,
        focusedCursorLineBackground: surfaceVariant,
        blurredCursorLineBackground: editorBlurredCursorLine,
        focusedCursorLineNumberForeground: primary,
        blurredCursorLineNumberForeground: editorBlurredLineNumber,
        searchMatchBackground: surfaceVariant,
        searchMatchUnderlineColor: primary,
      ),
    );
  }

  /// Dark theme with cyan accents.
  static Theme dark() {
    return _build(
      primary: const AnsiColor(39),
      secondary: const AnsiColor(99),
      surface: const AnsiColor(236),
      background: const AnsiColor(233),
      error: const AnsiColor(196),
      success: const AnsiColor(42),
      warning: const AnsiColor(214),
      onPrimary: const AnsiColor(232),
      onSecondary: const AnsiColor(255),
      onSurface: const AnsiColor(252),
      onBackground: const AnsiColor(250),
      onError: const AnsiColor(255),
      muted: const AnsiColor(242),
      border: const AnsiColor(238),
      surfaceVariant: const AnsiColor(234),
      outline: const AnsiColor(240),
      onWarning: const AnsiColor(232),
      highlight: const AnsiColor(25),
      onHighlight: const AnsiColor(255),
      shadow: const AnsiColor(232),
      listRowSelectedMuted: const AnsiColor(250),
      editorInactiveBody: const AnsiColor(234),
      editorInactiveTitle: const AnsiColor(250),
      editorMeta245: const AnsiColor(245),
      editorInactiveMeta: const AnsiColor(242),
      editorBlurredLineNumber: const AnsiColor(242),
      editorBlurredCursorLine: const AnsiColor(233),
    );
  }

  /// Light theme with blue accents.
  static Theme light() {
    return _build(
      primary: const AnsiColor(33),
      secondary: const AnsiColor(90),
      surface: const AnsiColor(254),
      background: const AnsiColor(255),
      error: const AnsiColor(160),
      success: const AnsiColor(28),
      warning: const AnsiColor(172),
      onPrimary: const AnsiColor(255),
      onSecondary: const AnsiColor(255),
      onSurface: const AnsiColor(235),
      onBackground: const AnsiColor(232),
      onError: const AnsiColor(255),
      muted: const AnsiColor(245),
      border: const AnsiColor(250),
      surfaceVariant: const AnsiColor(253),
      outline: const AnsiColor(248),
      onWarning: const AnsiColor(232),
      highlight: const AnsiColor(153),
      onHighlight: const AnsiColor(232),
      shadow: const AnsiColor(248),
      listRowSelectedMuted: const AnsiColor(240),
      editorInactiveBody: const AnsiColor(254),
      editorInactiveTitle: const AnsiColor(240),
      editorMeta245: const AnsiColor(245),
      editorInactiveMeta: const AnsiColor(245),
      editorBlurredLineNumber: const AnsiColor(248),
      editorBlurredCursorLine: const AnsiColor(254),
      hasDarkBackground: false,
    );
  }

  /// Copy this theme with some values changed.
  Theme copyWith({
    // Core semantic colors
    Color? primary,
    Color? secondary,
    Color? surface,
    Color? background,
    Color? error,
    Color? success,
    Color? warning,
    Color? onPrimary,
    Color? onSecondary,
    Color? onSurface,
    Color? onBackground,
    Color? onError,
    Color? muted,
    Color? border,
    // Extended semantic colors
    Color? surfaceVariant,
    Color? onSurfaceVariant,
    Color? outline,
    Color? info,
    Color? onSuccess,
    Color? onWarning,
    Color? onInfo,
    Color? highlight,
    Color? onHighlight,
    Color? shadow,
    // Text styles
    Style? titleLarge,
    Style? titleMedium,
    Style? titleSmall,
    Style? bodyLarge,
    Style? bodyMedium,
    Style? bodySmall,
    Style? labelLarge,
    Style? labelMedium,
    Style? labelSmall,
    // Component themes
    StatusBarThemeData? statusBarTheme,
    AccentPanelThemeData? accentPanelTheme,
    CommandPaletteThemeData? commandPaletteTheme,
    ListRowThemeData? listRowTheme,
    DialogThemeData? dialogTheme,
    GitDiffThemeData? gitDiffTheme,
    EditorThemeData? editorTheme,
    bool? hasDarkBackground,
  }) {
    return Theme(
      primary: primary ?? _primary,
      secondary: secondary ?? _secondary,
      surface: surface ?? _surface,
      background: background ?? _background,
      error: error ?? _error,
      success: success ?? _success,
      warning: warning ?? _warning,
      onPrimary: onPrimary ?? _onPrimary,
      onSecondary: onSecondary ?? _onSecondary,
      onSurface: onSurface ?? _onSurface,
      onBackground: onBackground ?? _onBackground,
      onError: onError ?? _onError,
      muted: muted ?? _muted,
      border: border ?? _border,
      surfaceVariant: surfaceVariant ?? _surfaceVariant,
      onSurfaceVariant: onSurfaceVariant ?? _onSurfaceVariant,
      outline: outline ?? _outline,
      info: info ?? _info,
      onSuccess: onSuccess ?? _onSuccess,
      onWarning: onWarning ?? _onWarning,
      onInfo: onInfo ?? _onInfo,
      highlight: highlight ?? _highlight,
      onHighlight: onHighlight ?? _onHighlight,
      shadow: shadow ?? _shadow,
      titleLarge: titleLarge ?? this.titleLarge,
      titleMedium: titleMedium ?? this.titleMedium,
      titleSmall: titleSmall ?? this.titleSmall,
      bodyLarge: bodyLarge ?? this.bodyLarge,
      bodyMedium: bodyMedium ?? this.bodyMedium,
      bodySmall: bodySmall ?? this.bodySmall,
      labelLarge: labelLarge ?? this.labelLarge,
      labelMedium: labelMedium ?? this.labelMedium,
      labelSmall: labelSmall ?? this.labelSmall,
      statusBarTheme: statusBarTheme ?? this.statusBarTheme,
      accentPanelTheme: accentPanelTheme ?? this.accentPanelTheme,
      commandPaletteTheme: commandPaletteTheme ?? this.commandPaletteTheme,
      listRowTheme: listRowTheme ?? this.listRowTheme,
      dialogTheme: dialogTheme ?? this.dialogTheme,
      gitDiffTheme: gitDiffTheme ?? this.gitDiffTheme,
      editorTheme: editorTheme ?? this.editorTheme,
      hasDarkBackground: hasDarkBackground ?? this.hasDarkBackground,
    );
  }

  /// Returns this theme resolved for the given background brightness.
  ///
  /// Returns `this` when the brightness is unchanged. The two variants are
  /// memoized on this instance so repeated calls keep `identical()` caches
  /// stable.
  Theme withHasDarkBackground(bool value) {
    if (value == hasDarkBackground) return this;
    if (value) {
      return _cachedDarkVariant ??= copyWith(hasDarkBackground: true);
    }
    return _cachedLightVariant ??= copyWith(hasDarkBackground: false);
  }

  /// Adaptive theme that auto-switches based on terminal background.
  ///
  /// This is the recommended default. Colors automatically adapt when the
  /// terminal reports its background color via OSC 11.
  ///
  /// Uses [AdaptiveColor] for all color slots, which resolve based on
  /// [hasDarkBackground] at render time.
  static Theme adaptive({bool hasDarkBackground = true}) {
    return _build(
      hasDarkBackground: hasDarkBackground,
      primary: const AdaptiveColor(light: AnsiColor(33), dark: AnsiColor(39)),
      secondary: const AdaptiveColor(light: AnsiColor(90), dark: AnsiColor(99)),
      surface: const AdaptiveColor(light: AnsiColor(254), dark: AnsiColor(236)),
      background: const AdaptiveColor(
        light: AnsiColor(255),
        dark: AnsiColor(233),
      ),
      error: const AdaptiveColor(light: AnsiColor(160), dark: AnsiColor(196)),
      success: const AdaptiveColor(light: AnsiColor(28), dark: AnsiColor(42)),
      warning: const AdaptiveColor(light: AnsiColor(172), dark: AnsiColor(214)),
      onPrimary: const AdaptiveColor(
        light: AnsiColor(255),
        dark: AnsiColor(232),
      ),
      onSecondary: const AnsiColor(255),
      onSurface: const AdaptiveColor(
        light: AnsiColor(235),
        dark: AnsiColor(252),
      ),
      onBackground: const AdaptiveColor(
        light: AnsiColor(232),
        dark: AnsiColor(250),
      ),
      onError: const AnsiColor(255),
      muted: const AdaptiveColor(light: AnsiColor(245), dark: AnsiColor(242)),
      border: const AdaptiveColor(light: AnsiColor(250), dark: AnsiColor(238)),
      surfaceVariant: const AdaptiveColor(
        light: AnsiColor(253),
        dark: AnsiColor(234),
      ),
      outline: const AdaptiveColor(light: AnsiColor(248), dark: AnsiColor(240)),
      onWarning: const AdaptiveColor(
        light: AnsiColor(232),
        dark: AnsiColor(232),
      ),
      highlight: const AdaptiveColor(
        light: AnsiColor(153),
        dark: AnsiColor(25),
      ),
      onHighlight: const AdaptiveColor(
        light: AnsiColor(232),
        dark: AnsiColor(255),
      ),
      shadow: const AdaptiveColor(light: AnsiColor(248), dark: AnsiColor(232)),
      listRowSelectedMuted: const AdaptiveColor(
        light: AnsiColor(240),
        dark: AnsiColor(250),
      ),
      editorInactiveBody: const AdaptiveColor(
        light: AnsiColor(254),
        dark: AnsiColor(234),
      ),
      editorInactiveTitle: const AdaptiveColor(
        light: AnsiColor(240),
        dark: AnsiColor(250),
      ),
      editorMeta245: const AdaptiveColor(
        light: AnsiColor(245),
        dark: AnsiColor(245),
      ),
      editorInactiveMeta: const AdaptiveColor(
        light: AnsiColor(248),
        dark: AnsiColor(242),
      ),
      editorBlurredLineNumber: const AdaptiveColor(
        light: AnsiColor(248),
        dark: AnsiColor(242),
      ),
      editorBlurredCursorLine: const AdaptiveColor(
        light: AnsiColor(254),
        dark: AnsiColor(233),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Background Brightness
// ─────────────────────────────────────────────────────────────────────────────

/// Whether the background hex color (e.g., '#1a1a1a') is dark, by luminance.
///
/// Returns `null` for null, empty, or malformed input so callers can ignore
/// unparseable reports.
bool? isDarkBackgroundFromHex(String? hex) {
  if (hex == null || hex.isEmpty) return null;
  final h = hex.startsWith('#') ? hex.substring(1) : hex;
  if (h.length != 6) return null;

  final r = int.tryParse(h.substring(0, 2), radix: 16);
  final g = int.tryParse(h.substring(2, 4), radix: 16);
  final b = int.tryParse(h.substring(4, 6), radix: 16);
  if (r == null || g == null || b == null) return null;

  return isDarkColorRgb(red: r, green: g, blue: b);
}
