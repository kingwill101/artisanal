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

import 'package:artisanal/style.dart'
    show Color, Style, Border, AdaptiveColor, AnsiColor, isDarkColorRgb;

import '../layout/spacing.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Component Theme Data Classes
// ─────────────────────────────────────────────────────────────────────────────

/// Theme data for [StatusBar] widgets.
///
/// All fields are optional; widgets derive defaults from the parent [Theme]
/// semantic colors when not provided.
class StatusBarThemeData {
  const StatusBarThemeData({
    this.background,
    this.foreground,
    this.keyBackground,
    this.keyForeground,
    this.keyStyle,
    this.labelStyle,
    this.separator,
  });

  /// Background color of the status bar.
  /// Defaults to [Theme.surface].
  final Color? background;

  /// Default text color in the status bar.
  /// Defaults to [Theme.onSurface].
  final Color? foreground;

  /// Background color for key hint badges (e.g., "esc", "ctrl+p").
  /// Defaults to [Theme.muted].
  final Color? keyBackground;

  /// Foreground color for key hint badges.
  /// Defaults to [Theme.onSurface].
  final Color? keyForeground;

  /// Style applied to key hint text.
  final Style? keyStyle;

  /// Style applied to label text next to key hints.
  final Style? labelStyle;

  /// Separator string between items (e.g., "  " or " │ ").
  final String? separator;

  /// Copy with selective overrides.
  StatusBarThemeData copyWith({
    Color? background,
    Color? foreground,
    Color? keyBackground,
    Color? keyForeground,
    Style? keyStyle,
    Style? labelStyle,
    String? separator,
  }) {
    return StatusBarThemeData(
      background: background ?? this.background,
      foreground: foreground ?? this.foreground,
      keyBackground: keyBackground ?? this.keyBackground,
      keyForeground: keyForeground ?? this.keyForeground,
      keyStyle: keyStyle ?? this.keyStyle,
      labelStyle: labelStyle ?? this.labelStyle,
      separator: separator ?? this.separator,
    );
  }
}

/// Theme data for [AccentPanel] widgets.
///
/// Accent panels display a colored vertical stripe on one side with content.
class AccentPanelThemeData {
  const AccentPanelThemeData({
    this.accentColor,
    this.accentWidth,
    this.background,
    this.foreground,
    this.padding,
    this.border,
  });

  /// Color of the accent stripe.
  /// Defaults to [Theme.primary].
  final Color? accentColor;

  /// Character width of the accent stripe (typically 1 or 2).
  /// Defaults to 1.
  final int? accentWidth;

  /// Background color of the panel body.
  /// Defaults to [Theme.surface].
  final Color? background;

  /// Text color in the panel body.
  /// Defaults to [Theme.onSurface].
  final Color? foreground;

  /// Content padding inside the panel.
  final EdgeInsets? padding;

  /// Border style for the panel frame.
  final Border? border;

  /// Copy with selective overrides.
  AccentPanelThemeData copyWith({
    Color? accentColor,
    int? accentWidth,
    Color? background,
    Color? foreground,
    EdgeInsets? padding,
    Border? border,
  }) {
    return AccentPanelThemeData(
      accentColor: accentColor ?? this.accentColor,
      accentWidth: accentWidth ?? this.accentWidth,
      background: background ?? this.background,
      foreground: foreground ?? this.foreground,
      padding: padding ?? this.padding,
      border: border ?? this.border,
    );
  }
}

/// Theme data for [CommandPalette] widgets.
///
/// Command palettes are searchable, grouped list modals with keyboard
/// navigation (similar to VS Code's command palette).
class CommandPaletteThemeData {
  const CommandPaletteThemeData({
    this.background,
    this.foreground,
    this.selectedBackground,
    this.selectedForeground,
    this.headerForeground,
    this.searchBackground,
    this.searchForeground,
    this.shortcutForeground,
    this.border,
    this.borderColor,
    this.width,
    this.maxHeight,
  });

  /// Background color of the palette.
  /// Defaults to [Theme.surface].
  final Color? background;

  /// Default text color in the palette.
  /// Defaults to [Theme.onSurface].
  final Color? foreground;

  /// Background color for the selected/highlighted item.
  /// Defaults to [Theme.listRowSelectedBackground].
  final Color? selectedBackground;

  /// Text color for the selected/highlighted item.
  /// Defaults to [Theme.listRowSelectedForeground].
  final Color? selectedForeground;

  /// Text color for section headers.
  /// Defaults to [Theme.muted].
  final Color? headerForeground;

  /// Background color for the search input area.
  /// Defaults to [Theme.background].
  final Color? searchBackground;

  /// Text color for the search input.
  /// Defaults to [Theme.onBackground].
  final Color? searchForeground;

  /// Text color for keyboard shortcut hints.
  /// Defaults to [Theme.muted].
  final Color? shortcutForeground;

  /// Border style for the palette frame.
  final Border? border;

  /// Border color for the palette frame.
  /// Defaults to [Theme.border].
  final Color? borderColor;

  /// Width of the palette in columns.
  final int? width;

  /// Maximum height of the palette in rows.
  final int? maxHeight;

  /// Copy with selective overrides.
  CommandPaletteThemeData copyWith({
    Color? background,
    Color? foreground,
    Color? selectedBackground,
    Color? selectedForeground,
    Color? headerForeground,
    Color? searchBackground,
    Color? searchForeground,
    Color? shortcutForeground,
    Border? border,
    Color? borderColor,
    int? width,
    int? maxHeight,
  }) {
    return CommandPaletteThemeData(
      background: background ?? this.background,
      foreground: foreground ?? this.foreground,
      selectedBackground: selectedBackground ?? this.selectedBackground,
      selectedForeground: selectedForeground ?? this.selectedForeground,
      headerForeground: headerForeground ?? this.headerForeground,
      searchBackground: searchBackground ?? this.searchBackground,
      searchForeground: searchForeground ?? this.searchForeground,
      shortcutForeground: shortcutForeground ?? this.shortcutForeground,
      border: border ?? this.border,
      borderColor: borderColor ?? this.borderColor,
      width: width ?? this.width,
      maxHeight: maxHeight ?? this.maxHeight,
    );
  }
}

/// Theme data for list-like rows with a highlighted/selected state.
///
/// This is intentionally more expressive than the global
/// [Theme.highlight]/[Theme.onHighlight] pair because list rows often contain
/// title text, secondary metadata, semantic accents, markers, and separators.
/// All fields are optional; widgets fall back through the parent [Theme].
class ListRowThemeData {
  const ListRowThemeData({
    this.background,
    this.alternateBackground,
    this.foreground,
    this.mutedForeground,
    this.accentForeground,
    this.markerForeground,
    this.separatorForeground,
    this.selectedBackground,
    this.selectedForeground,
    this.selectedMutedForeground,
    this.selectedAccentForeground,
    this.selectedMarkerForeground,
    this.selectedSeparatorForeground,
  });

  /// Default row background.
  /// Defaults to [Theme.surface].
  final Color? background;

  /// Background for alternating rows.
  /// Defaults to [Theme.resolvedSurfaceVariant].
  final Color? alternateBackground;

  /// Primary row text color.
  /// Defaults to [Theme.onSurface].
  final Color? foreground;

  /// Secondary row text color.
  /// Defaults to [Theme.muted].
  final Color? mutedForeground;

  /// Semantic accent color for row markers or important tokens.
  /// Defaults to [Theme.primary].
  final Color? accentForeground;

  /// Row marker/caret color.
  /// Defaults to [accentForeground].
  final Color? markerForeground;

  /// Separator/divider color between rows.
  /// Defaults to [Theme.resolvedOutline].
  final Color? separatorForeground;

  /// Selected row background.
  /// Defaults to [Theme.resolvedHighlight].
  final Color? selectedBackground;

  /// Primary selected row text color.
  /// Defaults to [Theme.resolvedOnHighlight].
  final Color? selectedForeground;

  /// Secondary selected row text color.
  /// Defaults to [selectedForeground].
  final Color? selectedMutedForeground;

  /// Selected row accent color.
  /// Defaults to [selectedForeground].
  final Color? selectedAccentForeground;

  /// Selected row marker/caret color.
  /// Defaults to [selectedAccentForeground].
  final Color? selectedMarkerForeground;

  /// Selected row separator/divider color.
  /// Defaults to [selectedMutedForeground].
  final Color? selectedSeparatorForeground;

  /// Copy with selective overrides.
  ListRowThemeData copyWith({
    Color? background,
    Color? alternateBackground,
    Color? foreground,
    Color? mutedForeground,
    Color? accentForeground,
    Color? markerForeground,
    Color? separatorForeground,
    Color? selectedBackground,
    Color? selectedForeground,
    Color? selectedMutedForeground,
    Color? selectedAccentForeground,
    Color? selectedMarkerForeground,
    Color? selectedSeparatorForeground,
  }) {
    return ListRowThemeData(
      background: background ?? this.background,
      alternateBackground: alternateBackground ?? this.alternateBackground,
      foreground: foreground ?? this.foreground,
      mutedForeground: mutedForeground ?? this.mutedForeground,
      accentForeground: accentForeground ?? this.accentForeground,
      markerForeground: markerForeground ?? this.markerForeground,
      separatorForeground: separatorForeground ?? this.separatorForeground,
      selectedBackground: selectedBackground ?? this.selectedBackground,
      selectedForeground: selectedForeground ?? this.selectedForeground,
      selectedMutedForeground:
          selectedMutedForeground ?? this.selectedMutedForeground,
      selectedAccentForeground:
          selectedAccentForeground ?? this.selectedAccentForeground,
      selectedMarkerForeground:
          selectedMarkerForeground ?? this.selectedMarkerForeground,
      selectedSeparatorForeground:
          selectedSeparatorForeground ?? this.selectedSeparatorForeground,
    );
  }
}

/// Theme data for dialog widgets ([DialogConfirm], [DialogAlert],
/// [DialogPrompt], [DialogSelect]).
///
/// Controls the visual appearance of modal dialogs and inline prompt panels.
class DialogThemeData {
  const DialogThemeData({
    this.background,
    this.foreground,
    this.overlayColor,
    this.overlayOpacity,
    this.buttonBackground,
    this.buttonSelectedBackground,
    this.buttonForeground,
    this.buttonSelectedForeground,
    this.hintForeground,
    this.footerBackground,
    this.width,
    this.maxHeight,
  });

  /// Background color of the dialog panel.
  /// Defaults to [Theme.surface].
  final Color? background;

  /// Default text color in the dialog.
  /// Defaults to [Theme.onSurface].
  final Color? foreground;

  /// Color of the modal overlay/backdrop.
  /// Defaults to [Theme.background].
  final Color? overlayColor;

  /// Opacity of the modal overlay (0.0–1.0).
  /// Defaults to 0.6.
  final double? overlayOpacity;

  /// Background color for action buttons in their default state.
  /// Defaults to [Theme.resolvedSurfaceVariant].
  final Color? buttonBackground;

  /// Background color for the selected/active action button.
  /// Defaults to [Theme.resolvedHighlight].
  final Color? buttonSelectedBackground;

  /// Text color for action buttons in their default state.
  /// Defaults to [Theme.onSurface].
  final Color? buttonForeground;

  /// Text color for the selected/active action button.
  /// Defaults to [Theme.resolvedOnHighlight].
  final Color? buttonSelectedForeground;

  /// Text color for keyboard hint labels.
  /// Defaults to [Theme.muted].
  final Color? hintForeground;

  /// Background color for the footer bar in inline prompt panels.
  /// Defaults to [Theme.resolvedSurfaceVariant].
  final Color? footerBackground;

  /// Width of the dialog panel in columns.
  /// Defaults to 60.
  final int? width;

  /// Maximum height of the dialog panel in rows.
  /// Defaults to 20.
  final int? maxHeight;

  /// Copy with selective overrides.
  DialogThemeData copyWith({
    Color? background,
    Color? foreground,
    Color? overlayColor,
    double? overlayOpacity,
    Color? buttonBackground,
    Color? buttonSelectedBackground,
    Color? buttonForeground,
    Color? buttonSelectedForeground,
    Color? hintForeground,
    Color? footerBackground,
    int? width,
    int? maxHeight,
  }) {
    return DialogThemeData(
      background: background ?? this.background,
      foreground: foreground ?? this.foreground,
      overlayColor: overlayColor ?? this.overlayColor,
      overlayOpacity: overlayOpacity ?? this.overlayOpacity,
      buttonBackground: buttonBackground ?? this.buttonBackground,
      buttonSelectedBackground:
          buttonSelectedBackground ?? this.buttonSelectedBackground,
      buttonForeground: buttonForeground ?? this.buttonForeground,
      buttonSelectedForeground:
          buttonSelectedForeground ?? this.buttonSelectedForeground,
      hintForeground: hintForeground ?? this.hintForeground,
      footerBackground: footerBackground ?? this.footerBackground,
      width: width ?? this.width,
      maxHeight: maxHeight ?? this.maxHeight,
    );
  }
}

/// Theme data for [GitDiffViewer] widgets.
///
/// Controls the colors used for diff added/removed lines and context.
class GitDiffThemeData {
  const GitDiffThemeData({
    this.addedBackground,
    this.addedForeground,
    this.removedBackground,
    this.removedForeground,
    this.contextForeground,
    this.headerForeground,
    this.selectedCommentLineBackground,
    this.selectedCommentGutterBackground,
    this.commentRangeLineBackground,
    this.commentRangeGutterBackground,
    this.commentThreadLineBackground,
    this.commentThreadGutterBackground,
  });

  /// Background color for added lines.
  /// Defaults to [Theme.success] with reduced intensity.
  final Color? addedBackground;

  /// Text color for added lines.
  /// Defaults to [Theme.resolvedOnSuccess].
  final Color? addedForeground;

  /// Background color for removed lines.
  /// Defaults to [Theme.error] with reduced intensity.
  final Color? removedBackground;

  /// Text color for removed lines.
  /// Defaults to [Theme.onError].
  final Color? removedForeground;

  /// Text color for context (unchanged) lines.
  /// Defaults to [Theme.muted].
  final Color? contextForeground;

  /// Text color for diff headers (@@ ... @@).
  /// Defaults to [Theme.primary].
  final Color? headerForeground;

  /// Background for the selected comment line overlay.
  final Color? selectedCommentLineBackground;

  /// Background for the selected comment gutter overlay.
  final Color? selectedCommentGutterBackground;

  /// Background for the comment-range line overlay.
  final Color? commentRangeLineBackground;

  /// Background for the comment-range gutter overlay.
  final Color? commentRangeGutterBackground;

  /// Background for the threaded comment line overlay.
  final Color? commentThreadLineBackground;

  /// Background for the threaded comment gutter overlay.
  final Color? commentThreadGutterBackground;

  /// Copy with selective overrides.
  GitDiffThemeData copyWith({
    Color? addedBackground,
    Color? addedForeground,
    Color? removedBackground,
    Color? removedForeground,
    Color? contextForeground,
    Color? headerForeground,
    Color? selectedCommentLineBackground,
    Color? selectedCommentGutterBackground,
    Color? commentRangeLineBackground,
    Color? commentRangeGutterBackground,
    Color? commentThreadLineBackground,
    Color? commentThreadGutterBackground,
  }) {
    return GitDiffThemeData(
      addedBackground: addedBackground ?? this.addedBackground,
      addedForeground: addedForeground ?? this.addedForeground,
      removedBackground: removedBackground ?? this.removedBackground,
      removedForeground: removedForeground ?? this.removedForeground,
      contextForeground: contextForeground ?? this.contextForeground,
      headerForeground: headerForeground ?? this.headerForeground,
      selectedCommentLineBackground:
          selectedCommentLineBackground ?? this.selectedCommentLineBackground,
      selectedCommentGutterBackground:
          selectedCommentGutterBackground ??
          this.selectedCommentGutterBackground,
      commentRangeLineBackground:
          commentRangeLineBackground ?? this.commentRangeLineBackground,
      commentRangeGutterBackground:
          commentRangeGutterBackground ?? this.commentRangeGutterBackground,
      commentThreadLineBackground:
          commentThreadLineBackground ?? this.commentThreadLineBackground,
      commentThreadGutterBackground:
          commentThreadGutterBackground ?? this.commentThreadGutterBackground,
    );
  }
}

/// Theme data for editable text surfaces such as [TextArea], [TextEditor],
/// [CodeEditor], and [MarkdownEditor].
///
/// This gives editor surfaces their own shell/body/utility chroming so they
/// don't have to infer everything from generic panel tokens.
class EditorThemeData {
  const EditorThemeData({
    this.shellBackground,
    this.inactiveShellBackground,
    this.activeShellBorderColor,
    this.inactiveShellBorderColor,
    this.bodyBackground,
    this.inactiveBodyBackground,
    this.activeBodyBorderColor,
    this.inactiveBodyBorderColor,
    this.utilityBackground,
    this.utilityBorderColor,
    this.titleForeground,
    this.inactiveTitleForeground,
    this.metaForeground,
    this.inactiveMetaForeground,
    this.focusedPromptForeground,
    this.blurredPromptForeground,
    this.focusedTextForeground,
    this.blurredTextForeground,
    this.focusedPlaceholderForeground,
    this.blurredPlaceholderForeground,
    this.focusedLineNumberForeground,
    this.blurredLineNumberForeground,
    this.focusedCursorLineBackground,
    this.blurredCursorLineBackground,
    this.focusedCursorLineNumberForeground,
    this.blurredCursorLineNumberForeground,
    this.searchMatchBackground,
    this.searchMatchUnderlineColor,
  });

  /// Background of the outer editor shell while active.
  final Color? shellBackground;

  /// Background of the outer editor shell while inactive.
  final Color? inactiveShellBackground;

  /// Border color of the outer editor shell while active.
  final Color? activeShellBorderColor;

  /// Border color of the outer editor shell while inactive.
  final Color? inactiveShellBorderColor;

  /// Background of the editable text well while active.
  final Color? bodyBackground;

  /// Background of the editable text well while inactive.
  final Color? inactiveBodyBackground;

  /// Border color of the editable text well while active.
  final Color? activeBodyBorderColor;

  /// Border color of the editable text well while inactive.
  final Color? inactiveBodyBorderColor;

  /// Background of utility bars such as find and go-to-line.
  final Color? utilityBackground;

  /// Border color of utility bars while inactive.
  final Color? utilityBorderColor;

  /// Title foreground while the editor is active.
  final Color? titleForeground;

  /// Title foreground while the editor is inactive.
  final Color? inactiveTitleForeground;

  /// Meta/status foreground while the editor is active.
  final Color? metaForeground;

  /// Meta/status foreground while the editor is inactive.
  final Color? inactiveMetaForeground;

  /// Prompt foreground while the text surface is focused.
  final Color? focusedPromptForeground;

  /// Prompt foreground while the text surface is blurred.
  final Color? blurredPromptForeground;

  /// Text foreground while the text surface is focused.
  final Color? focusedTextForeground;

  /// Text foreground while the text surface is blurred.
  final Color? blurredTextForeground;

  /// Placeholder foreground while the text surface is focused.
  final Color? focusedPlaceholderForeground;

  /// Placeholder foreground while the text surface is blurred.
  final Color? blurredPlaceholderForeground;

  /// Line-number foreground while the text surface is focused.
  final Color? focusedLineNumberForeground;

  /// Line-number foreground while the text surface is blurred.
  final Color? blurredLineNumberForeground;

  /// Active-line background while the text surface is focused.
  final Color? focusedCursorLineBackground;

  /// Active-line background while the text surface is blurred.
  final Color? blurredCursorLineBackground;

  /// Active-line line-number foreground while focused.
  final Color? focusedCursorLineNumberForeground;

  /// Active-line line-number foreground while blurred.
  final Color? blurredCursorLineNumberForeground;

  /// Background applied to passive search matches.
  final Color? searchMatchBackground;

  /// Underline color applied to passive search matches.
  final Color? searchMatchUnderlineColor;

  /// Copy with selective overrides.
  EditorThemeData copyWith({
    Color? shellBackground,
    Color? inactiveShellBackground,
    Color? activeShellBorderColor,
    Color? inactiveShellBorderColor,
    Color? bodyBackground,
    Color? inactiveBodyBackground,
    Color? activeBodyBorderColor,
    Color? inactiveBodyBorderColor,
    Color? utilityBackground,
    Color? utilityBorderColor,
    Color? titleForeground,
    Color? inactiveTitleForeground,
    Color? metaForeground,
    Color? inactiveMetaForeground,
    Color? focusedPromptForeground,
    Color? blurredPromptForeground,
    Color? focusedTextForeground,
    Color? blurredTextForeground,
    Color? focusedPlaceholderForeground,
    Color? blurredPlaceholderForeground,
    Color? focusedLineNumberForeground,
    Color? blurredLineNumberForeground,
    Color? focusedCursorLineBackground,
    Color? blurredCursorLineBackground,
    Color? focusedCursorLineNumberForeground,
    Color? blurredCursorLineNumberForeground,
    Color? searchMatchBackground,
    Color? searchMatchUnderlineColor,
  }) {
    return EditorThemeData(
      shellBackground: shellBackground ?? this.shellBackground,
      inactiveShellBackground:
          inactiveShellBackground ?? this.inactiveShellBackground,
      activeShellBorderColor:
          activeShellBorderColor ?? this.activeShellBorderColor,
      inactiveShellBorderColor:
          inactiveShellBorderColor ?? this.inactiveShellBorderColor,
      bodyBackground: bodyBackground ?? this.bodyBackground,
      inactiveBodyBackground:
          inactiveBodyBackground ?? this.inactiveBodyBackground,
      activeBodyBorderColor:
          activeBodyBorderColor ?? this.activeBodyBorderColor,
      inactiveBodyBorderColor:
          inactiveBodyBorderColor ?? this.inactiveBodyBorderColor,
      utilityBackground: utilityBackground ?? this.utilityBackground,
      utilityBorderColor: utilityBorderColor ?? this.utilityBorderColor,
      titleForeground: titleForeground ?? this.titleForeground,
      inactiveTitleForeground:
          inactiveTitleForeground ?? this.inactiveTitleForeground,
      metaForeground: metaForeground ?? this.metaForeground,
      inactiveMetaForeground:
          inactiveMetaForeground ?? this.inactiveMetaForeground,
      focusedPromptForeground:
          focusedPromptForeground ?? this.focusedPromptForeground,
      blurredPromptForeground:
          blurredPromptForeground ?? this.blurredPromptForeground,
      focusedTextForeground:
          focusedTextForeground ?? this.focusedTextForeground,
      blurredTextForeground:
          blurredTextForeground ?? this.blurredTextForeground,
      focusedPlaceholderForeground:
          focusedPlaceholderForeground ?? this.focusedPlaceholderForeground,
      blurredPlaceholderForeground:
          blurredPlaceholderForeground ?? this.blurredPlaceholderForeground,
      focusedLineNumberForeground:
          focusedLineNumberForeground ?? this.focusedLineNumberForeground,
      blurredLineNumberForeground:
          blurredLineNumberForeground ?? this.blurredLineNumberForeground,
      focusedCursorLineBackground:
          focusedCursorLineBackground ?? this.focusedCursorLineBackground,
      blurredCursorLineBackground:
          blurredCursorLineBackground ?? this.blurredCursorLineBackground,
      focusedCursorLineNumberForeground:
          focusedCursorLineNumberForeground ??
          this.focusedCursorLineNumberForeground,
      blurredCursorLineNumberForeground:
          blurredCursorLineNumberForeground ??
          this.blurredCursorLineNumberForeground,
      searchMatchBackground:
          searchMatchBackground ?? this.searchMatchBackground,
      searchMatchUnderlineColor:
          searchMatchUnderlineColor ?? this.searchMatchUnderlineColor,
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Theme
// ─────────────────────────────────────────────────────────────────────────────

/// Theme containing semantic colors, text styles, and component themes.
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
